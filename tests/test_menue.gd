extends SceneTree
## Automatischer Test: „Mein Walross“ aus dem Hauptmenü und aus der Lobby.
## Start: Godot_console.exe --headless --path . -s res://tests/test_menue.gd
##
## Prüft die beiden Eingänge zur Walross-Seite und den Rückweg, die Sperre
## während des Verbindens, die Farbknöpfe offline und nach der Lobby sowie,
## dass das Aussehen unabhängig vom Spielmodus gilt (Übungsplatz).
##
## Szenen werden erst zur Laufzeit geladen (sie nutzen die Autoloads).

const TEST_DIR := "user://test_menue/"
## Eigener Port für den lokalen ENet-Server (nicht der Spiel-Port).
const TEST_PORT := 24690
const MENU_SCENE := "res://ui/main_menu.tscn"
const SANDBOX_SCENE := "res://core/walrus/sandbox.tscn"

var _fails := 0


func _initialize() -> void:
	# Autoloads sind hier noch nicht garantiert fertig → einen Frame warten
	await process_frame
	var settings: Node = root.get_node("Settings")
	var network: Node = root.get_node("Network")
	var extras: Node = root.get_node("Extras")
	# Eigenes Verzeichnis, damit der Test nichts beim Spieler verstellt
	DirAccess.make_dir_recursive_absolute(TEST_DIR)
	settings.path = TEST_DIR + "einstellungen.cfg"
	settings.base_dir = TEST_DIR
	settings.reload()
	extras.load_own()

	var menu: Control = load(MENU_SCENE).instantiate()
	root.add_child(menu)
	await process_frame

	_test_from_start(menu)
	_test_connecting(menu)
	await _test_from_lobby(menu, network)
	_test_colors_offline(menu, network)
	menu.queue_free()
	await process_frame
	await _test_any_mode(network, extras)

	# Aufräumen
	root.get_node("LanDiscovery").stop_search()
	network.leave()
	extras.clear_own("skin")
	settings.set_value(network.COLOR_WISH_SECTION, network.COLOR_WISH_KEY, -1)
	DirAccess.remove_absolute(TEST_DIR + "einstellungen.cfg")
	DirAccess.remove_absolute(TEST_DIR + "extras")
	# Die Bots auf dem Übungsplatz haben Sounds gestartet – vor dem Beenden anhalten
	for player: AudioStreamPlayer in root.get_node("Sfx").get_children():
		player.stop()
		player.stream = null
	await create_timer(0.5).timeout # Audio-Server gibt Wiedergaben verzögert frei
	DirAccess.remove_absolute(TEST_DIR)
	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


func _test_from_start(menu: Control) -> void:
	print("Aus dem Hauptmenü")
	var start_page: Control = menu.get_node("%StartSeite")
	var walrus_page: Control = menu.get_node("%WalrossSeite")
	var start_button: Button = menu.get_node("%WalrossStartKnopf")
	_check(start_page.visible and start_button.visible and not start_button.disabled,
		"Startseite zeigt den Knopf „Mein Walross gestalten …“")
	start_button.pressed.emit()
	_check(walrus_page.visible and not start_page.visible, "Knopf öffnet die Walross-Seite")
	_press_done(menu)
	_check(start_page.visible and not walrus_page.visible, "„Fertig“ führt zurück ins Hauptmenü")


func _test_connecting(menu: Control) -> void:
	print("Während des Verbindens")
	menu._set_connecting(true)
	_check(menu.get_node("%WalrossStartKnopf").disabled and menu.get_node("%HostKnopf").disabled
		and menu.get_node("%IpKnopf").disabled, "Walross-, Host- und IP-Knopf sind gesperrt")
	menu._on_connection_failed("Test: Verbindung fehlgeschlagen")
	_check(not menu.get_node("%WalrossStartKnopf").disabled and not menu.get_node("%HostKnopf").disabled
		and not menu.get_node("%IpKnopf").disabled, "Nach dem Fehlschlag wieder freigegeben")
	menu._set_status("")


func _test_from_lobby(menu: Control, network: Node) -> void:
	print("Aus der Lobby")
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(TEST_PORT, 4)
	_check(err == OK, "Lokaler ENet-Server läuft auf Port %d" % TEST_PORT)
	if err != OK:
		return
	network.multiplayer.multiplayer_peer = peer
	network.players = {1: {"name": "Host", "color": 2}}
	network.players_changed.emit()
	await process_frame
	menu._show_lobby()
	var lobby_page: Control = menu.get_node("%LobbySeite")
	var walrus_page: Control = menu.get_node("%WalrossSeite")
	menu.get_node("%WalrossKnopf").pressed.emit()
	_check(walrus_page.visible and not lobby_page.visible, "Lobby-Knopf öffnet die Walross-Seite")
	var skin_tab: Node = _skin_tab(menu)
	_check(skin_tab._color_label.text.begins_with("Farbe"), "In der Lobby heißt es „Farbe“")
	_check(skin_tab._color_buttons[2].button_pressed, "Markiert ist die vergebene Farbe")
	_press_done(menu)
	_check(lobby_page.visible and not walrus_page.visible, "„Fertig“ führt zurück in die Lobby")


func _test_colors_offline(menu: Control, network: Node) -> void:
	print("Farben nach der Lobby")
	network.players = {1: {"name": "Host", "color": 2}, 2: {"name": "Gast", "color": 5}}
	network.players_changed.emit()
	var skin_tab: Node = _skin_tab(menu)
	_check(skin_tab._color_buttons[5].disabled, "In der Lobby ist die Farbe des Gastes gesperrt")
	root.get_node("Settings").set_value(network.COLOR_WISH_SECTION, network.COLOR_WISH_KEY, 7)
	network.leave()
	menu._show_start()
	var any_disabled := false
	for button: Button in skin_tab._color_buttons:
		any_disabled = any_disabled or button.disabled
	_check(not any_disabled, "Nach Network.leave() ist keine Farbe gesperrt")
	_check(skin_tab._color_buttons[7].button_pressed and not skin_tab._color_buttons[2].button_pressed,
		"Markiert ist der Farbwunsch")
	_check(skin_tab._color_label.text.begins_with("Wunschfarbe"), "Das Label sagt „Wunschfarbe“")


func _test_any_mode(network: Node, extras: Node) -> void:
	print("Gilt unabhängig vom Modus")
	var look := WalrusLook.new()
	look.hat = "krone"
	extras.set_own("skin", look.to_bytes())
	network.request_color(4)
	var sandbox: Node = load(SANDBOX_SCENE).instantiate()
	root.add_child(sandbox)
	await process_frame
	var walrus: Node = sandbox.herd.get_walrus(1)
	_check(walrus != null and walrus.color == network.PLAYER_COLORS[4],
		"Übungsplatz: Walross 1 hat die Wunschfarbe")
	_check(network.players[2]["color"] == 5, "Bots bekommen die nächsten Farben")
	_check(extras.get_look(1).hat == "krone", "Übungsplatz: Walross 1 trägt den Hut")
	sandbox.queue_free()
	await process_frame
	network.players = {}


# ---------------------------------------------------------------------------
# Hilfsfunktionen
# ---------------------------------------------------------------------------

func _skin_tab(menu: Control) -> Node:
	return menu._walrus_page.tabs.get_child(0)


## Den Knopf „Fertig“ der Walross-Seite drücken.
func _press_done(menu: Control) -> void:
	for child in menu._walrus_page.get_children():
		if child is Button and child.text == "Fertig":
			child.pressed.emit()
			return
	_check(false, "Knopf „Fertig“ gefunden")


func _check(condition: bool, text: String) -> void:
	print(("  ✓ " if condition else "  ✗ ") + text)
	if not condition:
		_fails += 1
