extends Node
## Liste aller Spielmodi (Autoload „ModeRegistry“).
##
## Liest config/spielmodi.cfg. Ein neuer Modus braucht nur:
##   1. eine Szene (+ Skript, das von GameMode erbt) unter modes/<id>/
##   2. einen neuen Abschnitt [<id>] in config/spielmodi.cfg
## Am Kern muss dafür nichts geändert werden.

const CONFIG_PATH := "res://config/spielmodi.cfg"

var _config := ConfigFile.new()


func _ready() -> void:
	var err := _config.load(CONFIG_PATH)
	if err != OK:
		push_error("Konnte %s nicht laden (Fehler %d)." % [CONFIG_PATH, err])


## Alle Modus-IDs in der Reihenfolge der Datei.
func get_mode_ids() -> PackedStringArray:
	return _config.get_sections()


func has_mode(mode_id: String) -> bool:
	return _config.has_section(mode_id)


func get_mode_name(mode_id: String) -> String:
	return str(_config.get_value(mode_id, "name", mode_id)) if has_mode(mode_id) else "?"


func get_mode_description(mode_id: String) -> String:
	return str(_config.get_value(mode_id, "beschreibung", "")) if has_mode(mode_id) else ""


func get_scene_path(mode_id: String) -> String:
	return str(_config.get_value(mode_id, "szene", "")) if has_mode(mode_id) else ""


## Alle Einstellungen eines Modus als Dictionary (Schlüssel → Wert).
func get_settings(mode_id: String) -> Dictionary:
	var result := {}
	if has_mode(mode_id):
		for key in _config.get_section_keys(mode_id):
			result[key] = _config.get_value(mode_id, key)
	return result
