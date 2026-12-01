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


# ---------------------------------------------------------------------------
# Lobby-Optionen
# ---------------------------------------------------------------------------
# Ein Modus kann in seinem Abschnitt Optionen deklarieren, die der Host in der
# Lobby einstellt:
#   lobby_optionen=[{"key": "scholle", "name": "Scholle",
#                    "werte": {"klassisch": "Die Klassische", "donut": "Der Donut"}}]
# Mit „werte“ wird daraus eine Auswahlliste (Wert = Text-Schlüssel), ohne
# „werte“ ein Häkchen (Wert = true/false). Der Standard ist der gleichnamige
# Wert im Abschnitt (fehlt er: erster Eintrag bzw. false).

## Schlüssel der Optionsliste im Abschnitt.
const OPTIONS_KEY := "lobby_optionen"


## Deklarierte Lobby-Optionen eines Modus (nur gültige Einträge).
func get_lobby_options(mode_id: String) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	if not has_mode(mode_id):
		return result
	var raw: Variant = _config.get_value(mode_id, OPTIONS_KEY, [])
	if not raw is Array:
		push_warning("%s: %s ist keine Liste." % [mode_id, OPTIONS_KEY])
		return result
	for entry in raw:
		if entry is Dictionary and entry.get("key", "") is String and entry.get("key", "") != "":
			if entry.has("werte") and (not entry["werte"] is Dictionary or entry["werte"].is_empty()):
				push_warning("%s: Option %s hat keine gültigen Werte." % [mode_id, entry["key"]])
				continue
			result.append(entry)
	return result


## Standardwerte aller Lobby-Optionen (Schlüssel → Wert).
func default_options(mode_id: String) -> Dictionary:
	var result := {}
	for option in get_lobby_options(mode_id):
		var key: String = option["key"]
		var value: Variant = _config.get_value(mode_id, key, null)
		if not is_valid_option(mode_id, key, value):
			value = option["werte"].keys()[0] if option.has("werte") else false
		result[key] = value
	return result


## Ist das ein erlaubter Wert für diese Option? Unbekannte Schlüssel und
## Werte sind ungültig.
func is_valid_option(mode_id: String, key: String, value: Variant) -> bool:
	for option in get_lobby_options(mode_id):
		if option["key"] != key:
			continue
		if option.has("werte"):
			return value is String and option["werte"].has(value)
		return value is bool
	return false


## Die Einstellungen für ein Match: Config + gültige Lobby-Optionen +
## Test-Überschreibungen (--mode-set=schluessel:wert,...), ohne die
## Optionsliste selbst. Nur der Host ruft das auf und verteilt das Ergebnis.
## overrides = null → aus den Startargumenten lesen.
func effective_settings(mode_id: String, options: Dictionary, overrides: Variant = null) -> Dictionary:
	var result := get_settings(mode_id)
	result.erase(OPTIONS_KEY)
	for key in options:
		if is_valid_option(mode_id, key, options[key]):
			result[key] = options[key]
	if overrides == null:
		overrides = DevArgs.parse().get("mode-set", "")
	for pair in str(overrides).split(",", false):
		var kv := pair.split(":")
		if kv.size() != 2:
			continue
		# Bisher ein Text → Text unverändert übernehmen (scholle:donut),
		# sonst wie gewohnt als Wert lesen (Zahlen, true/false …).
		if result.get(kv[0]) is String:
			result[kv[0]] = kv[1]
		else:
			result[kv[0]] = str_to_var(kv[1])
	return result
