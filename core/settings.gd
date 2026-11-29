extends Node
## Persönliche Einstellungen dieses PCs (Autoload „Settings“).
##
## Wird in user://einstellungen.cfg gespeichert. Wo das liegt:
##   Windows: %APPDATA%\Godot\app_userdata\Walross Battle Cry\
##   Linux:   ~/.local/share/godot/app_userdata/Walross Battle Cry/
## Andere Skripte (z. B. das Mikrofon-Modul) speichern hier ebenfalls.

const PATH := "user://einstellungen.cfg"

var _config := ConfigFile.new()


func _ready() -> void:
	# Fehlt die Datei beim ersten Start, ist das normal.
	_config.load(PATH)


func get_value(section: String, key: String, default: Variant = null) -> Variant:
	return _config.get_value(section, key, default)


func set_value(section: String, key: String, value: Variant) -> void:
	_config.set_value(section, key, value)
	var err := _config.save(PATH)
	if err != OK:
		push_warning("Einstellungen konnten nicht gespeichert werden (Fehler %d)." % err)
