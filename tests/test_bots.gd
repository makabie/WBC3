extends SceneTree
## Automatischer Test: Bots in der Lobby.
## Start: Godot_console.exe --headless --path . -s res://tests/test_bots.gd
##
## Prüft: feste Bots (Namen, Farben, negative IDs, voll bei 12), Auffüllen,
## Platz machen für Menschen, Wunschfarben, LAN-Zählung, keine Änderung im
## Match, Extras und Abend-Wertung ohne Bots, den Bereich „Bots“ in der Lobby
## und ein ganzes Match Eisscholle mit 3 Bots.
##
## Szenen werden erst zur Laufzeit geladen (sie nutzen die Autoloads).

const TEST_DIR := "user://test_bots/"
## Eigener Port für den lokalen ENet-Server (nicht der Spiel-Port).
const TEST_PORT := 24692
const MENU_SCENE := "res://ui/main_menu.tscn"
const MATCH_SCENE := "res://core/match/match.tscn"

var _fails := 0
var _network: Node
var _settings: Node


func _initialize() -> void:
	# Autoloads sind hier noch nicht garantiert fertig → einen Frame warten
	await process_frame
	_network = root.get_node("Network")
	_settings = root.get_node("Settings")
	# Eigenes Verzeichnis, damit der Test nichts beim Spieler verstellt
	DirAccess.make_dir_recursive_absolute(TEST_DIR)
	_settings.path = TEST_DIR + "einstellungen.cfg"
	_settings.base_dir = TEST_DIR
	_settings.reload()
	var evening: Node = root.get_node("Evening")
	evening.path = TEST_DIR + "abend.cfg"
	evening.reset()

	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(TEST_PORT, 4)
	_check(err == OK, "Lokaler ENet-Server läuft auf Port %d" % TEST_PORT)
	if err == OK:
		_network.multiplayer.multiplayer_peer = peer
		_test_fixed_bots()
		_test_fill()
		_test_making_room()
		_test_colors()
		_test_in_game()
		_test_lan()
		_test_extras()
		_test_evening(evening)
		await _test_lobby()
		await _test_match()

	# Aufräumen
	root.get_node("Announcer").stop()
	root.get_node("Music").stop()
	root.get_node("LanDiscovery").stop_search()
	_network.leave()
	_network.lobby_mode_id = ""
	_network.match_settings = {}
	evening.reset()
	for player: AudioStreamPlayer in root.get_node("Sfx").get_children():
		player.stop()
		player.stream = null
	await create_timer(0.5).timeout # Audio-Server gibt Wiedergaben verzögert frei
	DirAccess.remove_absolute(TEST_DIR + "einstellungen.cfg")
	DirAccess.remove_absolute(TEST_DIR)
	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


func _reset() -> void:
	_network.in_game = false
	_network.bot_fill_target = 0
	_network.bot_fill_level = "mittel"
	_network._next_bot_id = -1
	_network._known_players.clear()
	_network._sync_players({1: {"name": "Horst", "color": 0}})


func _join(peer_id: int, player_name: String, wish: int = -1) -> void:
	_network._add_human(peer_id, player_name, wish)
	_network._sync_players(_network.players)


func _test_fixed_bots() -> void:
	print("Feste Bots")
	_reset()
	_check(not _network.is_bot(1), "Der Host ist kein Bot")
	_check(_network.add_bot(), "add_bot klappt")
	_check(_network.is_bot(-1) and _network.bot_level(-1) == "mittel", "Erster Bot hat ID -1, Stufe mittel")
	_check(_network.player_name(-1) == "Bot Bernd", "… und heißt Bot Bernd")
	_check(_network.player_color_index(-1) == 1, "… in der nächsten freien Farbe")
	_network.add_bot()
	_check(_network.player_name(-2) == "Bot Berta", "Zweiter Bot: ID -2, Bot Berta")
	_network.remove_bot(-1)
	_check(not _network.players.has(-1), "remove_bot entfernt den Bot")
	_check(_network.is_bot(-1), "… er bleibt aber als Bot bekannt")
	_network.add_bot()
	_check(_network.player_name(-3) == "Bot Bernd", "Der freie Name wird wieder vergeben, die ID nicht")
	_network.remove_bot(1)
	_check(_network.players.has(1), "remove_bot entfernt keine Menschen")

	_reset()
	_join(5, "Bot Bernd")
	_network.add_bot()
	_check(_network.player_name(-1) == "Bot Berta", "Heißt ein Mensch „Bot Bernd“, nimmt der Bot den nächsten Namen")

	_reset()
	for i in 11:
		_network.add_bot()
	_check(_network.players.size() == 12, "11 Bots und der Host: 12 Einträge")
	_check(not _network.add_bot() and _network.players.size() == 12, "Voll bei 12")
	var colors := {}
	var names := {}
	for info: Dictionary in _network.players.values():
		colors[info["color"]] = true
		names[info["name"]] = true
	_check(colors.size() == 12 and names.size() == 12, "Alle Farben und Namen sind verschieden")


func _test_fill() -> void:
	print("Auffüllen")
	_reset()
	_network.set_bot_fill(6)
	_check(_network.players.size() == 6 and _network.fill_bot_count() == 5, "Ziel 6: 5 auffüllende Bots")
	_check(_settings.get_value("bots", "auffuellen") == 6 and _settings.get_value("bots", "stufe") == "mittel",
		"Ziel und Stufe werden gespeichert")
	_network.set_bot_fill(12)
	_check(_network.players.size() == 12, "Ziel 12: 12 Einträge")
	_network.set_bot_fill(6)
	_check(_network.players.size() == 6 and _network.players.has(-5) and not _network.players.has(-6),
		"Zu viele: Die zuletzt gekommenen gehen")
	for invalid in [1, -3, 13]:
		_network.set_bot_fill(invalid)
		_check(_network.bot_fill_target == 6 and _network.players.size() == 6, "Ziel %d wird abgelehnt" % invalid)
	_network.remove_bot(-1)
	_check(_network.players.has(-1), "Auffüllende Bots lassen sich nicht einzeln entfernen")
	_network.set_bot_fill(0)
	_check(_network.players.size() == 1, "Ziel 0: keine auffüllenden Bots")

	_reset()
	for i in 4:
		_network.add_bot()
	_network.set_bot_fill(4)
	_check(_network.players.size() == 5 and _network.fill_bot_count() == 0,
		"Ziel kleiner als die Lobby: feste Bots bleiben, kein Auffüllen")

	_reset()
	_network.set_bot_fill(12)
	_check(_network.add_bot(), "Fester Bot geht auch, wenn auffüllende alles belegen")
	_check(_network.players.size() == 12 and _network.fill_bot_count() == 10, "… ein auffüllender macht Platz")


func _test_making_room() -> void:
	print("Platz machen")
	_reset()
	_network.add_bot()
	_network.set_bot_fill(6)
	_join(42, "Erna")
	_check(_network.players.size() == 6 and _network.fill_bot_count() == 3, "Ein Mensch kommt: immer noch 6")
	_check(_network.players.has(-1), "Der feste Bot bleibt")
	_check(not _network.players.has(-5), "Gegangen ist der zuletzt gekommene")
	_network._on_peer_disconnected(42)
	_check(not _network.players.has(42) and _network.players.size() == 6,
		"Geht der Mensch in der Lobby, füllt ein Bot wieder auf")

	_reset()
	_network.set_bot_fill(12)
	_check(_network.players.size() - _network.fill_bot_count() < _network.MAX_PLAYERS,
		"12 Einträge mit auffüllenden Bots gelten nicht als voll")
	_join(43, "Kalle")
	_check(_network.players.size() == 12 and _network.players.has(43), "Beitritt in die aufgefüllte Lobby")


func _test_colors() -> void:
	print("Farben")
	_reset()
	_network.add_bot() # Farbe 1
	_check(not _network.color_taken_by_other(1, 1), "Eine Bot-Farbe gilt nicht als belegt")
	_join(42, "Erna", 1)
	_check(_network.player_color_index(42) == 1, "Ein Neuer bekommt seine Wunschfarbe vom Bot")
	_check(not _network.player_color_index(-1) in [0, 1], "… und der Bot die nächste freie")
	var bot_color: int = _network.player_color_index(-1)
	_check(_network._apply_color_request(1, bot_color), "Farbwechsel auf eine Bot-Farbe klappt")
	_check(_network.player_color_index(1) == bot_color and _network.player_color_index(-1) != bot_color,
		"… der Bot weicht aus")
	_check(not _network._apply_color_request(1, 1), "Die Farbe eines Menschen bleibt gesperrt")

	_reset()
	_network.set_bot_fill(12)
	_join(42, "Erna")
	var colors := {}
	for info: Dictionary in _network.players.values():
		colors[info["color"]] = true
	_check(colors.size() == 12, "Ohne Wunsch in voller Lobby: trotzdem alle Farben verschieden")


func _test_in_game() -> void:
	print("Im Match")
	_reset()
	_network.add_bot()
	_network.set_bot_fill(4)
	_join(42, "Erna")
	var before: Dictionary = _network.players.duplicate(true)
	_network.in_game = true
	_check(not _network.add_bot(), "add_bot tut nichts")
	_network.remove_bot(-1)
	_network.set_bot_fill(8)
	_check(_network.players == before and _network.bot_fill_target == 4, "remove_bot und set_bot_fill auch nicht")
	_network._on_peer_disconnected(42)
	_check(_network.players.size() == 3, "Verlässt ein Mensch das Match, wird nicht aufgefüllt")
	_network.return_to_lobby()
	_check(_network.players.size() == 4, "Zurück in der Lobby füllt ein Bot den Platz")


func _test_lan() -> void:
	print("LAN-Liste")
	_reset()
	_network.add_bot()
	_network.set_bot_fill(8)
	var lan: Node = root.get_node("LanDiscovery")
	lan.start_advertising()
	if lan._host_socket == null:
		print("  (Port belegt, Antwort nicht geprüft)")
		return
	var asker := PacketPeerUDP.new()
	asker.bind(0)
	asker.set_dest_address("127.0.0.1", lan.DISCOVERY_PORT)
	asker.put_packet(lan.QUERY.to_utf8_buffer())
	for i in 50:
		OS.delay_msec(10)
		lan._answer_queries()
		if asker.get_available_packet_count() > 0:
			break
	var players := -1
	if asker.get_available_packet_count() > 0:
		var text := asker.get_packet().get_string_from_utf8()
		players = int(JSON.parse_string(text.substr(lan.REPLY_PREFIX.length()))["players"])
	_check(players == 2, "Gezählt werden Host und fester Bot, keine auffüllenden (%d)" % players)
	asker.close()
	lan.stop_advertising()


func _test_extras() -> void:
	print("Extras")
	var extras: Node = root.get_node("Extras")
	_reset()
	extras._queues.clear()
	_network.add_bot()
	_network.set_bot_fill(6)
	extras._own["skin"] = "{}".to_utf8_buffer()
	extras._publish_own("skin")
	extras._relay(1, "skin", "{}".to_utf8_buffer())
	_check(extras._queues.is_empty() and extras.pending_peers().is_empty(), "Keine Aufträge an Bot-IDs")
	extras._own.erase("skin")


func _test_evening(evening: Node) -> void:
	print("Abend-Wertung")
	evening.reset()
	_reset()
	_network.add_bot()
	evening.record_match(-1, {1: {"punkte": 4, "siege": 1}, -1: {"punkte": 9, "siege": 3}}, {-1: {"fische": 5}})
	_check(evening.rows.size() == 1 and evening.get_row("Horst") != null, "Nur Menschen bekommen eine Zeile")
	_check(evening.get_row("Horst")["match_siege"] == 0, "Gewinnt ein Bot, bekommt niemand den Matchsieg")
	evening.reset()


func _test_lobby() -> void:
	print("Lobby")
	_reset()
	var menu: Control = load(MENU_SCENE).instantiate()
	root.add_child(menu)
	await process_frame
	menu._show_lobby()
	var area: Control = menu.get_node("%BotBereich")
	var list: ItemList = menu.get_node("%SpielerListe")
	var start: Button = menu.get_node("%StartKnopf")
	var add: Button = menu.get_node("%BotKnopf")
	var fill: OptionButton = menu.get_node("%AuffuellenAuswahl")
	_check(area.visible, "Der Host sieht den Bereich „Bots“")
	_check(start.disabled and start.text == "Warte auf Mitspieler oder Bots (min. 2) ...", "Allein: Hinweis am Start-Knopf")
	_check(fill.item_count == 12 and fill.get_item_text(0) == "Aus" and fill.get_item_text(11) == "12 Spieler",
		"Auswahl: Aus, 2 … 12 Spieler")
	add.pressed.emit()
	_check(list.item_count == 2 and list.get_item_text(1).ends_with("Bot Bernd  (Bot)"), "Knopf holt Bot Bernd in die Liste")
	_check(not start.disabled and start.text == "Match starten!", "Mit einem Bot kann man starten")
	fill.item_selected.emit(2) # 3 Spieler
	_check(list.item_count == 3 and list.get_item_text(2).ends_with("(Bot, füllt auf)"), "Auswahl füllt auf, mit Zusatz")
	_join(42, "Erna")
	_network.set_bot_fill(4)
	_check(list.get_item_text(1).contains("Erna"), "Menschen stehen vor den Bots")
	var rows: Node = menu.get_node("%BotListe")
	_check(rows.get_child_count() == 2, "Eine Zeile je Bot")
	var remove: Node = rows.get_child(0).get_child(1)
	_check(remove is Button and remove.text == "Entfernen" and remove.tooltip_text == "Bot entfernen",
		"Fester Bot: Knopf „Entfernen“")
	var hint: Node = rows.get_child(1).get_child(1)
	_check(hint is Label and hint.text == "füllt auf – geht, sobald jemand beitritt", "Auffüllender Bot: Hinweis")
	remove.pressed.emit()
	_check(not _network.players.has(-1), "„Entfernen“ entfernt den Bot")

	_network.set_bot_fill(0)
	for i in 10:
		_network.add_bot()
	_check(_network.players.size() == 12 and add.disabled and add.tooltip_text == "Die Lobby ist voll (12 Spieler).",
		"Bei 12 festen Einträgen ist der Knopf gesperrt")

	# Sicht eines Clients
	_network.multiplayer.multiplayer_peer.close()
	var client := ENetMultiplayerPeer.new()
	client.create_client("127.0.0.1", TEST_PORT + 1000)
	_network.multiplayer.multiplayer_peer = client
	menu._update_bot_area()
	_check(not area.visible, "Clients sehen den Bereich „Bots“ nicht")
	client.close()
	var peer := ENetMultiplayerPeer.new()
	_check(peer.create_server(TEST_PORT, 4) == OK, "ENet-Server läuft wieder")
	_network.multiplayer.multiplayer_peer = peer
	menu.queue_free()
	await process_frame


func _test_match() -> void:
	print("Match: Eisscholle mit 3 Bots")
	_reset()
	for i in 3:
		_network.add_bot()
	var registry: Node = root.get_node("ModeRegistry")
	var settings: Dictionary = registry.effective_settings("eisscholle", {})
	settings.merge({"siege_fuer_match": 1, "countdown": 1.0, "schrumpfen_ab": 4.0,
		"zufallsevents": false, "powerups": false}, true)
	_network._start_game("eisscholle", settings)
	var started := Time.get_ticks_msec()
	var match_node: Node = load(MATCH_SCENE).instantiate()
	root.add_child(match_node)
	var herd: Node = match_node.mode.herd
	var deadline := started + 5000
	while not match_node._round_running and Time.get_ticks_msec() < deadline:
		await process_frame
	_check(match_node._round_running and match_node.round_number == 1,
		"Runde 1 beginnt nach weniger als 5 s (%.1f s)" % ((Time.get_ticks_msec() - started) / 1000.0))
	_check(herd._bot_ids.size() == 3 and not 1 in herd._bot_ids, "Die Herde steuert genau die Bots")
	herd.add_bot(1) # der Host sitzt im Test nicht am Rechner
	var positions := {}
	for id in [-1, -2, -3]:
		positions[id] = herd.get_walrus(id).position
	var moved := {}
	deadline = Time.get_ticks_msec() + 240000
	while not match_node.match_over and Time.get_ticks_msec() < deadline:
		await physics_frame
		for id in positions:
			var w: Node = herd.get_walrus(id)
			if w != null and w.position.distance_to(positions[id]) > 30.0:
				moved[id] = true
	_check(moved.size() == 3, "Alle Bot-Walrosse bewegen sich")
	_check(match_node.match_over, "Das Match endet von selbst (%.0f s)" % ((Time.get_ticks_msec() - started) / 1000.0))
	match_node.free()
	_network.in_game = false


func _check(condition: bool, text: String) -> void:
	print(("  ✓ " if condition else "  ✗ ") + text)
	if not condition:
		_fails += 1
