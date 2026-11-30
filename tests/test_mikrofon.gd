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

	DirAccess.remove_absolute("user://test_einstellungen.cfg")
	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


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
