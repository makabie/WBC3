class_name RaceHazards
extends RefCounted
## Hindernisse einer Strecke: Eisberge, offene Kanten, Wasserlöcher, Blankeis
## und Fischschwärme. Reine Geometrie ohne Szene – alles ist aus den
## Streckendaten (race_tracks.gd) und der Rennzeit berechnet und deshalb auf
## allen PCs gleich.
##
## Orte stehen als Weg s entlang der Mittellinie und seitlicher Abstand
## (lateral, positiv = rechts der Fahrtrichtung, außen – wie RaceTrack.project).

## Fischschwarm: Zahl der Fische, Abstand entlang der Strecke (Pixel)
const FISH_COUNT := 9
const FISH_SPACING := 14.0
## Unter diesem Abstand rutscht man auf einem Fisch aus (Pixel), wie lange
## (Sekunden) und wie viel Pause je Walross bis zum nächsten Mal
const FISH_HIT := 60.0
const FISH_SLIP := 0.8
const FISH_PAUSE := 2.5
## Ab so weit hinter der halben Breite fällt man an einer offenen Kante ins Wasser
const EDGE_DROP := 10.0
## Rückkehr auf die Strecke: so weit um den Platz muss alles frei sein (Pixel)
const SAFE_GAP := 60.0
## Reibung auf Blankeis (Faktor wie friction_factor)
const ICE_FRICTION := 0.25

## An: die Hindernisse wirken. Aus: Strecke ohne alles (alle Wände zu).
var enabled := false
## Eisberge: { "s", "lat", "r", "pos" }
var icebergs: Array[Dictionary] = []
## Wasserlöcher: { "s", "lat", "r", "pos" }
var holes: Array[Dictionary] = []
## Offene Kanten: { "from", "to", "side" } (side -1 links/innen, +1 rechts/außen)
var edges: Array[Dictionary] = []
## Blankeis: { "from", "to" }
var ice: Array[Dictionary] = []
## Fischschwärme: { "s", "amp", "period" }
var schools: Array[Dictionary] = []

var _track: RaceTrack


## Aus der Beschreibung der Strecke (def["hazards"]) aufbauen. enabled = false
## lässt alles leer.
func setup(track: RaceTrack, data: Dictionary, on: bool) -> void:
	_track = track
	enabled = on
	icebergs.clear()
	holes.clear()
	edges.clear()
	ice.clear()
	schools.clear()
	if not on:
		return
	for d: Dictionary in data.get("icebergs", []):
		icebergs.append(_with_pos(d))
	for d: Dictionary in data.get("holes", []):
		holes.append(_with_pos(d))
	for d: Dictionary in data.get("edges", []):
		edges.append(d)
	for d: Dictionary in data.get("ice", []):
		ice.append(d)
	for d: Dictionary in data.get("schools", []):
		schools.append(d)


func _with_pos(d: Dictionary) -> Dictionary:
	var result := d.duplicate()
	result["pos"] = _track.pos_at(d["s"], d["lat"])
	return result


func is_empty() -> bool:
	return icebergs.is_empty() and holes.is_empty() and edges.is_empty() \
		and ice.is_empty() and schools.is_empty()


## Liegt s im Bereich von … bis … (im Kreis)?
func in_range(s: float, from: float, to: float) -> bool:
	var length := _track.length
	return fposmod(s - from, length) <= fposmod(to - from, length)


## Ist die Kante dieser Seite bei s offen (keine Wand)?
func edge_open(s: float, side: float) -> bool:
	for e in edges:
		if float(e["side"]) == side and in_range(s, e["from"], e["to"]):
			return true
	return false


## Fällt man bei s mit diesem seitlichen Abstand über eine offene Kante?
func drops_off(s: float, lateral: float) -> bool:
	for e in edges:
		if in_range(s, e["from"], e["to"]) and lateral * float(e["side"]) > _track.width / 2.0 + EDGE_DROP:
			return true
	return false


## Liegt die Mitte von pos in einem Wasserloch?
func in_hole(pos: Vector2) -> bool:
	for h in holes:
		if pos.distance_to(h["pos"]) < float(h["r"]):
			return true
	return false


## Ist bei s Blankeis?
func is_icy(s: float) -> bool:
	for i in ice:
		if in_range(s, i["from"], i["to"]):
			return true
	return false


## Orte der Fische eines Schwarms zur Rennzeit t: sie pendeln quer über die
## Bahn, jeder mit etwas Versatz.
func fish_positions(index: int, t: float) -> Array[Vector2]:
	var school: Dictionary = schools[index]
	var result: Array[Vector2] = []
	for k in FISH_COUNT:
		var lat := float(school["amp"]) * sin(TAU * t / float(school["period"]) + k * 0.45)
		result.append(_track.pos_at(float(school["s"]) + (k - (FISH_COUNT - 1) / 2.0) * FISH_SPACING, lat))
	return result


## Liegt pos zur Zeit t über einem Fisch?
func touches_fish(pos: Vector2, t: float) -> bool:
	for i in schools.size():
		for p in fish_positions(i, t):
			if pos.distance_to(p) < FISH_HIT:
				return true
	return false


## Ist bei s auf der Mittellinie genug Platz (SAFE_GAP) um Eisberge, Löcher,
## Schwärme und offene Kanten?
func is_safe(s: float) -> bool:
	var pos := _track.point_at(s)
	for o in icebergs:
		if pos.distance_to(o["pos"]) < float(o["r"]) + SAFE_GAP:
			return false
	for h in holes:
		if pos.distance_to(h["pos"]) < float(h["r"]) + SAFE_GAP:
			return false
	for sc in schools:
		if absf(_signed_gap(s, sc["s"])) < FISH_SPACING * FISH_COUNT / 2.0 + SAFE_GAP:
			return false
	for e in edges:
		if in_range(s, fposmod(e["from"] - SAFE_GAP, _track.length), fposmod(e["to"] + SAFE_GAP, _track.length)):
			return false
	return true


## Kürzester Abstand im Kreis von b nach a (mit Vorzeichen).
func _signed_gap(a: float, b: float) -> float:
	return fposmod(a - b + _track.length / 2.0, _track.length) - _track.length / 2.0


## Für Bots: Wo soll ein Bot seitlich fahren, wenn voraus (0 … ahead Pixel vor
## s, kurz dahinter noch) ein Eisberg oder Loch liegt? Gibt die Mitte der
## breiteren Lücke zurück, sonst `preferred`.
func steer_lateral(s: float, ahead: float, preferred: float) -> float:
	var half := _track.width / 2.0
	var best_gap := INF
	var result := preferred
	for list in [icebergs, holes]:
		for o: Dictionary in list:
			var gap := _signed_gap(o["s"], s)
			if gap < -float(o["r"]) - 30.0 or gap > ahead or gap >= best_gap:
				continue
			best_gap = gap
			var lo: float = float(o["lat"]) - float(o["r"])
			var hi: float = float(o["lat"]) + float(o["r"])
			# Hindernis berührt den bevorzugten Weg nicht → bleiben
			if preferred < lo - 45.0 or preferred > hi + 45.0:
				result = preferred
				continue
			var left_room := lo - (-half)
			var right_room := half - hi
			result = (-half + lo) / 2.0 if left_room > right_room else (hi + half) / 2.0
	return result


## Liegt voraus (kurz dahinter bis ahead Pixel vor s) ein Eisberg oder Loch?
func obstacle_ahead(s: float, ahead: float) -> bool:
	for list in [icebergs, holes]:
		for o: Dictionary in list:
			var gap := _signed_gap(o["s"], s)
			if gap > -float(o["r"]) - 30.0 and gap <= ahead:
				return true
	return false
