extends SceneTree
## Automatischer Test des Ansagers (Stimme, Warteschlange, Rufe im Match).
## Start: Godot_console.exe --headless --path . -s res://tests/test_ansager.gd
##
## Teil 1 prüft den Autoload „Announcer“ mit einer künstlichen Uhr.
## Teil 2 lässt den Modus „Eisscholle“ ohne Netzwerk laufen (Host = dieser PC)
## und prüft, wann er welche Rufe meldet.
## Teil 3 lädt das ganze Match und prüft, dass ein Urschrei bis ins HUD kommt.
## Zum Schluss ein kurzer Blick auf den Autoload „Music“.

const TEST_CONFIG := "user://test_stimme.cfg"
const CALLOUT_KEYS := ["doppel_platsch", "schollenbruch", "urschrei", "letztes_walross", "sudden_death"]

var _fails := 0
## Künstliche Uhr für den Announcer (ms)
var _now := 100000
## Vom Announcer gemeldete Rufe: [text, dauer]
var _lines: Array = []
## Vom Modus gemeldete Ruf-Schlüssel
var _callouts: Array = []
## Vom Modus gemeldete große Texte
var _announcements: Array = []


func _initialize() -> void:
	# Autoloads sind hier noch nicht garantiert fertig → einen Frame warten
	await process_frame
	root.get_node("Settings").path = "user://test_einstellungen.cfg"
	var announcer: Node = root.get_node("Announcer")
	announcer.line_started.connect(func(text, duration): _lines.append([text, duration]))

	_test_texts(announcer)
	announcer.clock = func(): return _now
	_test_queue(announcer)
	_test_urschrei(announcer)
	_test_text_only(announcer)
	announcer.clock = Callable()
	announcer.stop()
	announcer._last_urschrei = -announcer.URSCHREI_COOLDOWN_MSEC # Sperrzeit der Kunstuhr vergessen

	await _test_mode(announcer)
	await _test_match(announcer)
	_test_music(root.get_node("Music"))

	announcer.stop()
	root.get_node("Network").players = {}
	DirAccess.remove_absolute(TEST_CONFIG)
	DirAccess.remove_absolute("user://test_einstellungen.cfg")
	await create_timer(0.5).timeout # Audio-Server gibt Wiedergaben verzögert frei
	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------------------
# Teil 1: Announcer
# ---------------------------------------------------------------------------

func _test_texts(announcer: Node) -> void:
	print("Texte und Audiodateien")
	_check(announcer.get_text("urschrei") == "URSCHREI!", "Text kommt aus config/stimme.cfg")
	_check(announcer.get_text("sudden_death") == "SUDDEN DEATH!", "[aussprache] ändert den Untertitel nicht")
	_check(not announcer.has_key("doppel_platsch_x") and announcer.get_text("gibtsnicht") == "",
		"Unbekannter Schlüssel hat keinen Text")
	var missing := []
	for key in announcer.get_keys():
		if announcer.get_length(key) <= 0.0:
			missing.append(key)
	_check(missing.is_empty(), "Zu jedem Text gibt es eine Audiodatei (fehlend: %s)" % [missing])
	_check(announcer.get_keys().size() == 17, "17 Texte (Intro, Ansager, Siegerehrung): %d" % announcer.get_keys().size())
	for key in CALLOUT_KEYS:
		_check(announcer.has_key(key), "Ruf „%s“ ist bekannt" % key)
	_check(announcer.get_length("gibtsnicht") == 0.0, "Unbekannter Schlüssel: Länge 0")


func _test_queue(announcer: Node) -> void:
	print("Warteschlange")
	announcer.stop()
	_lines.clear()
	announcer.say("gibtsnicht")
	_check(_lines.is_empty() and not announcer.is_speaking(), "Unbekannter Schlüssel: nichts passiert")

	announcer.say("schollenbruch")
	var length: float = announcer.get_length("schollenbruch")
	_check(_lines.size() == 1 and _lines[0][0] == "SCHOLLENBRUCH!", "Ruf startet sofort mit Text")
	_check(_lines.size() == 1 and is_equal_approx(_lines[0][1], length), "Anzeigedauer = Länge der Audiodatei")
	_check(announcer.is_speaking(), "Ansager spricht")
	announcer.say("doppel_platsch")
	announcer.say("letztes_walross")
	announcer.say("sudden_death")
	_check(_lines.size() == 1, "Nur ein Ruf zur Zeit")
	_check(announcer.waiting_count() == 2, "Höchstens zwei Rufe warten (%d)" % announcer.waiting_count())

	_now += int(length * 1000.0) + 10
	announcer._update(_now)
	_check(_lines.size() == 2 and _lines[1][0] == "DOPPEL-PLATSCH!", "Nach dem Ende kommt der nächste wartende Ruf")
	_now += int(announcer.get_length("doppel_platsch") * 1000.0) + 10
	announcer._update(_now)
	_check(_lines.size() == 3 and _lines[2][0] == "LETZTES WALROSS!", "Dann der zweite wartende")
	_now += 5000
	announcer._update(_now)
	_check(_lines.size() == 3, "Der dritte (übergelaufene) Ruf kam nie")

	# Verfall: Ein Ruf, der hinter einem langen Text länger als 2 s wartet, entfällt
	announcer.stop()
	_lines.clear()
	announcer.say("intro_2")
	announcer.say("doppel_platsch")
	_now += int(announcer.get_length("intro_2") * 1000.0) + 10
	announcer._update(_now)
	_check(_lines.size() == 1, "Ruf, der länger als 2 s gewartet hat, verfällt")
	_check(not announcer.is_speaking() and announcer.waiting_count() == 0, "Danach ist Ruhe")

	# stop() leert alles
	announcer.say("intro_2")
	announcer.say("doppel_platsch")
	announcer.stop()
	_check(not announcer.is_speaking() and announcer.waiting_count() == 0, "stop() verstummt und leert die Warteschlange")
	_now += 10000


func _test_urschrei(announcer: Node) -> void:
	print("Urschrei")
	announcer.stop()
	_lines.clear()
	announcer.say("schollenbruch")
	announcer.say("urschrei")
	_check(announcer.waiting_count() == 0, "Urschrei wird verworfen, wenn gerade gesprochen wird")
	_now += 5000
	announcer._update(_now)
	announcer.say("urschrei")
	_check(_lines.size() == 2 and _lines[1][0] == "URSCHREI!", "Urschrei kommt, wenn Ruhe ist")
	_now += 2000 # Urschrei ist vorbei, aber die Sperrzeit läuft noch
	announcer._update(_now)
	announcer.say("urschrei")
	_check(_lines.size() == 2, "Urschrei höchstens alle 3 s")
	_now += 1100
	announcer.say("urschrei")
	_check(_lines.size() == 3, "Nach 3 s geht wieder ein Urschrei")
	announcer.stop()
	_now += 10000


func _test_text_only(announcer: Node) -> void:
	print("Ohne Audiodatei")
	var config := ConfigFile.new()
	config.set_value("ansager", "ohne_ton", "NUR TEXT!")
	config.set_value("aussprache", "ohne_ton", "Nur Text")
	config.save(TEST_CONFIG)
	announcer.load_texts(TEST_CONFIG)
	_lines.clear()
	_check(announcer.get_length("ohne_ton") == 0.0, "Fehlende Datei: Länge 0")
	_check(announcer.get_keys().size() == 1, "[aussprache] ist kein eigener Text")
	announcer.say("ohne_ton")
	_check(_lines.size() == 1 and _lines[0][0] == "NUR TEXT!" and is_equal_approx(_lines[0][1], 1.2),
		"Fehlt die Audiodatei, erscheint der Text 1,2 s")
	announcer.stop()
	announcer.load_texts(announcer.CONFIG_PATH)
	_now += 10000


# ---------------------------------------------------------------------------
# Teil 2: Rufe im Modus „Eisscholle“
# ---------------------------------------------------------------------------

func _make_mode(count: int) -> Node:
	var network: Node = root.get_node("Network")
	var players := {}
	var ids: Array[int] = []
	for i in count:
		players[i + 1] = {"name": "Walross %d" % (i + 1), "color": i}
		ids.append(i + 1)
	network.players = players
	root.get_node("Stats").reset(ids)
	var mode: Node = load("res://modes/eisscholle/eisscholle.tscn").instantiate()
	mode.settings = root.get_node("ModeRegistry").get_settings("eisscholle")
	mode.settings["zeitlupe_dauer"] = 0.05
	mode.settings["zufallsevents"] = false # Event-Ansagen würden die Text-Prüfung stören
	mode.player_ids = ids
	root.add_child(mode)
	mode.setup_mode()
	mode.callout.connect(func(key): _callouts.append(key))
	mode.announcement.connect(func(text, _d): _announcements.append(text))
	return mode


func _start_round(mode: Node, number: int) -> void:
	_callouts.clear()
	_announcements.clear()
	mode.prepare_round(number)
	await process_frame
	mode.begin_round()


## Ein Walross stürzt zum Zeitpunkt `at` (Sekunden seit Rundenbeginn).
func _fall(mode: Node, peer_id: int, at: float) -> void:
	mode.elapsed = at
	mode._walrus_fell(mode.herd.get_walrus(peer_id))


## Runde ausklingen lassen (Zeitlupe des Modus läuft ab).
func _finish(_mode: Node) -> void:
	await create_timer(0.2, true, false, true).timeout


func _test_mode(_announcer: Node) -> void:
	print("Eisscholle mit drei Walrossen")
	var mode := _make_mode(3)

	# Doppel-Platsch: zweiter Sturz nach 0,5 s
	await _start_round(mode, 1)
	_fall(mode, 2, 10.0)
	_check(_callouts.is_empty(), "Ein einzelner Sturz ruft nichts")
	_fall(mode, 3, 10.5)
	_check(_callouts.count("doppel_platsch") == 1, "Zweiter Sturz nach 0,5 s: Doppel-Platsch")
	_check(_callouts.count("letztes_walross") == 1, "Ein Überlebender: Letztes Walross")
	_check(_callouts.find("doppel_platsch") < _callouts.find("letztes_walross"),
		"Doppel-Platsch kommt vor Letztes Walross")
	await _finish(mode)

	# Kein Doppel-Platsch bei 2 s Abstand
	await _start_round(mode, 2)
	_fall(mode, 1, 10.0)
	_fall(mode, 3, 12.0)
	_check(not _callouts.has("doppel_platsch"), "Zweiter Sturz nach 2 s: kein Doppel-Platsch")
	_check(_callouts.has("letztes_walross"), "Letztes Walross auch ohne Doppel-Platsch")
	await _finish(mode)

	# Schollenbruch: nur einmal pro Runde
	await _start_round(mode, 3)
	var start: float = mode.get_setting("schrumpfen_ab", 30.0)
	mode.elapsed = start
	await _physics_frames(3)
	mode.elapsed = start + 5.0
	await _physics_frames(3)
	_check(_callouts.count("schollenbruch") == 1, "Schollenbruch beim ersten Riss, nur einmal (%d)" % _callouts.count("schollenbruch"))
	await _start_round(mode, 4)
	mode.elapsed = start
	await _physics_frames(3)
	_check(_callouts.count("schollenbruch") == 1, "In der nächsten Runde wieder ein Schollenbruch")

	# Sudden Death ersetzt die alte Text-Meldung
	_callouts.clear()
	mode.elapsed = mode.get_setting("sudden_death_ab", 90.0)
	await _physics_frames(3)
	_check(_callouts.count("sudden_death") == 1, "Sudden Death wird gerufen")
	_check(_announcements.is_empty(), "Kein doppelter Text „SUDDEN DEATH!“ mehr")
	mode.end_round()
	mode.free()

	print("Eisscholle mit vier Walrossen")
	mode = _make_mode(4)
	await _start_round(mode, 1)
	_fall(mode, 1, 10.0)
	_fall(mode, 2, 10.5)
	_fall(mode, 3, 10.8)
	_check(_callouts.count("doppel_platsch") == 1, "Dritter Sturz direkt danach ruft nicht noch einmal (%d)" % _callouts.count("doppel_platsch"))
	await _finish(mode)

	# Niemand überlebt: kein „Letztes Walross“
	await _start_round(mode, 2)
	_callouts.clear()
	for id in [1, 2, 3]:
		mode.herd.get_walrus(id).fall_into_water()
	mode.herd.get_walrus(4).fall_into_water()
	mode._check_round_over()
	_check(not _callouts.has("letztes_walross"), "Ohne Überlebenden kein „Letztes Walross“")
	await _finish(mode)
	mode.end_round()
	mode.free()


func _physics_frames(count: int) -> void:
	for i in count:
		await physics_frame


# ---------------------------------------------------------------------------
# Teil 3: Urschrei im ganzen Match (Host ohne Netzwerk)
# ---------------------------------------------------------------------------

func _test_match(announcer: Node) -> void:
	print("Match: Urschrei bis ins HUD")
	var network: Node = root.get_node("Network")
	network.players = {1: {"name": "Horst", "color": 0}}
	network.lobby_mode_id = "eisscholle"
	announcer.stop()
	_lines.clear()
	var match_node: Node = load("res://core/match/match.tscn").instantiate()
	root.add_child(match_node)
	await process_frame
	_check(match_node.get("mode") != null and match_node.get("hud") != null, "Match-Szene lädt")
	if match_node.get("mode") == null:
		match_node.free()
		return
	var herd: Node = match_node.mode.herd
	herd.battle_cry_performed.emit(1, 2, -12.0)
	_check(_lines.is_empty(), "Brüllen (Stufe 2) ruft nichts")
	herd.battle_cry_performed.emit(1, 3, -5.0)
	_check(_lines.size() == 1 and _lines[0][0] == "URSCHREI!", "Urschrei (Stufe 3) wird gesprochen")
	_check(match_node.hud.get_callout_text() == "URSCHREI!", "Urschrei steht im HUD")
	match_node.mode.callout.emit("gibtsnicht")
	_check(_lines.size() == 1, "Unbekannter Ruf aus dem Modus wird ignoriert")
	# Countdown des Matches ablaufen lassen, dann aufräumen
	await create_timer(float(match_node.mode.get_setting("countdown", 3.0)) + 0.5).timeout
	announcer.say("intro_2")
	announcer.say("doppel_platsch")
	match_node.free()
	_check(not announcer.is_speaking() and announcer.waiting_count() == 0, "Match verlassen: Ansager verstummt")
	network.lobby_mode_id = ""


# ---------------------------------------------------------------------------
# Musik
# ---------------------------------------------------------------------------

func _test_music(music: Node) -> void:
	print("Musik")
	_check(music.play("intro", false) and music.is_playing() and music.current_track() == "intro", "Intro-Musik läuft")
	_check(music.target_volume_db() < linear_to_db(root.get_node("Sfx").volume) - 9.0, "Musik ist 10 dB leiser als die Stimme")
	_check(music.play("siegerehrung") and music.current_track() == "siegerehrung", "Siegerehrungs-Musik läuft")
	_check(not music.play("gibtsnicht") and not music.is_playing(), "Unbekanntes Stück: Stille")
	music.play("intro")
	music.stop()
	_check(not music.is_playing(), "stop() hält die Musik an")


func _check(condition: bool, text: String) -> void:
	print(("  ✓ " if condition else "  ✗ ") + text)
	if not condition:
		_fails += 1
