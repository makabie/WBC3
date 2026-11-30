extends Node
## Musik (Autoload „Music“).
##
## Aufruf:  Music.play("intro", false)   Music.stop(1.0)
## Sucht assets/music/<name>.ogg, sonst .wav. Fehlt beides, bleibt es still.
## Die Stücke erzeugt tools/musik.py; ein eigenes .ogg mit gleichem Namen
## geht vor. Musik läuft immer MUSIC_OFFSET_DB leiser als die Stimme.

const MUSIC_DIR := "res://assets/music/"
## Abstand zur Ansagerstimme (dB), damit die Stimme verständlich bleibt.
const MUSIC_OFFSET_DB := -10.0

var _player: AudioStreamPlayer
var _current := ""
var _loop := false
var _fade: Tween


func _ready() -> void:
	_player = AudioStreamPlayer.new()
	add_child(_player)
	_player.finished.connect(_on_finished)


## Stück abspielen. Läuft es schon, passiert nichts. Gibt false zurück,
## wenn es keine Datei gibt.
func play(track_name: String, loop: bool = true) -> bool:
	_loop = loop
	if track_name == _current and _player.playing:
		return true
	var stream := _find(track_name)
	_kill_fade()
	_player.stop()
	_current = track_name if stream else ""
	if stream == null:
		return false
	_player.stream = stream
	_player.volume_db = target_volume_db()
	_player.play()
	return true


## Musik anhalten, optional mit Ausblenden (Sekunden).
func stop(fade: float = 0.0) -> void:
	_current = ""
	_kill_fade()
	if fade <= 0.0 or not _player.playing:
		_player.stop()
		return
	_fade = create_tween()
	_fade.tween_property(_player, "volume_db", -60.0, fade)
	_fade.tween_callback(_player.stop)


func is_playing() -> bool:
	return _current != "" and _player.playing


func current_track() -> String:
	return _current


## Lautstärke: folgt Sfx.volume, MUSIC_OFFSET_DB unter der Stimme.
func target_volume_db() -> float:
	return linear_to_db(maxf(Sfx.volume, 0.001)) + MUSIC_OFFSET_DB


func _on_finished() -> void:
	if _loop and _current != "":
		_player.play()
	else:
		_current = ""


func _kill_fade() -> void:
	if _fade and _fade.is_valid():
		_fade.kill()
	_fade = null


func _find(track_name: String) -> AudioStream:
	for ext in [".ogg", ".wav"]:
		var path: String = MUSIC_DIR + track_name + ext
		if ResourceLoader.exists(path):
			return load(path)
	return null
