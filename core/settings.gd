extends Node
## Persönliche Einstellungen dieses PCs (Autoload „Settings“).
##
## Wird in user://einstellungen.cfg gespeichert. Wo das liegt:
##   Windows: %APPDATA%\Godot\app_userdata\Walross Battle Cry\
##   Linux:   ~/.local/share/godot/app_userdata/Walross Battle Cry/
## Andere Skripte (z. B. das Mikrofon-Modul) speichern hier ebenfalls.
##
## Test-Hilfe: Mit --profil=NAME liegen Einstellungen (und eigene Extras)
## stattdessen unter user://profile/NAME/. So kann man mehrere Instanzen auf
## einem PC mit eigenen Inhalten starten. Erlaubt sind nur a–z, 0–9, _ und -.

const FILE_NAME := "einstellungen.cfg"
const PATH := "user://" + FILE_NAME
const MAX_PROFILE_LENGTH := 32

## Verzeichnis für alles Persönliche (mit / am Ende).
var base_dir := "user://"
## Speicherort (Tests verwenden eine eigene Datei).
var path := PATH
var _config := ConfigFile.new()


func _ready() -> void:
	var profile: String = DevArgs.parse().get("profil", "")
	if profile != "":
		if not is_valid_profile(profile):
			push_error("Ungültiger Profilname „%s“ (erlaubt: a–z, 0–9, _ und -)." % profile)
			get_tree().quit(1)
			return
		base_dir = "user://profile/%s/" % profile
		DirAccess.make_dir_recursive_absolute(base_dir)
		path = base_dir + FILE_NAME
		print("[Einstellungen] Profil „%s“" % profile)
	# Fehlt die Datei beim ersten Start, ist das normal.
	_config.load(path)


static func is_valid_profile(profile: String) -> bool:
	if profile.is_empty() or profile.length() > MAX_PROFILE_LENGTH:
		return false
	for i in profile.length():
		var c := profile[i]
		if not ((c >= "a" and c <= "z") or (c >= "0" and c <= "9") or c == "_" or c == "-"):
			return false
	return true


## Einstellungen neu von der Platte lesen (z. B. in Tests nach dem Umstellen von path).
func reload() -> void:
	_config = ConfigFile.new()
	_config.load(path)


func get_value(section: String, key: String, default: Variant = null) -> Variant:
	return _config.get_value(section, key, default)


func set_value(section: String, key: String, value: Variant) -> void:
	_config.set_value(section, key, value)
	_save()


## Mehrere Werte eines Abschnitts auf einmal setzen (nur ein Schreibvorgang).
func set_values(section: String, values: Dictionary) -> void:
	for key in values:
		_config.set_value(section, key, values[key])
	_save()


func _save() -> void:
	var err := _config.save(path)
	if err != OK:
		push_warning("Einstellungen konnten nicht gespeichert werden (Fehler %d)." % err)
