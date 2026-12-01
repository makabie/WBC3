class_name RaceTrack
extends Node2D
## Eine Rennstrecke: geschlossene Mittellinie mit Breite, Abfragen, Zeichnung
## und – nur auf dem Host – die Schneewände.
##
## Die Linie entsteht aus den Kontrollpunkten (Catmull-Rom, geschlossen) und
## wird alle STEP Pixel abgetastet. s läuft im Kreis von 0 bis length, die
## Startlinie liegt bei s = 0. Alles hier ist Daten + Geometrie – ohne Zufall
## und auf allen PCs gleich.

## Abstand der abgetasteten Punkte (Pixel)
const STEP := 20.0
## project() sucht nur so weit um den letzten Weg (Pixel)
const SEARCH_RANGE := 240.0
## Wände: Dicke und Länge der Stücke (Pixel)
const WALL_THICKNESS := 40.0
const WALL_PIECE := 60.0
## Startaufstellung: Reihenabstand, Spaltenversatz, Abstand der ersten Reihe
## hinter der Linie (Pixel)
const GRID_ROW := 70.0
const GRID_COLUMN := 38.0
const GRID_FIRST := 50.0
## Zielscholle: Abstand zur Außenwand, Abstand der Plätze (Pixel)
const PARKING_GAP := 110.0
const PARKING_SPACING := 80.0
const PARKING_PER_ROW := 6

const ICE_COLOR := Color(0.82, 0.91, 0.98)
const ICE_LINE := Color(0.66, 0.8, 0.92)
const WALL_COLOR := Color(0.97, 0.99, 1.0)
const WALL_EDGE := Color(0.55, 0.7, 0.86)
const PARKING_COLOR := Color(0.72, 0.85, 0.95)

## Länge der Mittellinie (Pixel)
var length := 0.0
## Breite der Fahrbahn (Pixel)
var width := 320.0
var track_name := ""
var track_id := ""
## Umschließendes Rechteck der Fahrbahn samt Wänden
var bounds := Rect2()

var _points := PackedVector2Array()
var _step := STEP
var _body: StaticBody2D


## Strecke aus einer Beschreibung (RaceTracks.get_def) bauen.
func build(def: Dictionary) -> void:
	track_id = def.get("id", "")
	track_name = def.get("name", "")
	width = float(def.get("width", 320.0))
	_sample(def.get("points", PackedVector2Array()))
	_compute_bounds()
	queue_redraw()


## Auf dem Host: Schneewände als StaticBody2D bauen (Clients rechnen keine
## Physik). Die Wände liegen außerhalb der Fahrbahn.
func build_walls() -> void:
	if _body:
		_body.queue_free()
	_body = StaticBody2D.new()
	_body.name = "Waende"
	var material := PhysicsMaterial.new()
	material.friction = 0.05
	material.bounce = 0.3
	_body.physics_material_override = material
	add_child(_body)
	var pieces := maxi(ceili(length / WALL_PIECE), 3)
	for side in [-1.0, 1.0]:
		for k in pieces:
			var s0 := length * k / pieces
			var s1 := length * (k + 1) / pieces
			var a := _edge(s0, side)
			var b := _edge(s1, side)
			var shape := ConvexPolygonShape2D.new()
			shape.set_point_cloud(PackedVector2Array([a, b,
				b - _normal_at(s1) * side * WALL_THICKNESS, a - _normal_at(s0) * side * WALL_THICKNESS]))
			var owner_id := _body.create_shape_owner(_body)
			_body.shape_owner_add_shape(owner_id, shape)


# ---------------------------------------------------------------------------
# Abfragen
# ---------------------------------------------------------------------------

## Mittellinie bei s (läuft im Kreis).
func point_at(s: float) -> Vector2:
	var f := fposmod(s, length) / _step
	var i := int(f)
	var n := _points.size()
	return _points[i % n].lerp(_points[(i + 1) % n], f - i)


## Fahrtrichtung bei s (Länge 1).
func tangent_at(s: float) -> Vector2:
	var a := point_at(s - _step * 0.5)
	var b := point_at(s + _step * 0.5)
	return (b - a).normalized()


## Seitenrichtung bei s: links der Fahrtrichtung (auf dem Bildschirm nach
## innen, weil die Strecke gegen den Uhrzeigersinn läuft).
func _normal_at(s: float) -> Vector2:
	return tangent_at(s).orthogonal()


## Randpunkt der Fahrbahn; side = -1 links (innen), +1 rechts (außen).
func _edge(s: float, side: float) -> Vector2:
	return point_at(s) - _normal_at(s) * side * width / 2.0


## Wo liegt pos? { "s": Weg auf der Linie, "lateral": Abstand zur Linie }.
## lateral ist positiv rechts der Fahrtrichtung (außen).
## Gesucht wird nur ±SEARCH_RANGE um hint_s – so „springt“ niemand zu einem
## Streckenteil nebenan. hint_s < 0: überall suchen.
func project(pos: Vector2, hint_s: float) -> Dictionary:
	var n := _points.size()
	var first := 0
	var count := n
	if hint_s >= 0.0:
		var span := int(ceil(SEARCH_RANGE / _step))
		first = int(floor(fposmod(hint_s, length) / _step)) - span
		count = mini(span * 2 + 2, n)
	var best_dist := INF
	var best_s := 0.0
	for k in count:
		var i := posmod(first + k, n)
		var a := _points[i]
		var seg := _points[(i + 1) % n] - a
		var t := clampf((pos - a).dot(seg) / maxf(seg.length_squared(), 0.0001), 0.0, 1.0)
		var d := pos.distance_squared_to(a + seg * t)
		if d < best_dist:
			best_dist = d
			best_s = (i + t) * _step
	best_s = fposmod(best_s, length)
	var lateral := (pos - point_at(best_s)).dot(-_normal_at(best_s))
	return {"s": best_s, "lateral": lateral}


## Startaufstellung: Plätze in zwei Spalten hinter der Linie, Platz 0 vorn
## (links), Platz 1 versetzt rechts daneben.
func grid_positions(count: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for i in count:
		var s := length - GRID_FIRST - GRID_ROW * (i / 2) - (GRID_ROW / 2.0 if i % 2 == 1 else 0.0)
		var side := -1.0 if i % 2 == 0 else 1.0
		result.append(point_at(s) + _normal_at(s) * -side * GRID_COLUMN)
	return result


## Zielscholle: Plätze außerhalb der Außenwand neben der Startgeraden.
func parking_positions(count: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var s := length - 300.0
	var base := point_at(s) - _normal_at(s) * (width / 2.0 + WALL_THICKNESS + PARKING_GAP)
	var along := tangent_at(s)
	var out := -_normal_at(s)
	for i in count:
		var col := i % PARKING_PER_ROW
		var row := i / PARKING_PER_ROW
		result.append(base + along * (col - (PARKING_PER_ROW - 1) / 2.0) * PARKING_SPACING
			+ out * row * PARKING_SPACING)
	return result


## Fläche der Zielscholle (für Zeichnung und Tests).
func parking_rect() -> Rect2:
	var points := parking_positions(PARKING_PER_ROW * 2)
	var rect := Rect2(points[0], Vector2.ZERO)
	for p in points:
		rect = rect.expand(p)
	return rect.grow(PARKING_SPACING * 0.7)


## Kürzester Abstand von p zur Mittellinie (überall gesucht).
func distance_to_line(p: Vector2) -> float:
	return absf(project(p, -1.0)["lateral"])


## Mittellinie als Punktliste (für Minikarte und Tests).
func line_points() -> PackedVector2Array:
	return _points


# ---------------------------------------------------------------------------
# Aufbau und Zeichnung
# ---------------------------------------------------------------------------

func _sample(controls: PackedVector2Array) -> void:
	var n := controls.size()
	# Erst dicht abtasten (Catmull-Rom, geschlossen) …
	var dense := PackedVector2Array()
	for i in n:
		for k in 40:
			dense.append(_catmull(controls[(i - 1 + n) % n], controls[i],
				controls[(i + 1) % n], controls[(i + 2) % n], k / 40.0))
	var m := dense.size()
	var cumulative := PackedFloat64Array([0.0])
	for i in m:
		cumulative.append(cumulative[i] + dense[i].distance_to(dense[(i + 1) % m]))
	var total: float = cumulative[m]
	# … dann gleichmäßig alle STEP Pixel neu setzen
	var count := maxi(ceili(total / STEP), 8)
	_points = PackedVector2Array()
	var j := 0
	for i in count:
		var target := total * i / count
		while j < m - 1 and cumulative[j + 1] < target:
			j += 1
		var seg: float = cumulative[j + 1] - cumulative[j]
		_points.append(dense[j].lerp(dense[(j + 1) % m], (target - cumulative[j]) / maxf(seg, 0.0001)))
	length = 0.0
	for i in count:
		length += _points[i].distance_to(_points[(i + 1) % count])
	_step = length / count


static func _catmull(p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2, t: float) -> Vector2:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3)


func _compute_bounds() -> void:
	var rect := Rect2(_points[0], Vector2.ZERO)
	for p in _points:
		rect = rect.expand(p)
	bounds = rect.grow(width / 2.0 + WALL_THICKNESS)


func _draw() -> void:
	if _points.is_empty():
		return
	var closed := _points + PackedVector2Array([_points[0]])
	# Zielscholle neben der Startgeraden
	draw_rect(parking_rect(), PARKING_COLOR)
	draw_rect(parking_rect(), ICE_LINE, false, 3.0)
	# Wände (außen und innen), dann Fahrbahn
	draw_polyline(closed, WALL_EDGE, width + WALL_THICKNESS * 2.0 + 6.0)
	draw_polyline(closed, WALL_COLOR, width + WALL_THICKNESS * 2.0)
	draw_polyline(closed, ICE_COLOR, width)
	# Mittellinie gestrichelt
	for i in range(0, _points.size() - 1, 2):
		draw_line(_points[i], _points[i + 1], ICE_LINE, 3.0)
	_draw_start_line()


## Startlinie: Schachbrett quer über die Fahrbahn bei s = 0.
func _draw_start_line() -> void:
	var origin := point_at(0.0)
	var t := tangent_at(0.0)
	var n := _normal_at(0.0)
	var cells := 8
	var size := width / cells
	for row in 2:
		for c in cells:
			var color := Color.BLACK if (row + c) % 2 == 0 else Color.WHITE
			var center := origin + n * (width / 2.0 - size * (c + 0.5)) + t * (size * (row - 0.5))
			var corners := PackedVector2Array([
				center - t * size / 2.0 - n * size / 2.0, center + t * size / 2.0 - n * size / 2.0,
				center + t * size / 2.0 + n * size / 2.0, center - t * size / 2.0 + n * size / 2.0])
			draw_colored_polygon(corners, color)
