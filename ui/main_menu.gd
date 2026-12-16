extends Control
## Hauptmenü und Lobby.
##
## Drei „Seiten“ in einer Szene:
## - StartSeite: Name eingeben, Walross gestalten, hosten, Spiel suchen oder
##   per IP beitreten
## - LobbySeite: Spielerliste, Modus-Auswahl, Start (nur Host); ab einem
##   gewerteten Match außerdem „Siegerehrung starten“ und „Neuer Abend“ (nur Host)
## - WalrossSeite: „Mein Walross“ gestalten (Skin, Stimme, Foto), mit Vorschau.
##   Zwei Eingänge (StartSeite und LobbySeite); „Fertig“ führt zurück in die
##   Lobby, wenn man verbunden ist, sonst ins Hauptmenü.
##
## Test-Argumente (siehe core/dev_args.gd):
##   --name=Horst  --host  --bots=3  --join=IP  --autostart=3  --autostart-delay=SEK  --quit=SEKUNDEN

## Szene, die den Match-Ablauf steuert (lädt dann den Modus).
const MATCH_SCENE := "res://core/match/match.tscn"
## Siegerehrung (Abend-Wertung, siehe core/evening.gd).
const CEREMONY_SCENE := "res://ui/award_ceremony.tscn"
## Mindestens so viele Spieler braucht ein Match (Bots zählen mit).
const MIN_PLAYERS := 2
## Die Liste der Bots wird höchstens so hoch, darüber hinaus wird gescrollt.
const BOT_LIST_MAX_HEIGHT := 100.0

## Host: startet automatisch, sobald so viele Spieler da sind (0 = aus).
var _autostart_players := 0
## Host: so viele Sekunden nach Erreichen der Spielerzahl starten.
var _autostart_delay := 0.0
## Test-Argumente nur beim ersten Öffnen des Menüs auswerten
## (nicht nochmal, wenn man nach einem Match zurückkommt).
static var _dev_args_done := false
var _walrus_page: WalrusPage
## Rückfrage vor „Neuer Abend“.
var _new_evening_dialog: ConfirmationDialog
## Für welchen Modus die Felder in %ModusOptionen gebaut sind.
var _options_mode_id := ""
## Options-Schlüssel → Eingabefeld (OptionButton oder CheckBox)
var _option_fields: Dictionary = {}


func _ready() -> void:
	%HostKnopf.pressed.connect(_on_host_pressed)
	%BeitretenKnopf.pressed.connect(_on_join_found_pressed)
	%IpKnopf.pressed.connect(_on_join_ip_pressed)
	%IpEingabe.text_submitted.connect(func(_t): _on_join_ip_pressed())
	%BeendenKnopf.pressed.connect(func(): get_tree().quit())
	%SpieleListe.item_selected.connect(func(_i): %BeitretenKnopf.disabled = false)
	%SpieleListe.item_activated.connect(func(_i): _on_join_found_pressed())
	%VerlassenKnopf.pressed.connect(_on_leave_pressed)
	%StartKnopf.pressed.connect(_on_start_pressed)
	%ModusAuswahl.item_selected.connect(_on_mode_selected)
	%WalrossKnopf.pressed.connect(_show_walrus_page)
	%WalrossStartKnopf.pressed.connect(_show_walrus_page)
	%EhrungKnopf.pressed.connect(_on_ceremony_pressed)
	%BotKnopf.pressed.connect(func(): Network.add_bot())
	%AuffuellenAuswahl.add_item("Aus")
	%AuffuellenAuswahl.set_item_metadata(0, 0)
	for target in range(2, Network.MAX_PLAYERS + 1):
		%AuffuellenAuswahl.add_item("%d Spieler" % target)
		%AuffuellenAuswahl.set_item_metadata(%AuffuellenAuswahl.item_count - 1, target)
	%AuffuellenAuswahl.item_selected.connect(func(i):
		Network.set_bot_fill(%AuffuellenAuswahl.get_item_metadata(i)))
	%NeuerAbendKnopf.pressed.connect(_on_new_evening_pressed)
	_new_evening_dialog = ConfirmationDialog.new()
	_new_evening_dialog.title = "Neuer Abend"
	_new_evening_dialog.dialog_text = "Wirklich einen neuen Abend beginnen?
Alle Siege, Punkte und Preise dieses Abends werden gelöscht."
	_new_evening_dialog.ok_button_text = "Ja, neuer Abend"
	_new_evening_dialog.cancel_button_text = "Abbrechen"
	_new_evening_dialog.confirmed.connect(_on_new_evening_confirmed)
	add_child(_new_evening_dialog)

	Network.players_changed.connect(_update_lobby)
	Network.lobby_changed.connect(_update_lobby)
	Network.joined.connect(_on_joined)
	Network.connection_failed.connect(_on_connection_failed)
	Network.disconnected.connect(_on_disconnected)
	Network.game_started.connect(_on_game_started)
	Evening.ceremony_started.connect(_on_ceremony_started)
	Evening.changed.connect(_update_lobby)
	LanDiscovery.hosts_changed.connect(_update_game_list)
	Extras.changed.connect(func(_id, _key): _update_lobby())
	Extras.transfer_changed.connect(_update_lobby)
	%SpielerListe.fixed_icon_size = Vector2i(FacePhoto.ICON_SIZE, FacePhoto.ICON_SIZE)

	%NameEingabe.text = Settings.get_value("spieler", "name", "")
	%IpEingabe.text = Settings.get_value("spieler", "letzte_ip", "")

	var mic_panel := MicPanel.new()
	mic_panel.calibration_succeeded.connect(_on_calibration_succeeded)
	%MikrofonBereich.add_child(mic_panel)
	_walrus_page = WalrusPage.new()
	_walrus_page.done.connect(_close_walrus_page)
	%WalrossSeite.add_child(_walrus_page)

	for mode_id in ModeRegistry.get_mode_ids():
		%ModusAuswahl.add_item(ModeRegistry.get_mode_name(mode_id))
		%ModusAuswahl.set_item_metadata(%ModusAuswahl.item_count - 1, mode_id)

	# Kommen wir nach einem Match zurück, sind wir noch verbunden → Lobby zeigen.
	if Network.is_online():
		_show_lobby()
	else:
		_show_start()
		# z. B. „Verbindung zum Host getrennt“ aus dem Match
		_set_status(Network.last_message)
		Network.last_message = ""

	_handle_dev_args()


# ---------------------------------------------------------------------------
# Seiten wechseln
# ---------------------------------------------------------------------------

func _show_start() -> void:
	%Titelbild.visible = true
	%StartSeite.visible = true
	%LobbySeite.visible = false
	%WalrossSeite.visible = false
	%BeitretenKnopf.disabled = true
	LanDiscovery.start_search()
	_update_game_list()


func _show_lobby() -> void:
	%Titelbild.visible = false
	%StartSeite.visible = false
	%LobbySeite.visible = true
	%WalrossSeite.visible = false
	LanDiscovery.stop_search()
	_set_status("")
	_update_lobby()


## Seite „Mein Walross“, aus dem Hauptmenü oder aus der Lobby. Aus der Lobby
## laufen Spielerliste und Autostart im Hintergrund weiter, aus dem Hauptmenü
## die LAN-Suche.
func _show_walrus_page() -> void:
	%Titelbild.visible = false
	%StartSeite.visible = false
	%LobbySeite.visible = false
	%WalrossSeite.visible = true
	_set_status("")


## „Fertig“: zurück dorthin, wo man herkam.
func _close_walrus_page() -> void:
	if Network.is_online():
		_show_lobby()
	else:
		_show_start()


## Nach gelungenem Brüll-Test: Fehlen noch eigene Sounds, gleich den Reiter
## „Stimme“ öffnen.
func _on_calibration_succeeded() -> void:
	if %LobbySeite.visible and not Extras.missing_voices().is_empty():
		_show_walrus_page()
		_walrus_page.show_voice_tab()
		_walrus_page.voice_tab.show_info("Brüll-Test geschafft! Jetzt noch deine eigenen Schreie aufnehmen.")


# ---------------------------------------------------------------------------
# Startseite
# ---------------------------------------------------------------------------

func _entered_name() -> String:
	var player_name: String = %NameEingabe.text.strip_edges()
	Settings.set_value("spieler", "name", player_name)
	return player_name


func _on_host_pressed() -> void:
	var err := Network.host_game(_entered_name())
	if err != OK:
		_set_status("Hosten fehlgeschlagen: %s. Läuft schon ein Spiel auf diesem PC?" % error_string(err))
		return
	_show_lobby()


func _on_join_found_pressed() -> void:
	var selected: PackedInt32Array = %SpieleListe.get_selected_items()
	if selected.is_empty():
		return
	var host: Dictionary = %SpieleListe.get_item_metadata(selected[0])
	_join(host["ip"])


func _on_join_ip_pressed() -> void:
	var ip: String = %IpEingabe.text.strip_edges()
	if not ip.is_valid_ip_address():
		_set_status("Das sieht nicht nach einer IP-Adresse aus (Beispiel: 192.168.0.10).")
		return
	Settings.set_value("spieler", "letzte_ip", ip)
	_join(ip)


func _join(ip: String) -> void:
	var err := Network.join_game(ip, _entered_name())
	if err != OK:
		_set_status("Beitreten fehlgeschlagen: %s" % error_string(err))
		return
	_set_status("Verbinde mit %s ..." % ip)
	%BeitretenKnopf.disabled = true
	_set_connecting(true)


## Während „Verbinde mit …“ sind Hosten, Beitreten per IP und „Mein Walross“
## gesperrt (sonst risse die Anmeldung den Spieler aus der Walross-Seite).
func _set_connecting(connecting: bool) -> void:
	%HostKnopf.disabled = connecting
	%IpKnopf.disabled = connecting
	%WalrossStartKnopf.disabled = connecting


func _on_joined() -> void:
	_show_lobby()


func _on_connection_failed(reason: String) -> void:
	_show_start()
	_set_status(reason)
	Network.last_message = ""
	_set_connecting(false)


func _on_disconnected(reason: String) -> void:
	_on_connection_failed(reason)


func _update_game_list() -> void:
	%SpieleListe.clear()
	%BeitretenKnopf.disabled = true
	for host in LanDiscovery.found_hosts.values():
		var text := "%s  –  %s  –  %d/%d Spieler  –  %s" % [
			host["name"], host["mode"], host["players"], host["max"], host["ip"]]
		if host["in_game"]:
			text += "  (Match läuft)"
		var index: int = %SpieleListe.add_item(text)
		%SpieleListe.set_item_metadata(index, host)
		%SpieleListe.set_item_disabled(index, host["in_game"] or host["players"] >= host["max"])
	if LanDiscovery.found_hosts.is_empty():
		var index: int = %SpieleListe.add_item("Noch keine Spiele gefunden ...")
		%SpieleListe.set_item_disabled(index, true)


# ---------------------------------------------------------------------------
# Lobby
# ---------------------------------------------------------------------------

func _update_lobby() -> void:
	# Offline gibt es keine Lobby zu aktualisieren (Walross-Seite aus dem Hauptmenü).
	if not Network.is_online() or not (%LobbySeite.visible or %WalrossSeite.visible):
		return
	var host_name := Network.player_name(1)
	if Network.is_host():
		%LobbyInfo.text = "Du bist der Host. Andere finden dein Spiel automatisch oder per IP: %s" \
			% ", ".join(_own_ip_addresses())
	else:
		%LobbyInfo.text = "Lobby von %s. Warte, bis der Host das Match startet." % host_name

	%SpielerText.text = "Spieler (%d/%d):" % [Network.players.size(), Network.MAX_PLAYERS]
	%SpielerListe.clear()
	for peer_id: int in _sorted_player_ids():
		var text := Extras.full_name(peer_id)
		if Network.is_bot(peer_id):
			text += "  (Bot, füllt auf)" if Network.players[peer_id].get("fill", false) else "  (Bot)"
		if peer_id == 1:
			text += "  (Host)"
		if peer_id == Network.my_id():
			text += "  (du)"
		# Foto als kleines rundes Symbol (ohne Foto: kein Symbol)
		var index: int = %SpielerListe.add_item(text, Extras.get_look(peer_id).photo_icon)
		%SpielerListe.set_item_custom_fg_color(index, Network.player_color(peer_id))
	_update_bot_area()

	# Modus-Auswahl: nur der Host darf ändern.
	%ModusAuswahl.disabled = not Network.is_host()
	for i in %ModusAuswahl.item_count:
		if %ModusAuswahl.get_item_metadata(i) == Network.lobby_mode_id:
			%ModusAuswahl.select(i)
	%ModusBeschreibung.text = ModeRegistry.get_mode_description(Network.lobby_mode_id)
	_update_mode_options()

	var enough := Network.players.size() >= MIN_PLAYERS
	%StartKnopf.visible = Network.is_host()
	%StartKnopf.disabled = not enough
	%StartKnopf.text = "Match starten!" if enough else "Warte auf Mitspieler oder Bots (min. %d) ..." % MIN_PLAYERS
	if enough and Network.is_host():
		# Starten geht immer – was fehlt, wird im Match gedrosselt nachgeliefert.
		var loading := Extras.pending_peers().size()
		if loading > 0:
			%StartKnopf.text += "  (Extras laden noch bei %d Spieler%s)" % [loading, "n" if loading > 1 else ""]

	# Abend-Wertung: nur der Host, ab einem gewerteten Match
	%AbendZeile.visible = Network.is_host() and Evening.match_count > 0
	%AbendText.text = "Heute Abend: %d gewertete%s Match%s" % [Evening.match_count,
		"s" if Evening.match_count == 1 else "", "" if Evening.match_count == 1 else "es"]

	if Network.is_host() and _autostart_players > 0 and Network.players.size() >= _autostart_players:
		_autostart_players = 0
		_autostart()


## Erst die Menschen (IDs aufsteigend), dann die Bots in der Reihenfolge, in
## der sie gekommen sind (IDs absteigend).
func _sorted_player_ids() -> Array:
	var ids: Array = Network.players.keys()
	ids.sort_custom(func(a: int, b: int) -> bool:
		if (a < 0) != (b < 0):
			return b < 0
		return a > b if a < 0 else a < b)
	return ids


## Bereich „Bots“: nur für den Host.
func _update_bot_area() -> void:
	%BotBereich.visible = Network.is_host()
	if not Network.is_host():
		return
	var full: bool = Network.players.size() - Network.fill_bot_count() >= Network.MAX_PLAYERS
	%BotKnopf.disabled = full
	%BotKnopf.tooltip_text = "Die Lobby ist voll (%d Spieler)." % Network.MAX_PLAYERS if full else ""
	for i in %AuffuellenAuswahl.item_count:
		if %AuffuellenAuswahl.get_item_metadata(i) == Network.bot_fill_target:
			%AuffuellenAuswahl.select(i)
	_build_bot_list()


## Eine Zeile je Bot: feste mit „Entfernen“, auffüllende mit Hinweis.
func _build_bot_list() -> void:
	for child in %BotListe.get_children():
		%BotListe.remove_child(child)
		child.queue_free()
	for peer_id: int in _sorted_player_ids():
		if not Network.is_bot(peer_id):
			continue
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 8)
		var label := Label.new()
		label.text = Network.player_name(peer_id)
		label.custom_minimum_size.x = 160
		label.add_theme_color_override("font_color", Network.player_color(peer_id))
		row.add_child(label)
		if Network.players[peer_id].get("fill", false):
			var hint := Label.new()
			hint.text = "füllt auf – geht, sobald jemand beitritt"
			row.add_child(hint)
		else:
			var button := Button.new()
			button.text = "Entfernen"
			button.tooltip_text = "Bot entfernen"
			button.pressed.connect(func(): Network.remove_bot(peer_id))
			row.add_child(button)
		%BotListe.add_child(row)
	var height: float = %BotListe.get_combined_minimum_size().y
	%BotScroll.custom_minimum_size.y = minf(height, BOT_LIST_MAX_HEIGHT)
	%BotScroll.visible = %BotListe.get_child_count() > 0


## Test-Hilfe: automatisch starten (optional nach --autostart-delay Sekunden).
func _autostart() -> void:
	if _autostart_delay > 0.0:
		print("[Lobby] Autostart in %.1f s" % _autostart_delay)
		await get_tree().create_timer(_autostart_delay).timeout
		if not Network.is_host() or Network.in_game:
			return
	_on_start_pressed()


## Lobby-Optionen des Modus anzeigen. Die Felder werden nur bei einem
## Moduswechsel neu gebaut, sonst nur die Werte aktualisiert. Nur der Host
## darf ändern.
func _update_mode_options() -> void:
	var mode_id := Network.lobby_mode_id
	if mode_id != _options_mode_id:
		_build_mode_options(mode_id)
	var values := ModeRegistry.default_options(mode_id)
	values.merge(Network.lobby_options, true)
	for key in _option_fields:
		var field: Control = _option_fields[key]
		if field is OptionButton:
			for i in field.item_count:
				if field.get_item_metadata(i) == values.get(key):
					field.select(i)
			field.disabled = not Network.is_host()
		elif field is CheckBox:
			field.set_pressed_no_signal(values.get(key) == true)
			field.disabled = not Network.is_host()


func _build_mode_options(mode_id: String) -> void:
	_options_mode_id = mode_id
	_option_fields.clear()
	for child in %ModusOptionen.get_children():
		child.queue_free()
	for option in ModeRegistry.get_lobby_options(mode_id):
		var key: String = option["key"]
		var title := str(option.get("name", key))
		if option.has("werte"):
			var row := HBoxContainer.new()
			var label := Label.new()
			label.text = title + ":"
			row.add_child(label)
			var choice := OptionButton.new()
			for value in option["werte"]:
				choice.add_item(str(option["werte"][value]))
				choice.set_item_metadata(choice.item_count - 1, value)
			choice.item_selected.connect(func(i): Network.set_lobby_option(key, choice.get_item_metadata(i)))
			row.add_child(choice)
			%ModusOptionen.add_child(row)
			_option_fields[key] = choice
		else:
			var check := CheckBox.new()
			check.text = title
			check.toggled.connect(func(on): Network.set_lobby_option(key, on))
			%ModusOptionen.add_child(check)
			_option_fields[key] = check
	%ModusOptionen.visible = not _option_fields.is_empty()


func _on_mode_selected(index: int) -> void:
	Network.set_lobby_mode(%ModusAuswahl.get_item_metadata(index))


func _on_start_pressed() -> void:
	if Network.players.size() >= MIN_PLAYERS:
		Network.start_game()


func _on_leave_pressed() -> void:
	Network.leave()
	_show_start()
	_set_connecting(false)


func _on_ceremony_pressed() -> void:
	Evening.start_ceremony()


func _on_new_evening_pressed() -> void:
	_new_evening_dialog.popup_centered()


func _on_new_evening_confirmed() -> void:
	Evening.reset()


func _on_ceremony_started() -> void:
	print("[Lobby] Siegerehrung startet")
	get_tree().change_scene_to_file(CEREMONY_SCENE)


func _on_game_started(mode_id: String) -> void:
	print("[Lobby] Match startet: ", mode_id)
	if ResourceLoader.exists(MATCH_SCENE):
		get_tree().change_scene_to_file(MATCH_SCENE)
	else:
		_set_status("Match-Ablauf ist noch nicht eingebaut.")


# ---------------------------------------------------------------------------
# Hilfsfunktionen
# ---------------------------------------------------------------------------

func _set_status(text: String) -> void:
	%StatusText.text = text


## Eigene IPv4-Adressen im LAN (ohne 127.x und automatische 169.254.x).
## Typische Heimnetz-Adressen (192.168.x, 10.x) zuerst – 172.x sind oft
## virtuelle Adapter (WSL, Docker, VPN).
func _own_ip_addresses() -> PackedStringArray:
	var preferred := PackedStringArray()
	var others := PackedStringArray()
	for address in IP.get_local_addresses():
		if address.split(".").size() != 4 or address.begins_with("127.") \
				or address.begins_with("169.254."):
			continue
		if address.begins_with("192.168.") or address.begins_with("10."):
			preferred.append(address)
		else:
			others.append(address)
	preferred.append_array(others)
	return preferred if not preferred.is_empty() else PackedStringArray(["127.0.0.1"])


func _handle_dev_args() -> void:
	if _dev_args_done:
		return
	_dev_args_done = true
	var args := DevArgs.parse()
	if args.has("name"):
		%NameEingabe.text = args["name"]
	if args.has("autostart-delay"):
		_autostart_delay = float(args["autostart-delay"])
	if args.has("host"):
		_on_host_pressed()
		# --modus=arena: diesen Spielmodus wählen (sonst der erste der Config)
		if args.has("modus"):
			if ModeRegistry.has_mode(args["modus"]):
				Network.set_lobby_mode(args["modus"])
			else:
				push_warning("Unbekannter Spielmodus: %s" % args["modus"])
		# --bots=3: so viele feste Bots dazuholen
		for i in int(args.get("bots", "0")):
			Network.add_bot()
		# Erst jetzt scharf schalten: Modus und Bots stehen, bevor gestartet wird.
		if args.has("autostart"):
			_autostart_players = int(args["autostart"])
			# Verzögert: Ein sofortiger Start nähme die Szene noch in _ready weg.
			_update_lobby.call_deferred()
	elif args.has("join"):
		%IpEingabe.text = args["join"]
		_join(args["join"])
	# Mit --intro hat das Intro das Bildschirmfoto schon übernommen.
	if not args.has("intro"):
		DevArgs.screenshot_if_requested(self)
	DevArgs.quit_if_requested(get_tree())
