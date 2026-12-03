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
const WATER_COLOR := Color(0.1, 0.32, 0.55)
const WATER_EDGE := Color(0.06, 0.2, 0.38)
const BLANK_COLOR := Color(0.9, 0.97, 1.0)
const BLANK_LINE := Color(1.0, 1.0, 1.0, 0.8)
const BERG_COLOR := Color(0.86, 0.95, 1.0)
const BERG_SHADE := Color(0.6, 0.78, 0.92)
const FISH_COLOR := Color(0.95, 0.55, 0.3)

## Länge der Mittellinie (Pixel)
var length := 0.0
## Breite der Fahrbahn (Pixel)
var width := 320.0
var track_name := ""
var track_id := ""
## Umschließendes Rechteck der Fahrbahn samt Wänden
var bounds := Rect2()
## Hindernisse (leer, wenn aus) – siehe race_hazards.gd
var hazards := RaceHazards.new()
## Rennzeit für die Fische (Sekunden); der Modus setzt sie jeden Frame
var clock := 0.0:
	set(value):
		clock = value
		if _fish_layer and not hazards.schools.is_empty():
			_fish_layer.queue_redraw()

var _fish_layer: Node2D
var _points := PackedVector2Array()
var _step := STEP
var _body: StaticBody2D


## Strecke aus einer Beschreibung (RaceTracks.get_def) bauen. with_hazards =
## false: ohne Eisberge, Löcher, Blankeis, Schwärme und offene Kanten.
func build(def: Dictionary, with_hazards: bool = true) -> void:
	track_id = def.get("id", "")
	track_name = def.get("name", "")
	width = float(def.get("width", 320.0))
	_sample(def.get("points", PackedVector2Array()))
	_compute_bounds()
	hazards.setup(self, def.get("hazards", {}), with_hazards)
	if _fish_layer == null:
		_fish_layer = FishLayer.new()
		_fish_layer.track = self
		_fish_layer.z_index = 1
		add_child(_fish_layer)
	queue_redraw()


## Auf dem Host: Schneewände (und Eisberge) als StaticBody2D bauen (Clients
## rechnen keine Physik). Die Wände liegen außerhalb der Fahrbahn; an offenen
## Kanten fehlen sie.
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
			if hazards.edge_open((s0 + s1) / 2.0, side):
				continue
			var a := _edge(s0, side)
			var b := _edge(s1, side)
			var shape := ConvexPolygonShape2D.new()
			shape.set_point_cloud(PackedVector2Array([a, b,
				b - _normal_at(s1) * side * WALL_THICKNESS, a - _normal_at(s0) * side * WALL_THICKNESS]))
			var owner_id := _body.create_shape_owner(_body)
			_body.shape_owner_add_shape(owner_id, shape)
	for berg in hazards.icebergs:
		var circle := CircleShape2D.new()
		circle.radius = float(berg["r"])
		var owner_id := _body.create_shape_owner(_body)
		_body.shape_owner_add_shape(owner_id, circle)
		_body.shape_owner_set_transform(owner_id, Transform2D(0.0, berg["pos"]))


# ---------------------------------------------------------------------------
# Abfragen
# ---------------------------------------------------------------------------

## Mittellinie bei s (läuft im Kreis).
func point_at(s: float) -> Vector2:
	var f := fposmod(s, length) / _step
	var i := int(f)
	var n := _points.size()
	return _points[i % n].lerp(_points[(i + 1) % n], f - i)


## Ort bei Weg s und seitlichem Abstand lateral (positiv = rechts/außen).
func pos_at(s: float, lateral: float) -> Vector2:
	return point_at(s) - _normal_at(s) * lateral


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
	# Wasser hinter offenen Kanten
	for e in hazards.edges:
		_draw_side_strip(e["from"], e["to"], float(e["side"]), WATER_COLOR, width / 2.0 + 90.0, 180.0)
	# Wände (außen und innen, an offenen Kanten unterbrochen), dann Fahrbahn
	for side in [-1.0, 1.0]:
		_draw_walls(side)
	draw_polyline(closed, ICE_COLOR, width)
	# Blankeis: heller, glatter Streifen
	for i in hazards.ice:
		_draw_strip(i["from"], i["to"], 0.0, BLANK_COLOR, width - 16.0)
		_draw_strip(i["from"], i["to"], 0.0, BLANK_LINE, 4.0)
	# Löcher und Eisberge
	for h in hazards.holes:
		draw_circle(h["pos"], float(h["r"]) + 6.0, WATER_EDGE)
		draw_circle(h["pos"], float(h["r"]), WATER_COLOR)
	for berg in hazards.icebergs:
		_draw_iceberg(berg["pos"], float(berg["r"]))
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


## Streifen entlang der Strecke von s0 bis s1 (im Kreis), seitlich um `offset`
## versetzt.
func _strip_points(s0: float, s1: float, offset: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	var span := fposmod(s1 - s0, length)
	var n := maxi(ceili(span / STEP), 1)
	for k in n + 1:
		points.append(pos_at(s0 + span * k / n, offset))
	return points


func _draw_strip(s0: float, s1: float, offset: float, color: Color, strip_width: float) -> void:
	draw_polyline(_strip_points(s0, s1, offset), color, strip_width)


func _draw_side_strip(s0: float, s1: float, side: float, color: Color, offset: float, strip_width: float) -> void:
	draw_polyline(_strip_points(s0, s1, offset * side), color, strip_width)


## Schneewand einer Seite; an offenen Kanten unterbrochen.
func _draw_walls(side: float) -> void:
	var offset := (width + WALL_THICKNESS) / 2.0 * side
	var run := PackedVector2Array()
	var count := _points.size()
	for i in count + 1:
		var s := i * _step
		if hazards.edge_open(s, side):
			_flush_wall(run)
			run = PackedVector2Array()
		else:
			run.append(pos_at(s, offset))
	_flush_wall(run)


func _flush_wall(run: PackedVector2Array) -> void:
	if run.size() < 2:
		return
	draw_polyline(run, WALL_EDGE, WALL_THICKNESS + 6.0)
	draw_polyline(run, WALL_COLOR, WALL_THICKNESS)


func _draw_iceberg(center: Vector2, radius: float) -> void:
	var points := PackedVector2Array()
	for k in 9:
		var a := TAU * k / 9.0 + center.x * 0.013
		points.append(center + Vector2.from_angle(a) * radius * (0.88 + 0.12 * sin(k * 2.3 + center.y * 0.01)))
	draw_colored_polygon(points, BERG_SHADE)
	var top := PackedVector2Array()
	for p in points:
		top.append(center + (p - center) * 0.8 - Vector2(0, radius * 0.08))
	draw_colored_polygon(top, BERG_COLOR)


## Fischschwärme: eigene Ebene, damit nur sie jeden Frame neu gezeichnet wird.
class FishLayer extends Node2D:
	var track: RaceTrack

	func _draw() -> void:
		if track == null:
			return
		for i in track.hazards.schools.size():
			for p in track.hazards.fish_positions(i, track.clock):
				draw_colored_polygon(PackedVector2Array([p + Vector2(-14, 0), p + Vector2(0, -7),
					p + Vector2(14, 0), p + Vector2(0, 7)]), RaceTrack.FISH_COLOR)
				draw_colored_polygon(PackedVector2Array([p + Vector2(12, 0), p + Vector2(22, -7),
					p + Vector2(22, 7)]), RaceTrack.FISH_COLOR)
