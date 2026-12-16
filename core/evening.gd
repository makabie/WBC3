extends Node
## Abend-Wertung über alle Matches (Autoload „Evening“).
##
## Der Host addiert nach jedem Match Siege, Punkte und Statistik jedes
## Spielers. Schlüssel ist der Spielername (ohne Groß-/Kleinschreibung) – er
## übersteht Neuverbinden, anders als die Peer-ID. Network macht Namen je Lobby
## eindeutig („Walross 2“).
##
## Der Stand liegt nach jedem Match in user://abend.cfg (bzw. im Profil-Ordner,
## siehe Settings) und wird beim Programmstart geladen – ein Absturz kostet so
## nicht den Abend. Ein Stand, der älter als MAX_AGE_SECONDS ist, wird verworfen.
##
## Siegerehrung: Der Host ruft start_ceremony() auf. Alle PCs bekommen
## Rangliste und Preise per RPC, Match und Lobby wechseln dann (Signal
## ceremony_started) in ui/award_ceremony.tscn.
##
## Häuptling des Abends: meiste Matchsiege, dann Rundensiege, dann Punkte;
## bei völligem Gleichstand alphabetisch, damit alle PCs dasselbe zeigen.

## Der Stand hat sich geändert (Match gewertet, neuer Abend, geladen).
signal changed
## Alle PCs: Die Siegerehrung beginnt (Daten liegen in ceremony_ranking/-awards).
signal ceremony_started

const FILE_NAME := "abend.cfg"
const SECTION := "abend"
## Ältere Stände gelten als „anderer Abend“.
const MAX_AGE_SECONDS := 12 * 60 * 60
## Ohne Mikrofon-Schrei steht hier -100 dB (wie in Stats).
const NO_SCREAM_DB := -100.0

## Die vier Sonderpreise: Ansager-Schlüssel (config/stimme.cfg), Titel,
## Statistik-Wert und Anzeigeformat.
const AWARDS: Array[Dictionary] = [
	{"key": "preis_schrei", "titel": "Lautester Schrei", "wert": "lautester_schrei", "format": "%.1f dB"},
	{"key": "preis_rausschubser", "titel": "Meiste Rausschubser", "wert": "rausschubser", "format": "%d Rausschubser"},
	{"key": "preis_selbst", "titel": "Meiste Selbst-Platscher", "wert": "selbst_platscher", "format": "%d Selbst-Platscher"},
	{"key": "preis_moewe", "titel": "Fleißigste Geister-Möwe", "wert": "fische", "format": "%d Fische geworfen"},
]

## Speicherort (Tests verwenden eine eigene Datei).
var path := "user://" + FILE_NAME
## Kleingeschriebener Name → Zeile:
## { "name", "color", "peer_id", "match_siege", "runden_siege", "punkte",
##   "rausschubser", "selbst_platscher", "fische", "lautester_schrei" }
var rows: Dictionary = {}
## Zahl der gewerteten Matches dieses Abends.
var match_count := 0
## Alle PCs: Daten der laufenden Siegerehrung (vom Host geschickt).
var ceremony_ranking: Array = []
var ceremony_awards: Array = []


func _ready() -> void:
	path = Settings.base_dir + FILE_NAME
	load_evening()


# ---------------------------------------------------------------------------
# Wertung (Host)
# ---------------------------------------------------------------------------

## Host: Ein Match ist vorbei. winner_id = 0: kein Matchsieg (z. B. abgebrochen).
## scores: Peer-ID → { "punkte", "siege" }, stats: Peer-ID → Stats-Werte.
## Name und Farbe kommen aus Network – auch für Spieler, die vorzeitig gingen.
## Bots werden nicht gewertet; gewinnt ein Bot, bekommt niemand den Matchsieg.
func record_match(winner_id: int, scores: Dictionary, stats: Dictionary) -> void:
	var ids := {}
	for id in scores:
		ids[id] = true
	for id in stats:
		ids[id] = true
	for id in ids:
		if Network.is_bot(id):
			continue # der Abend gehört den Menschen
		var row := _row_for(Network.player_name(id))
		row["peer_id"] = id
		var color := Network.player_color_index(id)
		if color >= 0:
			row["color"] = color
		if id == winner_id:
			row["match_siege"] += 1
		var score: Dictionary = scores.get(id, {})
		row["runden_siege"] += int(score.get("siege", 0))
		row["punkte"] += int(score.get("punkte", 0))
		var stat: Dictionary = stats.get(id, {})
		for key in ["rausschubser", "selbst_platscher", "fische"]:
			row[key] += int(stat.get(key, 0))
		row["lautester_schrei"] = maxf(row["lautester_schrei"], float(stat.get("lautester_schrei", NO_SCREAM_DB)))
	match_count += 1
	save()
	changed.emit()


## Zeile eines Spielers (null, wenn es keine gibt). Groß-/Kleinschreibung egal.
func get_row(player_name: String) -> Variant:
	return rows.get(player_name.to_lower())


## Alle Zeilen, bester zuerst: Matchsiege, Rundensiege, Punkte, dann Name.
func ranking() -> Array:
	var result: Array = rows.values().duplicate(true)
	result.sort_custom(_better)
	return result


## Die vier Sonderpreise: { "key", "titel", "namen", "peer_ids", "wert", "text" }.
## Bei Gleichstand teilen sich alle den Preis (Namen alphabetisch).
## Ohne Wert (0 bzw. -100 dB) ist „namen“ leer und „text“ = „nicht vergeben“.
func awards() -> Array:
	var result: Array = []
	var sorted_rows: Array = rows.values()
	sorted_rows.sort_custom(func(a, b): return _name_before(a["name"], b["name"]))
	for award in AWARDS:
		var stat: String = award["wert"]
		var empty := NO_SCREAM_DB if stat == "lautester_schrei" else 0.0
		var best := empty
		for row in sorted_rows:
			best = maxf(best, float(row[stat]))
		var names: Array = []
		var peer_ids: Array = []
		if best > empty:
			for row in sorted_rows:
				if float(row[stat]) == best:
					names.append(row["name"])
					peer_ids.append(row["peer_id"])
		var value: Variant = best if stat == "lautester_schrei" else int(best)
		result.append({
			"key": award["key"],
			"titel": award["titel"],
			"namen": names,
			"peer_ids": peer_ids,
			"wert": value,
			"text": award["format"] % value if not names.is_empty() else "nicht vergeben",
		})
	return result


## „Neuer Abend“: alles auf Anfang (auch die Datei).
func reset() -> void:
	rows.clear()
	match_count = 0
	if FileAccess.file_exists(path):
		DirAccess.remove_absolute(path)
	changed.emit()


# ---------------------------------------------------------------------------
# Siegerehrung
# ---------------------------------------------------------------------------

## Host: Siegerehrung für alle starten. Niemand kann währenddessen beitreten.
## Gibt false zurück, wenn wir nicht Host sind oder noch nichts gewertet ist.
func start_ceremony() -> bool:
	if not Network.is_host() or rows.is_empty():
		return false
	Network.in_game = true
	_show_ceremony.rpc(ranking(), awards())
	return true


@rpc("authority", "reliable", "call_local")
func _show_ceremony(ranking_data: Array, awards_data: Array) -> void:
	Network.in_game = true
	ceremony_ranking = ranking_data
	ceremony_awards = awards_data
	print("[Abend] Siegerehrung: %d Spieler" % ranking_data.size())
	ceremony_started.emit()


# ---------------------------------------------------------------------------
# Speichern / Laden
# ---------------------------------------------------------------------------

func save() -> void:
	var config := ConfigFile.new()
	config.set_value(SECTION, "gespeichert", int(Time.get_unix_time_from_system()))
	config.set_value(SECTION, "matches", match_count)
	config.set_value(SECTION, "zeilen", rows.values())
	var err := config.save(path)
	if err != OK:
		push_warning("[Abend] %s konnte nicht gespeichert werden (Fehler %d)." % [path, err])


## Stand von der Platte lesen. Fehlt die Datei oder ist sie älter als
## MAX_AGE_SECONDS, beginnt ein neuer Abend.
func load_evening() -> void:
	rows.clear()
	match_count = 0
	var config := ConfigFile.new()
	if config.load(path) == OK:
		var saved: int = config.get_value(SECTION, "gespeichert", 0)
		if Time.get_unix_time_from_system() - saved <= MAX_AGE_SECONDS:
			match_count = int(config.get_value(SECTION, "matches", 0))
			var saved_rows: Variant = config.get_value(SECTION, "zeilen", [])
			if saved_rows is Array:
				for saved_row in saved_rows:
					if saved_row is Dictionary and saved_row.has("name"):
						var row := _row_for(str(saved_row["name"]))
						for key in row:
							if saved_row.has(key):
								row[key] = saved_row[key]
		else:
			print("[Abend] Gespeicherter Stand ist älter als 12 Stunden – neuer Abend.")
	changed.emit()


# ---------------------------------------------------------------------------
# Hilfsfunktionen
# ---------------------------------------------------------------------------

func _row_for(player_name: String) -> Dictionary:
	var key := player_name.to_lower()
	if not rows.has(key):
		rows[key] = {
			"name": player_name, "color": 0, "peer_id": 0,
			"match_siege": 0, "runden_siege": 0, "punkte": 0,
			"rausschubser": 0, "selbst_platscher": 0, "fische": 0,
			"lautester_schrei": NO_SCREAM_DB,
		}
	return rows[key]


static func _better(a: Dictionary, b: Dictionary) -> bool:
	for key in ["match_siege", "runden_siege", "punkte"]:
		if a[key] != b[key]:
			return a[key] > b[key]
	return _name_before(a["name"], b["name"])


static func _name_before(a: String, b: String) -> bool:
	var cmp := a.nocasecmp_to(b)
	return cmp < 0 if cmp != 0 else a < b
