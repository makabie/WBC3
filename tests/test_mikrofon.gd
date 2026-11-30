extends SceneTree
## Automatischer Test der Schrei-Erkennung (ohne echtes Mikrofon).
## Start: Godot_console.exe --headless --path . -s res://tests/test_mikrofon.gd

var _fails := 0
var _cries: Array = []


func _initialize() -> void:
	# Autoloads sind hier noch nicht garantiert fertig → einen Frame warten
	await process_frame
	# Eigene Einstellungsdatei, damit der Test nichts beim Spieler verstellt
	root.get_node("Settings").path = "user://test_einstellungen.cfg"
	var mic: Node = root.get_node("Mic")
	mic.cry_detected.connect(func(level, db): _cries.append([level, db]))

	# --- Kalibrierung ---
	var speak := PackedFloat32Array([-40, -38, -36, -35, -42, -37])
	var roar := PackedFloat32Array([-15, -10, -8, -9, -12, -11])
	_check(mic.apply_calibration(speak, roar) == "", "Kalibrierung klappt")
	_check(mic.threshold_db > -36 and mic.threshold_db < -10, "Schwelle liegt zwischen Sprechen und Brüllen (%.1f)" % mic.threshold_db)
	_check(mic.level2_db > mic.threshold_db and mic.level3_db > mic.level2_db, "Stufen sind aufsteigend")
	_check(mic.apply_calibration(speak, PackedFloat32Array([-36, -35, -34])) != "", "Zu leises Brüllen wird abgelehnt")
	mic.apply_calibration(speak, roar)
	mic.source = mic.Source.MIC
	mic.push_to_roar = false

	# --- Sprechen löst nichts aus ---
	_feed(mic, -36.0, 2.0)
	_check(_cries.is_empty(), "Normales Sprechen löst keinen Schrei aus")

	# --- Kurzes Husten (0,15 s) löst nichts aus ---
	_feed(mic, -10.0, 0.15)
	_feed(mic, -60.0, 0.5)
	_check(_cries.is_empty(), "Kurzes Husten zählt nicht")

	# --- Langer, lauter Schrei → Stufe 3, genau einmal ---
	_feed(mic, -8.0, 1.5)
	_check(_cries.size() == 1, "Langer Schrei wird genau einmal erkannt (%d)" % _cries.size())
	_check(_cries.size() > 0 and _cries[0][0] == 3, "Lauter Schrei = Urschrei")
	_feed(mic, -60.0, 0.5)

	# --- Mittlerer Schrei → niedrigere Stufe ---
	_cries.clear()
	_feed(mic, mic.threshold_db + 1.0, 0.4)
	_feed(mic, -60.0, 0.3)
	_check(_cries.size() == 1 and _cries[0][0] == 1, "Knapp über der Schwelle = Grunzen")

	# --- Push-to-Roar ohne E: nichts ---
	_cries.clear()
	mic.push_to_roar = true
	_feed(mic, -8.0, 1.0)
	_feed(mic, -60.0, 0.3)
	_check(_cries.is_empty(), "Push-to-Roar: ohne E zählt kein Schrei")

	_test_recording(mic)
	await create_timer(0.5).timeout # Mikro-Player (queue_free, Audio-Server) wirklich freigeben

	DirAccess.remove_absolute("user://test_einstellungen.cfg")
	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


## Eigene Sounds aufnehmen (Samples werden direkt eingespeist).
func _test_recording(mic: Node) -> void:
	print("Aufnehmen")
	_cries.clear()
	mic.push_to_roar = false
	# Quelle „Taste E“: Das Mikro ist aus und geht nur für die Aufnahme an
	mic.source = mic.Source.KEY
	mic.stop()
	_check(mic.begin_recording(), "Aufnahme startet")
	_check(mic.is_running(), "Bei Quelle „Taste E“ geht das Mikro für die Aufnahme an")
	var limit_hits := [0]
	mic.recording_limit_reached.connect(func(): limit_hits[0] += 1)
	var rate: float = mic.get_recording_rate()
	var chunk := int(rate / 60.0)
	# 1 s lautes „Brüllen“ (Stereo, linker Kanal lauter)
	for i in 60:
		mic._handle_buffer(_frames(chunk, 0.8, 0.4), 1.0 / 60.0)
	_check(_cries.is_empty(), "Während der Aufnahme ruht die Schrei-Erkennung")
	var samples: PackedFloat32Array = mic.end_recording()
	_check(samples.size() == 60 * chunk, "Alle Samples sind da (%d)" % samples.size())
	_check(is_equal_approx(samples[0], 0.6), "Stereo wird zu mono gemittelt")
	_check(not mic.is_recording() and not mic.is_running(), "Danach ist das Mikro wieder aus")

	# Höchstdauer 3 s
	mic.begin_recording()
	for i in 60 * 4:
		mic._handle_buffer(_frames(chunk, 0.5, 0.5), 1.0 / 60.0)
	samples = mic.end_recording()
	_check(limit_hits[0] == 1, "Signal nach 3 s kommt genau einmal")
	_check(samples.size() == int(mic.MAX_RECORDING_TIME * rate), "Aufnahme endet nach 3 s")

	# Abbrechen und Messung schließen sich aus
	mic.begin_recording()
	mic._handle_buffer(_frames(chunk, 0.5, 0.5), 1.0 / 60.0)
	mic.cancel_recording()
	_check(not mic.is_recording() and mic.end_recording().is_empty(), "Abbrechen verwirft die Aufnahme")
	mic.begin_recording()
	mic.begin_measurement()
	_check(not mic.is_recording(), "Brüll-Test bricht eine Aufnahme ab")
	_check(not mic.begin_recording(), "Während des Brüll-Tests wird nicht aufgenommen")
	mic.end_measurement()

	# Quelle „Mikrofon“: Das Mikro bleibt nach der Aufnahme an
	mic.source = mic.Source.MIC
	mic.begin_recording()
	mic.end_recording()
	_check(mic.is_running(), "Bei Quelle „Mikrofon“ bleibt das Mikro an")
	mic.stop()


func _frames(count: int, left: float, right: float) -> PackedVector2Array:
	var frames := PackedVector2Array()
	frames.resize(count)
	frames.fill(Vector2(left, right))
	return frames


## Simuliert `seconds` lang den Pegel `db` (60 Messungen pro Sekunde).
func _feed(mic: Node, db: float, seconds: float) -> void:
	var steps := int(seconds * 60.0)
	for i in steps:
		mic.current_db = db
		mic._detect(1.0 / 60.0)


func _check(condition: bool, text: String) -> void:
	print(("  ✓ " if condition else "  ✗ ") + text)
	if not condition:
		_fails += 1
