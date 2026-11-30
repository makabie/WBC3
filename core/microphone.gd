extends Node
## Mikrofon-Modul (Autoload „Mic“).
##
## Misst lokal die Lautstärke (RMS in dB) und erkennt Schreie. Übers Netz
## geht NUR das Ergebnis („Stufe 2, -8 dB“), nie der Ton selbst.
##
## Ablauf:
##   1. Brüll-Test in der Lobby: einmal normal sprechen, einmal laut brüllen.
##      Daraus werden drei Schwellen berechnet (Grunzen, Brüllen, Urschrei).
##   2. Im Spiel: Ist es mind. 0,3 s lauter als die Schwelle, ist es ein
##      Schrei (kurzes Husten/Lachen zählt nicht). Die Stufe ergibt sich aus
##      dem lautesten Moment.
##   3. Optional „Push-to-Roar“: Nur wenn E gehalten wird, zählt das Mikro.
##      Dann brüllt der Sitznachbar nicht aus Versehen für dich mit.
##
## Technik: Das Mikro läuft in einen eigenen Audio-Bus „Mikrofon“. Dort
## greift AudioEffectCapture die Samples ab; danach wird der Bus stumm
## geschaltet (sonst hört man sich selbst).

## Ein Schrei wurde erkannt (lokal).
signal cry_detected(level: int, peak_db: float)

enum Source { KEY, MIC, BOTH }

const BUS_NAME := "Mikrofon"
const SILENCE_DB := -80.0
## Mindestdauer über der Schwelle, damit es als Schrei zählt
const MIN_SCREAM_TIME := 0.3
## Nach so langer Zeit wird der Schrei ausgelöst, auch wenn er noch andauert
const MAX_SCREAM_TIME := 0.7
## Mindestabstand zwischen „normal sprechen“ und „brüllen“ beim Brüll-Test
const MIN_CALIBRATION_GAP := 8.0
const SOURCE_NAMES := ["Taste E", "Mikrofon", "Mikrofon + Taste E"]

## Womit wird der Battle Cry ausgelöst?
var source: int = Source.KEY
var push_to_roar := false
## Schwellen in dB (aus dem Brüll-Test)
var threshold_db := -30.0
var level2_db := -20.0
var level3_db := -12.0
var calibrated := false
## Aktuelle Lautstärke in dB (für Pegelanzeigen)
var current_db := SILENCE_DB
## Lautester Moment des laufenden Schreis (für Anzeigen)
var scream_progress := 0.0

var _player: AudioStreamPlayer
var _capture: AudioEffectCapture
var _above_time := 0.0
var _peak_db := SILENCE_DB
## Nach einem Schrei erst wieder leise werden, bevor der nächste zählt
var _locked := false
var _measuring := false
var _measurements := PackedFloat32Array()


func _ready() -> void:
	source = Settings.get_value("mikrofon", "quelle", Source.KEY)
	push_to_roar = Settings.get_value("mikrofon", "push_to_roar", false)
	calibrated = Settings.get_value("mikrofon", "kalibriert", false)
	threshold_db = Settings.get_value("mikrofon", "schwelle", -30.0)
	level2_db = Settings.get_value("mikrofon", "stufe2", -20.0)
	level3_db = Settings.get_value("mikrofon", "stufe3", -12.0)
	var device: String = Settings.get_value("mikrofon", "geraet", "")
	if device != "" and device in AudioServer.get_input_device_list():
		AudioServer.input_device = device
	_apply_source()
	if uses_mic():
		start()


# ---------------------------------------------------------------------------
# Einstellungen
# ---------------------------------------------------------------------------

func uses_mic() -> bool:
	return source != Source.KEY


func set_source(new_source: int) -> void:
	source = new_source
	Settings.set_value("mikrofon", "quelle", source)
	_apply_source()
	if uses_mic():
		start()


func set_push_to_roar(enabled: bool) -> void:
	push_to_roar = enabled
	Settings.set_value("mikrofon", "push_to_roar", enabled)
	_apply_source()


## Taste E für den Battle Cry: nur, wenn sie nicht für Push-to-Roar gebraucht
## wird und die Quelle „Taste“ oder „beides“ ist.
func _apply_source() -> void:
	InputSync.key_cry_enabled = source != Source.MIC and not (uses_mic() and push_to_roar)


func get_devices() -> PackedStringArray:
	return AudioServer.get_input_device_list()


func get_device() -> String:
	return AudioServer.input_device


func set_device(device: String) -> void:
	AudioServer.input_device = device
	Settings.set_value("mikrofon", "geraet", device)


# ---------------------------------------------------------------------------
# Aufnahme starten/stoppen
# ---------------------------------------------------------------------------

## Mikrofon einschalten (wird bei Bedarf automatisch aufgerufen).
func start() -> void:
	if _player:
		return
	var bus := AudioServer.get_bus_index(BUS_NAME)
	if bus == -1:
		bus = AudioServer.bus_count
		AudioServer.add_bus(bus)
		AudioServer.set_bus_name(bus, BUS_NAME)
		_capture = AudioEffectCapture.new()
		AudioServer.add_bus_effect(bus, _capture, 0)
		# Nach dem Abgreifen stumm schalten, damit man sich nicht selbst hört
		var silence := AudioEffectAmplify.new()
		silence.volume_db = -80.0
		AudioServer.add_bus_effect(bus, silence, 1)
	else:
		_capture = AudioServer.get_bus_effect(bus, 0)
	_player = AudioStreamPlayer.new()
	_player.stream = AudioStreamMicrophone.new()
	_player.bus = BUS_NAME
	add_child(_player)
	_player.play()


func stop() -> void:
	if _player:
		_player.queue_free()
		_player = null
	current_db = SILENCE_DB


func is_running() -> bool:
	return _player != null


# ---------------------------------------------------------------------------
# Messen und Erkennen
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _capture == null or _player == null:
		return
	var frames := _capture.get_frames_available()
	if frames <= 0:
		return
	var buffer := _capture.get_buffer(frames)
	var sum := 0.0
	for frame in buffer:
		sum += (frame.x * frame.x + frame.y * frame.y) * 0.5
	var rms := sqrt(sum / buffer.size())
	current_db = maxf(linear_to_db(rms), SILENCE_DB) if rms > 0.0 else SILENCE_DB
	if _measuring:
		_measurements.append(current_db)
	elif uses_mic() and calibrated:
		_detect(delta)


func _detect(delta: float) -> void:
	var allowed := not push_to_roar or Input.is_action_pressed("battle_cry")
	var loud := current_db >= threshold_db and allowed
	if _locked:
		if current_db < threshold_db:
			_locked = false
		return
	if loud:
		_above_time += delta
		_peak_db = maxf(_peak_db, current_db)
		scream_progress = minf(_above_time / MIN_SCREAM_TIME, 1.0)
		if _above_time >= MAX_SCREAM_TIME:
			_fire()
	else:
		if _above_time >= MIN_SCREAM_TIME:
			_fire()
		_above_time = 0.0
		_peak_db = SILENCE_DB
		scream_progress = 0.0


func _fire() -> void:
	var level := level_for(_peak_db)
	cry_detected.emit(level, _peak_db)
	if InputSync.active:
		InputSync.request_battle_cry(level, _peak_db)
	_locked = true
	_above_time = 0.0
	_peak_db = SILENCE_DB
	scream_progress = 0.0


## Welche Stufe hat ein Schrei mit dieser Lautstärke?
func level_for(db: float) -> int:
	if db >= level3_db:
		return 3
	if db >= level2_db:
		return 2
	return 1


# ---------------------------------------------------------------------------
# Brüll-Test (Kalibrierung)
# ---------------------------------------------------------------------------

## Messung starten (z. B. „Sprich jetzt normal“).
func begin_measurement() -> void:
	start()
	_measurements.clear()
	_measuring = true


## Messung beenden, gibt alle gemessenen dB-Werte zurück.
func end_measurement() -> PackedFloat32Array:
	_measuring = false
	return _measurements.duplicate()


## Aus den beiden Messungen die Schwellen berechnen.
## Gibt "" zurück, wenn es geklappt hat, sonst eine Fehlermeldung.
func apply_calibration(speak: PackedFloat32Array, roar: PackedFloat32Array) -> String:
	if speak.is_empty() or roar.is_empty():
		return "Kein Ton vom Mikrofon. Ist das richtige Gerät ausgewählt?"
	var speak_level := _percentile(speak, 0.8) # typische Sprechlautstärke
	var roar_level := _percentile(roar, 0.9)   # die lauten Momente beim Brüllen
	if roar_level <= SILENCE_DB + 1.0:
		return "Kein Ton vom Mikrofon. Ist das richtige Gerät ausgewählt?"
	if roar_level - speak_level < MIN_CALIBRATION_GAP:
		return "Das Brüllen war kaum lauter als das Sprechen (%.0f dB vs. %.0f dB). Nochmal – und LAUTER!" \
			% [roar_level, speak_level]
	var gap := roar_level - speak_level
	threshold_db = speak_level + gap * 0.45
	level2_db = speak_level + gap * 0.7
	level3_db = roar_level - 2.0
	calibrated = true
	Settings.set_value("mikrofon", "kalibriert", true)
	Settings.set_value("mikrofon", "schwelle", threshold_db)
	Settings.set_value("mikrofon", "stufe2", level2_db)
	Settings.set_value("mikrofon", "stufe3", level3_db)
	return ""


func _percentile(values: PackedFloat32Array, p: float) -> float:
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[clampi(int(p * (sorted.size() - 1)), 0, sorted.size() - 1)]
