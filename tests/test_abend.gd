extends SceneTree
## Automatischer Test der Abend-Wertung und der Siegerehrung.
## Start: Godot_console.exe --headless --path . -s res://tests/test_abend.gd
##
## Prüft: eindeutige Namen, zwei Matches werden addiert, Neuverbinden bleibt
## eine Zeile, Rangfolge und Gleichstand, Sonderpreise („nicht vergeben“,
## geteilt), abgebrochenes Match ohne Matchsieg, Speichern/Laden und die
## 12-Stunden-Grenze, gezählte Fische und den Ablauf der Siegerehrung
## (Knopf in Lobby und auf dem Endbildschirm, Podest, Preise, zurück zur Lobby).
##
## Szenen werden erst zur Laufzeit geladen (sie nutzen die Autoloads).

const TEST_DIR := "user://test_abend/"
## Eigener Port für den lokalen ENet-Server (nicht der Spiel-Port).
const TEST_PORT := 24691
const MENU_SCENE := "res://ui/main_menu.tscn"
const CEREMONY_SCENE := "res://ui/award_ceremony.tscn"

var _fails := 0
var _network: Node
var _evening: Node
var _stats: Node


func _initialize() -> void:
	# Autoloads sind hier noch nicht garantiert fertig → einen Frame warten
	await process_frame
	var settings: Node = root.get_node("Settings")
	_network = root.get_node("Network")
	_evening = root.get_node("Evening")
	_stats = root.get_node("Stats")
	# Eigenes Verzeichnis, damit der Test nichts beim Spieler verstellt
	DirAccess.make_dir_recursive_absolute(TEST_DIR)
	settings.path = TEST_DIR + "einstellungen.cfg"
	settings.base_dir = TEST_DIR
	settings.reload()
	_evening.path = TEST_DIR + "abend.cfg"
	_evening.reset()

	_test_unique_names()
	_test_record()
	_test_ranking()
	_test_bots_skipped()
	_test_awards()
	_test_save_load()
	await _test_fish()
	await _test_match_end()
	await _test_ceremony()

	# Aufräumen
	root.get_node("Announcer").stop()
	root.get_node("Music").stop()
	root.get_node("LanDiscovery").stop_search()
	_network.leave()
	_network.lobby_mode_id = ""
	_evening.reset()
	for player: AudioStreamPlayer in root.get_node("Sfx").get_children():
		player.stop()
		player.stream = null
	if current_scene:
		current_scene.queue_free()
	await create_timer(0.5).timeout # Audio-Server gibt Wiedergaben verzögert frei
	DirAccess.remove_absolute(TEST_DIR + "einstellungen.cfg")
	DirAccess.remove_absolute(TEST_DIR)
	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------------------
# Namen
# ---------------------------------------------------------------------------

func _test_unique_names() -> void:
	print("Eindeutige Namen")
	_network.players = {1: {"name": "Walross", "color": 0}}
	_check(_network.unique_name("Horst") == "Horst", "Freier Name bleibt")
	_check(_network.unique_name("Walross") == "Walross 2", "Das zweite „Walross“ heißt „Walross 2“")
	_check(_network.unique_name("WALROSS") == "WALROSS 2", "Vergleich ohne Groß-/Kleinschreibung")
	_network.players[2] = {"name": "Walross 2", "color": 1}
	_check(_network.unique_name("Walross") == "Walross 3", "Ist „Walross 2“ vergeben, kommt „Walross 3“")
	var long := "Abcdefghijklmnop" # 16 Zeichen = MAX_NAME_LENGTH
	_network.players[3] = {"name": long, "color": 2}
	var unique: String = _network.unique_name(long)
	_check(unique == "Abcdefghijklmn 2" and unique.length() <= _network.MAX_NAME_LENGTH,
		"Lange Namen werden vor der Nummer gekürzt (%s)" % unique)
	_network.players = {}


# ---------------------------------------------------------------------------
# Wertung
# ---------------------------------------------------------------------------

func _test_record() -> void:
	print("Zwei Matches werden addiert")
	_evening.reset()
	_network.players = {
		1: {"name": "Horst", "color": 3},
		2: {"name": "Erna", "color": 5},
		3: {"name": "Kalle", "color": 1},
	}
	var stats := {
		1: _stat_row({"rausschubser": 4, "lautester_schrei": -12.0}),
		2: _stat_row({"selbst_platscher": 2, "fische": 3, "lautester_schrei": -6.5}),
		3: _stat_row({}),
	}
	_evening.record_match(1, _scores({1: [3, 12], 2: [1, 5], 3: [0, 1]}), stats)
	# Erna verbindet sich neu (neue Peer-ID) und schreibt sich klein
	_network.players = {
		1: {"name": "Horst", "color": 3},
		7: {"name": "erna", "color": 6},
		3: {"name": "Kalle", "color": 1},
	}
	stats = {
		1: _stat_row({"rausschubser": 1, "lautester_schrei": -20.0}),
		7: _stat_row({"fische": 2, "lautester_schrei": -9.0}),
		3: _stat_row({"selbst_platscher": 1}),
	}
	_evening.record_match(7, _scores({1: [2, 8], 7: [3, 11], 3: [0, 0]}), stats)

	_check(_evening.match_count == 2, "Zwei Matches gewertet")
	_check(_evening.rows.size() == 3, "Neuverbinden mit neuer Peer-ID bleibt eine Zeile (%d Zeilen)" % _evening.rows.size())
	var horst: Dictionary = _evening.get_row("Horst")
	var erna: Dictionary = _evening.get_row("ERNA")
	_check(horst["match_siege"] == 1 and horst["runden_siege"] == 5 and horst["punkte"] == 20,
		"Horst: Siege und Punkte addiert")
	_check(horst["rausschubser"] == 5, "Rausschubser addiert")
	_check(is_equal_approx(horst["lautester_schrei"], -12.0), "Lautester Schrei ist das Maximum")
	_check(erna["match_siege"] == 1 and erna["fische"] == 5 and erna["selbst_platscher"] == 2,
		"Erna: Werte aus beiden Verbindungen in einer Zeile")
	_check(erna["peer_id"] == 7 and erna["color"] == 6, "Zeile merkt sich die neueste Peer-ID und Farbe")
	_check(_evening.get_row("Niemand") == null, "Unbekannter Name: keine Zeile")


func _test_bots_skipped() -> void:
	print("Bot-Zeilen werden übersprungen")
	var saved_rows: Dictionary = _evening.rows.duplicate(true)
	var saved_count: int = _evening.match_count
	_network._sync_players({
		1: {"name": "Horst", "color": 3},
		-1: {"name": "Bot Bernd", "color": 4, "bot": "mittel", "fill": false},
	})
	var wins: int = _evening.get_row("Horst")["match_siege"]
	_evening.record_match(-1, _scores({1: [0, 0], -1: [3, 15]}), {-1: _stat_row({"fische": 9})})
	_check(_evening.get_row("Bot Bernd") == null, "Ein Bot bekommt keine Zeile")
	_check(_evening.get_row("Horst")["match_siege"] == wins, "Gewinnt ein Bot, zählt kein Matchsieg")
	_network._known_players.clear()
	_evening.rows = saved_rows
	_evening.match_count = saved_count
	_evening.save()


func _test_ranking() -> void:
	print("Rangfolge")
	var ranking: Array = _evening.ranking()
	_check(_names(ranking) == ["Horst", "Erna", "Kalle"],
		"Matchsiege, dann Rundensiege, dann Punkte (%s)" % [_names(ranking)])
	# Gleichstand bei Matchsiegen und Rundensiegen → Punkte
	_evening.get_row("Erna")["runden_siege"] = 5
	_evening.get_row("Erna")["punkte"] = 30
	_check(_names(_evening.ranking())[0] == "Erna", "Gleiche Siege: mehr Punkte gewinnt")
	# Völliger Gleichstand → alphabetisch
	_evening.get_row("Erna")["punkte"] = 20
	_check(_names(_evening.ranking()) == ["Erna", "Horst", "Kalle"], "Völliger Gleichstand: alphabetisch")


func _test_awards() -> void:
	print("Sonderpreise")
	var awards: Array = _evening.awards()
	_check(awards.size() == 4, "Vier Preise")
	_check(_keys(awards) == ["preis_schrei", "preis_rausschubser", "preis_selbst", "preis_moewe"],
		"Reihenfolge: Schrei, Rausschubser, Selbst-Platscher, Möwe")
	var cry: Dictionary = awards[0]
	_check(cry["namen"] == ["Erna"] and is_equal_approx(cry["wert"], -6.5) and cry["text"] == "-6.5 dB",
		"Lautester Schrei: Erna mit -6.5 dB")
	_check(awards[1]["namen"] == ["Horst"] and awards[1]["wert"] == 5, "Meiste Rausschubser: Horst")
	_check(awards[3]["namen"] == ["Erna"] and awards[3]["wert"] == 5 and awards[3]["peer_ids"] == [7],
		"Fleißigste Möwe: Erna (5 Fische)")
	# Gleichstand: Selbst-Platscher Erna 2, Kalle 1 → Kalle auf 2 heben
	_evening.get_row("Kalle")["selbst_platscher"] = 2
	_check(_evening.awards()[2]["namen"] == ["Erna", "Kalle"], "Gleichstand: beide teilen sich den Preis")

	# Ohne Werte: nicht vergeben
	var saved: Dictionary = _evening.rows.duplicate(true)
	for row in _evening.rows.values():
		row["lautester_schrei"] = -100.0
		row["fische"] = 0
	awards = _evening.awards()
	_check(awards[0]["namen"].is_empty() and awards[0]["text"] == "nicht vergeben",
		"Niemand hat ins Mikro geschrien: „nicht vergeben“")
	_check(awards[3]["namen"].is_empty() and awards[3]["text"] == "nicht vergeben",
		"Keine Fische: „nicht vergeben“")
	_evening.rows = saved


func _test_save_load() -> void:
	print("Speichern und Laden")
	_evening.save()
	var before: Array = _evening.ranking()
	_evening.rows.clear()
	_evening.match_count = 0
	_evening.load_evening()
	_check(_evening.match_count == 2 and _evening.ranking() == before, "Stand übersteht Neustart")

	var config := ConfigFile.new()
	config.load(_evening.path)
	var now := int(Time.get_unix_time_from_system())
	config.set_value("abend", "gespeichert", now - 11 * 3600)
	config.save(_evening.path)
	_evening.load_evening()
	_check(_evening.match_count == 2, "11 Stunden alter Stand gilt noch")
	config.set_value("abend", "gespeichert", now - 13 * 3600)
	config.save(_evening.path)
	_evening.load_evening()
	_check(_evening.match_count == 0 and _evening.rows.is_empty(), "Älter als 12 Stunden: neuer Abend")

	_evening.reset()
	_check(not FileAccess.file_exists(_evening.path), "„Neuer Abend“ löscht die Datei")


# ---------------------------------------------------------------------------
# Fische
# ---------------------------------------------------------------------------

func _test_fish() -> void:
	print("Geister-Möwe: Fische werden gezählt")
	var players := {}
	var ids: Array[int] = []
	for i in 3:
		players[i + 1] = {"name": "Walross %d" % (i + 1), "color": i}
		ids.append(i + 1)
	_network.players = players
	_stats.reset(ids)
	_check(_stats.get_value(2, "fische") == 0, "Stats kennt „fische“ (Start 0)")
	var mode: Node = load("res://modes/eisscholle/eisscholle.tscn").instantiate()
	mode.settings = root.get_node("ModeRegistry").get_settings("eisscholle")
	mode.player_ids = ids
	root.add_child(mode)
	mode.setup_mode()
	mode.prepare_round(1)
	await process_frame
	mode.begin_round()
	mode._walrus_fell(mode.herd.get_walrus(2))
	_check(mode.gulls.has(2), "Walross 2 ist jetzt eine Möwe")
	var input_sync: Node = root.get_node("InputSync")
	input_sync.set_input(2, {"dir": Vector2.ZERO, "sprint": true, "tusk": false, "anchor": false})
	mode.gulls[2]["cooldown"] = 0.0
	mode._update_gulls(0.016)
	mode._update_gulls(0.016) # Abklingzeit läuft: kein zweiter Fisch
	_check(_stats.get_value(2, "fische") == 1, "Abgeworfener Fisch zählt einmal (%d)" % _stats.get_value(2, "fische"))
	input_sync.clear()
	mode.end_round()
	mode.free()
	_stats.reset([])


# ---------------------------------------------------------------------------
# Matchende: regulär und abgebrochen
# ---------------------------------------------------------------------------

func _test_match_end() -> void:
	print("Abgebrochenes Match zählt ohne Matchsieg")
	_evening.reset()
	var match_node: Node = await _start_match({1: {"name": "Horst", "color": 0}, 2: {"name": "Erna", "color": 1}})
	match_node.scores[1]["siege"] = 2
	match_node.scores[1]["punkte"] = 9
	_stats.add(1, "rausschubser", 3)
	_network.players.erase(2)
	_network.player_left.emit(2)
	var horst: Variant = _evening.get_row("Horst")
	_check(_evening.match_count == 1 and horst != null, "Abgebrochenes Match wird gewertet")
	if horst:
		_check(horst["match_siege"] == 0, "… aber ohne Matchsieg")
		_check(horst["runden_siege"] == 2 and horst["punkte"] == 9 and horst["rausschubser"] == 3,
			"… Punkte und Statistik zählen")
	_check(_evening.get_row("Erna") != null, "Wer vorzeitig ging, steht trotzdem in der Wertung")
	match_node.free()

	print("Reguläres Matchende mit Knopf „Siegerehrung starten“")
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_server(TEST_PORT, 4)
	_check(err == OK, "Lokaler ENet-Server läuft auf Port %d" % TEST_PORT)
	if err != OK:
		return
	_network.multiplayer.multiplayer_peer = peer
	match_node = await _start_match({1: {"name": "Horst", "color": 0}, 2: {"name": "Erna", "color": 1}})
	match_node.scores[2]["siege"] = 3
	match_node._end_match()
	_check(_evening.get_row("Erna")["match_siege"] == 1, "Reguläres Matchende: Matchsieg zählt")
	_check(_evening.match_count == 2, "Zwei Matches gewertet")
	var button: Node = match_node.hud.find_child("EhrungKnopf", true, false)
	_check(button is Button and button.is_visible_in_tree(), "Endbildschirm (Host): Knopf „Siegerehrung starten“")
	match_node.free()
	_network.in_game = false


func _start_match(players: Dictionary) -> Node:
	_network._sync_players(players) # merkt sich Namen auch nach dem Verlassen
	_network.lobby_mode_id = "eisscholle"
	var match_node: Node = load("res://core/match/match.tscn").instantiate()
	root.add_child(match_node)
	for id in players:
		match_node._ready_peers[id] = true
	await process_frame
	return match_node


# ---------------------------------------------------------------------------
# Siegerehrung
# ---------------------------------------------------------------------------

func _test_ceremony() -> void:
	print("Siegerehrung aus der Lobby")
	if not _network.is_host():
		_check(false, "Test braucht den lokalen ENet-Server")
		return
	# Drei Spieler; Kalle ist schon gegangen
	_network.players = {1: {"name": "Horst", "color": 0}, 2: {"name": "Erna", "color": 1}}
	_network.players_changed.emit()
	_evening.get_row("Horst")["lautester_schrei"] = -3.0
	_evening.record_match(0, _scores({1: [0, 0]}), {})
	var kalle: Dictionary = _evening._row_for("Kalle")
	kalle["peer_id"] = 3
	kalle["runden_siege"] = 1

	var started := [0]
	_evening.ceremony_started.connect(func(): started[0] += 1)
	var menu: Control = load(MENU_SCENE).instantiate()
	root.add_child(menu)
	await process_frame
	menu._show_lobby()
	var row: Control = menu.get_node("%AbendZeile")
	_check(row.visible, "Lobby (Host): Abend-Zeile ist sichtbar")
	_check(menu.get_node("%AbendText").text == "Heute Abend: 3 gewertete Matches", "Zahl der gewerteten Matches")

	# Neuer Abend mit Rückfrage
	menu.get_node("%NeuerAbendKnopf").pressed.emit()
	_check(menu._new_evening_dialog.visible, "„Neuer Abend“ fragt nach")
	menu._new_evening_dialog.hide()
	_check(_evening.match_count == 3, "Ohne Bestätigung bleibt der Abend")

	menu.get_node("%EhrungKnopf").pressed.emit()
	_check(started[0] == 1, "Knopf startet die Siegerehrung")
	_check(_network.in_game, "Während der Siegerehrung kann niemand beitreten")
	_check(_evening.ceremony_ranking.size() == 3 and _evening.ceremony_awards.size() == 4,
		"Rangliste und Preise kommen an")
	menu.queue_free()
	await process_frame
	await process_frame
	var ceremony: Node = current_scene
	var is_ceremony := ceremony != null and ceremony.scene_file_path == CEREMONY_SCENE
	_check(is_ceremony, "Lobby wechselt in die Siegerehrung")
	if not is_ceremony:
		return

	# Porträts: verbundene Spieler mit Extras, gegangene mit Ersatz
	var portrait: Control = load("res://ui/player_portrait.gd").for_row(_evening.get_row("Erna"), 100.0)
	_check(portrait.is_connected_player(), "Erna ist noch da: Porträt nutzt ihre Extras")
	portrait.peer_id = 3
	portrait.player_name = "Kalle"
	_check(not portrait.is_connected_player() and portrait.get_look() == null,
		"Kalle ist gegangen: gezeichnetes Walross in seiner Farbe")
	portrait.free()

	ceremony.advance(0.0)
	_check(ceremony.phase == "begruessung", "Beginnt mit der Begrüßung")
	ceremony.advance(ceremony.GREETING_TIME + 3.0)
	_check(ceremony.phase == "preis", "Dann die Sonderpreise")
	ceremony.advance(1000.0)
	_check(ceremony.is_finished(), "Ablauf endet mit dem Schlussbild")
	var shown_places := []
	for place in [1, 2, 3]:
		if ceremony._places[place]["column"].visible:
			shown_places.append(place)
	_check(shown_places == [1, 2, 3], "Podest zeigt Platz 1–3")
	var first_name: String = ceremony._places[1]["column"].get_node("Name").text
	_check(first_name == _evening.ceremony_ranking[0]["name"], "Platz 1 ist der Erste der Rangliste (%s)" % first_name)
	_check(ceremony._chief_label.visible
		and ceremony._chief_label.text == "%s – Walross-Häuptling des Abends" % first_name,
		"Häuptling: „%s“" % ceremony._chief_label.text)
	var grid: Node = ceremony.find_child("Preise", true, false)
	_check(grid != null and grid.get_child_count() == 12, "Schlussbild zeigt alle vier Preise")
	_check(ceremony._lobby_button.visible, "Host hat „Zurück zur Lobby“")

	ceremony._lobby_button.pressed.emit()
	_check(not _network.in_game, "Zurück zur Lobby: Beitreten wieder möglich")
	await process_frame
	await process_frame
	_check(current_scene != null and current_scene.scene_file_path == MENU_SCENE, "Siegerehrung führt zurück in die Lobby")

	# Neuer Abend bestätigen (im zurückgekehrten Menü)
	menu = current_scene
	menu._new_evening_dialog.confirmed.emit()
	_check(_evening.match_count == 0 and _evening.rows.is_empty(), "Bestätigter neuer Abend leert die Wertung")
	_check(not menu.get_node("%AbendZeile").visible, "Ohne gewertetes Match keine Abend-Zeile")
	_check(not _evening.start_ceremony(), "Ohne Wertung startet keine Siegerehrung")

	print("Siegerehrung mit nur zwei Spielern")
	var small: Control = load(CEREMONY_SCENE).instantiate()
	root.add_child(small)
	await process_frame
	var two: Array = [
		{"name": "Anna", "color": 2, "peer_id": 0, "match_siege": 1, "runden_siege": 3, "punkte": 9},
		{"name": "Bert", "color": 4, "peer_id": 0, "match_siege": 0, "runden_siege": 1, "punkte": 4},
	]
	small.start(two, [])
	small.skip_to_end()
	_check(small._places[1]["column"].visible and small._places[2]["column"].visible
		and not small._places[3]["column"].visible, "Nur vorhandene Plätze stehen auf dem Podest")
	_check(small._chief_label.text.begins_with("Anna – "), "Anna ist Häuptling")
	small.free()

	_network.leave()
	_check(not _evening.start_ceremony(), "Clients/offline können keine Siegerehrung starten")


# ---------------------------------------------------------------------------
# Hilfsfunktionen
# ---------------------------------------------------------------------------

## { id: [siege, punkte] } → Punktetafel wie in match.gd
func _scores(values: Dictionary) -> Dictionary:
	var result := {}
	for id in values:
		result[id] = {"siege": values[id][0], "punkte": values[id][1]}
	return result


func _stat_row(values: Dictionary) -> Dictionary:
	var row: Dictionary = _stats.DEFAULTS.duplicate()
	row.merge(values, true)
	return row


func _names(rows: Array) -> Array:
	return rows.map(func(r): return r["name"])


func _keys(awards: Array) -> Array:
	return awards.map(func(a): return a["key"])


func _check(condition: bool, text: String) -> void:
	print(("  ✓ " if condition else "  ✗ ") + text)
	if not condition:
		_fails += 1
