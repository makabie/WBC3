extends Node
## Soundeffekte (Autoload „Sfx“).
##
## Aufruf überall im Spiel:  Sfx.play("platsch")
## Die Dateien liegen in assets/sounds/<name>.wav (oder .ogg).
## Eigene Sounds einfach mit gleichem Namen dort ablegen – fertig.
## Fehlt eine Datei, passiert einfach nichts.
##
## Eigene Aufnahmen der Spieler (Extras) laufen über play_stream().
##
## Vorhandene Namen: schrei_1, schrei_2, schrei_3, platsch, hieb, sprint,
## anker, rutschen, bremse, riss, bruch, fisch, countdown, los, rundensieg, fanfare,
## orca, sturm, robbe, powerup, kanone, treffer, ko, laden, explosion, falle,
## bonus, netzteil, feuer, blubbern, mampf, baer_flucht

const SOUND_DIR := "res://assets/sounds/"
## So viele Sounds können gleichzeitig laufen (12 gleichzeitige Schreie
## dürfen die übrigen Effekte nicht abschneiden)
const VOICES := 24

## Gesamtlautstärke der Effekte (0..1)
var volume := 0.8

var _streams: Dictionary = {}
var _players: Array[AudioStreamPlayer] = []
var _next := 0


func _ready() -> void:
	volume = Settings.get_value("audio", "lautstaerke", 0.8)
	for i in VOICES:
		var player := AudioStreamPlayer.new()
		add_child(player)
		_players.append(player)


## Sound abspielen. pitch_variation macht Wiederholungen weniger eintönig.
func play(sound_name: String, volume_db: float = 0.0, pitch_variation: float = 0.08) -> void:
	var stream := _get_stream(sound_name)
	if stream == null:
		return
	_play_on_next(stream, volume_db, 1.0 + randf_range(-pitch_variation, pitch_variation))


## Einen fertigen Stream abspielen (z. B. eine eigene Aufnahme) – ohne
## Tonhöhen-Variation, damit die Stimme klingt wie aufgenommen.
func play_stream(stream: AudioStream, volume_db: float = 0.0) -> void:
	if stream == null:
		return
	_play_on_next(stream, volume_db, 1.0)


func _play_on_next(stream: AudioStream, volume_db: float, pitch: float) -> void:
	var player := _players[_next]
	_next = (_next + 1) % _players.size()
	player.stream = stream
	player.volume_db = volume_db + linear_to_db(maxf(volume, 0.001))
	player.pitch_scale = pitch
	player.play()


func _get_stream(sound_name: String) -> AudioStream:
	if _streams.has(sound_name):
		return _streams[sound_name]
	var stream: AudioStream = null
	for ext in [".ogg", ".wav"]:
		var path: String = SOUND_DIR + sound_name + ext
		if ResourceLoader.exists(path):
			stream = load(path)
			break
	_streams[sound_name] = stream
	return stream
