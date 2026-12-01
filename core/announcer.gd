extends Node
## Ansager- und Erzählerstimme (Autoload „Announcer“).
##
## Aufruf überall im Spiel:  Announcer.say("urschrei")
## Texte stehen in config/stimme.cfg, der Ton in assets/voice/<schlüssel>.wav
## (oder .ogg). Fehlt die Audiodatei, erscheint trotzdem der Text.
## Übers Netz gehen nur Schlüssel (siehe match.gd, _callout), nie Ton.
##
## Damit der Ansager nicht nervt:
## - nur ein Ruf zur Zeit, höchstens MAX_WAITING wartend (weitere verfallen)
## - wer länger als MAX_WAIT_MSEC wartet, verfällt
## - „urschrei“ wird verworfen, wenn gerade gesprochen wird, und kommt
##   höchstens alle URSCHREI_COOLDOWN_MSEC
## Die Zeit läuft über Time.get_ticks_msec(), weil die Zeitlupe im Match
## Engine.time_scale ändert.

## Ein Ruf beginnt: Text und Anzeigedauer in Sekunden (für Untertitel / HUD).
signal line_started(text: String, duration: float)

const CONFIG_PATH := "res://config/stimme.cfg"
const VOICE_DIR := "res://assets/voice/"
## Dieser Abschnitt ist nur für die Sprachausgabe (tools/stimme_erzeugen.py).
const PRONUNCIATION_SECTION := "aussprache"
const MAX_WAITING := 2
const MAX_WAIT_MSEC := 2000
const URSCHREI_COOLDOWN_MSEC := 3000
## So lange steht der Text, wenn es keine Audiodatei gibt.
const TEXT_ONLY_DURATION := 1.2

## Test-Hilfe: liefert die aktuelle Zeit in ms (Standard: Time.get_ticks_msec).
var clock := Callable()

## Schlüssel → Text
var _texts: Dictionary = {}
## Schlüssel → AudioStream (oder null, wenn es keine Datei gibt)
var _streams: Dictionary = {}
## Wartende Rufe: { "key": String, "since": int }
var _queue: Array[Dictionary] = []
## Bis wann der aktuelle Ruf läuft (ms)
var _busy_until := 0
var _current_key := ""
var _last_urschrei := -URSCHREI_COOLDOWN_MSEC
var _player: AudioStreamPlayer


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	add_child(_player)
	load_texts(CONFIG_PATH)


## Texte (neu) laden. Alle Abschnitte außer [aussprache] zählen.
func load_texts(path: String) -> void:
	_texts.clear()
	_streams.clear()
	var config := ConfigFile.new()
	var err := config.load(path)
	if err != OK:
		push_warning("[Ansager] %s nicht lesbar (Fehler %d)" % [path, err])
		return
	for section in config.get_sections():
		if section == PRONUNCIATION_SECTION:
			continue
		for key in config.get_section_keys(section):
			_texts[key] = str(config.get_value(section, key, ""))


## Ruf abspielen und anzeigen. Unbekannter Schlüssel: nichts tun.
func say(key: String) -> void:
	if not _texts.has(key):
		return
	var now := _now()
	_update(now)
	if key == "urschrei":
		if is_speaking() or not _queue.is_empty() or now - _last_urschrei < URSCHREI_COOLDOWN_MSEC:
			return
	if not is_speaking() and _queue.is_empty():
		_start(key, now)
	elif _queue.size() < MAX_WAITING:
		_queue.append({"key": key, "since": now})


func get_text(key: String) -> String:
	return _texts.get(key, "")


## Länge der Audiodatei in Sekunden (0 = keine Audiodatei).
func get_length(key: String) -> float:
	var stream := _get_stream(key)
	return stream.get_length() if stream else 0.0


func has_key(key: String) -> bool:
	return _texts.has(key)


func get_keys() -> Array:
	return _texts.keys()


## Läuft gerade ein Ruf?
func is_speaking() -> bool:
	return _current_key != "" and _now() < _busy_until


## Wie viele Rufe warten gerade?
func waiting_count() -> int:
	return _queue.size()


## Sofort verstummen, auch die Warteschlange leeren.
func stop() -> void:
	_queue.clear()
	_current_key = ""
	_busy_until = 0
	if _player:
		_player.stop()


func _process(_delta: float) -> void:
	_update(_now())


## Nächsten wartenden Ruf starten, sobald der aktuelle vorbei ist.
func _update(now: int) -> void:
	if _current_key != "" and now < _busy_until:
		return
	_current_key = ""
	while not _queue.is_empty():
		var entry: Dictionary = _queue.pop_front()
		if now - int(entry["since"]) > MAX_WAIT_MSEC:
			continue # zu lange gewartet → verfällt
		_start(entry["key"], now)
		return


func _start(key: String, now: int) -> void:
	var stream := _get_stream(key)
	var duration := stream.get_length() if stream else TEXT_ONLY_DURATION
	_current_key = key
	_busy_until = now + int(duration * 1000.0)
	if key == "urschrei":
		_last_urschrei = now
	if stream:
		_player.stream = stream
		_player.volume_db = linear_to_db(maxf(Sfx.volume, 0.001))
		_player.play()
	print("[Ansager] %s" % key)
	line_started.emit(_texts[key], duration)


func _now() -> int:
	return clock.call() if clock.is_valid() else Time.get_ticks_msec()


func _get_stream(key: String) -> AudioStream:
	if _streams.has(key):
		return _streams[key]
	var stream: AudioStream = null
	for ext in [".ogg", ".wav"]:
		var path: String = VOICE_DIR + key + ext
		if ResourceLoader.exists(path):
			stream = load(path)
			break
	_streams[key] = stream
	return stream
