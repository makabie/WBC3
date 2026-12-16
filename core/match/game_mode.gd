class_name GameMode
extends Node2D
## Spielmodus-Schnittstelle. Jeder Modus erbt hiervon.
##
## So baut man einen neuen Modus (ohne den Kern zu ändern):
##   1. Ordner modes/<id>/ mit einer Szene, deren Wurzel-Skript
##      „extends GameMode“ hat.
##   2. Abschnitt [<id>] in config/spielmodi.cfg mit name, beschreibung,
##      szene und eigenen Einstellungen.
##   3. Die Funktionen unten überschreiben, die der Modus braucht.
##
## Der Match-Ablauf (core/match/match.gd) kennt nur diese Schnittstelle:
##
##   Runde starten:      prepare_round() → Countdown → begin_round()
##   Spielstand prüfen:  der Modus prüft selbst (z. B. in _physics_process)
##   Sieger melden:      round_finished.emit(sieger_id)
##                       (Teams: team_round_finished.emit(sieger_ids, text))
##   Punkte liefern:     points_awarded.emit(peer_id, punkte, grund)
##   Ansager-Ruf:        callout.emit("doppel_platsch")
##
## Aussehen: Das Walross gehört dem Spieler, nicht dem Modus. Jeder gestaltet
## es einmal unter „Mein Walross“ (Hauptmenü oder Lobby); es ist pro PC
## gespeichert und gilt in jedem Modus.
##   - Wer WalrusHerd benutzt, bekommt Skin, Farbe und Stimme automatisch.
##   - Wer selbst zeichnet, nimmt WalrusPainter mit Extras.get_look(id) und
##     Network.player_color(id), für Schreie Extras.play_voice(), für Namen
##     Extras.full_name().
##   - Modi speichern nie ein eigenes Aussehen.
##
## Wichtig: Die Szene wird auf ALLEN PCs geladen. Spiellogik läuft aber nur
## auf dem Host (die Funktionen mit „Host:“). Clients zeigen nur an, was der
## Host schickt (z. B. über die WalrusHerd oder eigene RPCs).

## Host: Runde ist vorbei. winner_id = 0 heißt: kein Sieger (Unentschieden).
signal round_finished(winner_id: int)
## Host: Runde vorbei, mehrere Sieger (leer = niemand), eigener Text. Jeder
## genannte Spieler bekommt einen Rundensieg (für Team-Modi).
signal team_round_finished(winner_ids: Array[int], text: String)
## Host: Ein Spieler bekommt Punkte (jederzeit möglich).
signal points_awarded(peer_id: int, points: int, reason: String)
## Host: Großer Text in der Bildschirmmitte bei allen.
signal announcement(text: String, duration: float)
## Host: Ansager-Ruf (Schlüssel aus config/stimme.cfg) bei allen – gesprochen
## und als Text. Unbekannte Schlüssel werden ignoriert.
signal callout(key: String)

## Einstellungen aus config/spielmodi.cfg.
var settings: Dictionary = {}
## Alle Spieler dieses Matches (sortiert, auf allen PCs gleich).
var player_ids: Array[int] = []
## Optional: Die Walross-Herde des Modus (für HUD-Anzeigen wie Abklingzeiten).
var herd: WalrusHerd = null


## Einstellung lesen, mit Standardwert.
func get_setting(key: String, default: Variant) -> Variant:
	return settings.get(key, default)


# ---------------------------------------------------------------------------
# Wird vom Match-Ablauf aufgerufen – in eigenen Modi überschreiben
# ---------------------------------------------------------------------------

## Alle PCs: einmal direkt nach dem Laden.
func setup_mode() -> void:
	pass


## Host: Neue Runde vorbereiten (aufstellen), Steuerung noch AUS.
func prepare_round(_round_number: int) -> void:
	pass


## Host: Countdown ist vorbei – Steuerung AN, los geht's.
func begin_round() -> void:
	pass


## Host: Runde ist vorbei und der Punktestand wurde gezeigt – aufräumen.
func end_round() -> void:
	pass


## Host: Ein Spieler hat das Spiel mitten im Match verlassen.
func on_player_left(_peer_id: int) -> void:
	pass


## Alle PCs: kurzer Text für die Statuszeile oben (z. B. Rundenzeit).
func get_status_text() -> String:
	return ""


## Alle PCs: Fähigkeiten-Zeile unten im HUD. Jeder Eintrag ist
## {"key": String, "label": String, "ready": bool}. Leer = die vier
## Standard-Fähigkeiten (Sprint, Hieb, Anker, Battle Cry) wie bisher.
func get_abilities() -> Array[Dictionary]:
	return []


## Alle PCs: Ladebalken im HUD (0..1). -1 = der Taste-E-Balken wie bisher.
func get_charge() -> float:
	return -1.0


## Alle PCs: modusabhängige Spalten der Statistik am Matchende, je
## [Überschrift, Stats-Schlüssel]. Name, Siege, Punkte, Battle Cries und
## lautester Schrei stehen immer dabei.
func get_stat_columns() -> Array:
	return [["Rausschubser", "rausschubser"], ["Selbst-Platscher", "selbst_platscher"]]


## Host: Ist das Match vorbei? Standard: Jemand hat „siege_fuer_match“
## Runden gewonnen oder „max_runden“ sind gespielt.
func is_match_over(round_wins: Dictionary, rounds_played: int) -> bool:
	var needed: int = get_setting("siege_fuer_match", 5)
	for wins in round_wins.values():
		if wins >= needed:
			return true
	return rounds_played >= int(get_setting("max_runden", 15))


## Host: Wer hat das Match gewonnen? Standard: meiste Rundensiege,
## bei Gleichstand die meisten Punkte.
func get_match_winner(round_wins: Dictionary, points: Dictionary) -> int:
	var best := 0
	for id in round_wins.keys():
		if best == 0 or round_wins[id] > round_wins[best] \
				or (round_wins[id] == round_wins[best] and points.get(id, 0) > points.get(best, 0)):
			best = id
	return best
