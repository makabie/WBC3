class_name IceFloe
extends Node2D
## Die Eisscholle: eine runde Scholle aus Ringsegmenten.
##
##   - Der Kern in der Mitte bricht nie ab.
##   - Darum liegen Ringe, jeder Ring ist in Stücke (Segmente) geteilt.
##   - Ein Segment kann „reißen“ (Risse sichtbar) und dann „abbrechen“.
##
## Die Scholle wird auf allen PCs gleich aufgebaut (gleiche Zahlen →
## gleiche Segmente). Übers Netz gehen nur Segment-Nummern.

const RING_WIDTH := 70.0
## Ungefähre Bogenlänge eines Segments (Pixel)
const SEGMENT_LENGTH := 150.0

const ICE_COLOR := Color(0.9, 0.96, 1.0)
const ICE_EDGE := Color(0.7, 0.85, 0.95)
const CRACK_COLOR := Color(0.35, 0.55, 0.75)
const WATER_COLOR := Color(0.05, 0.2, 0.4)

var radius := 400.0
var core_radius := 150.0
## Ein Segment: { ring, inner, outer, start, end, state } – state: 0 heil, 1 rissig, 2 weg
var segments: Array[Dictionary] = []
var _time := 0.0


## Scholle neu aufbauen (alle Segmente heil).
func build(new_radius: float, new_core_radius: float) -> void:
	radius = new_radius
	core_radius = minf(new_core_radius, new_radius)
	segments.clear()
	var ring_count := ceili((radius - core_radius) / RING_WIDTH)
	for ring in ring_count:
		var inner := core_radius + ring * (radius - core_radius) / ring_count
		var outer := core_radius + (ring + 1) * (radius - core_radius) / ring_count
		var count := maxi(6, roundi(TAU * outer / SEGMENT_LENGTH))
		for i in count:
			segments.append({
				"ring": ring, "inner": inner, "outer": outer,
				"start": TAU * i / count, "end": TAU * (i + 1) / count, "state": 0,
			})
	queue_redraw()


## Steht man an dieser Stelle auf Eis?
func is_on_ice(pos: Vector2) -> bool:
	var dist := pos.length()
	if dist <= core_radius:
		return true
	if dist > radius:
		return false
	var index := segment_at(pos)
	return index >= 0 and segments[index]["state"] != 2


## Nummer des Segments an dieser Stelle (-1 = Kern oder außerhalb).
func segment_at(pos: Vector2) -> int:
	var dist := pos.length()
	var angle := fposmod(pos.angle(), TAU)
	for i in segments.size():
		var s := segments[i]
		if dist >= s["inner"] and dist <= s["outer"] and angle >= s["start"] and angle < s["end"]:
			return i
	return -1


func set_segment_state(index: int, state: int) -> void:
	if index >= 0 and index < segments.size():
		segments[index]["state"] = state
		queue_redraw()


## Heile Segmente im äußersten noch vorhandenen Ring.
func outermost_intact_segments() -> Array[int]:
	var best_ring := -1
	var result: Array[int] = []
	for i in segments.size():
		var s := segments[i]
		if s["state"] != 0:
			continue
		if s["ring"] > best_ring:
			best_ring = s["ring"]
			result.clear()
		if s["ring"] == best_ring:
			result.append(i)
	return result


## Alle noch heilen Segmente (für den Sudden Death).
func intact_segments() -> Array[int]:
	var result: Array[int] = []
	for i in segments.size():
		if segments[i]["state"] == 0:
			result.append(i)
	return result


func _process(delta: float) -> void:
	_time += delta
	# Rissige Segmente blinken → jedes Frame neu zeichnen
	for s in segments:
		if s["state"] == 1:
			queue_redraw()
			return


func _draw() -> void:
	draw_rect(Rect2(-3000, -3000, 6000, 6000), WATER_COLOR)
	# Wellen-Andeutung
	for i in 10:
		var r := radius + 60.0 + i * 70.0
		draw_arc(Vector2.ZERO, r, 0, TAU, 96, Color(1, 1, 1, 0.04), 3.0)
	# Kern
	draw_circle(Vector2.ZERO, core_radius + 1.0, ICE_COLOR)
	# Segmente
	for s in segments:
		if s["state"] == 2:
			continue
		var poly := _segment_polygon(s)
		var col := ICE_COLOR
		if s["state"] == 1:
			var blink := 0.5 + 0.5 * sin(_time * 14.0)
			col = ICE_COLOR.lerp(Color(0.65, 0.8, 0.92), blink)
		draw_colored_polygon(poly, col)
		draw_polyline(poly + PackedVector2Array([poly[0]]), ICE_EDGE, 1.5)
		if s["state"] == 1:
			_draw_cracks(s)


func _segment_polygon(s: Dictionary) -> PackedVector2Array:
	var points := PackedVector2Array()
	var steps := 8
	for i in steps + 1:
		points.append(Vector2.from_angle(lerpf(s["start"], s["end"], float(i) / steps)) * s["outer"])
	for i in range(steps, -1, -1):
		points.append(Vector2.from_angle(lerpf(s["start"], s["end"], float(i) / steps)) * s["inner"])
	return points


## Zickzack-Risse über das Segment (immer gleich, damit nichts flackert).
func _draw_cracks(s: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2(s["start"], s["inner"]))
	for c in 2:
		var a: float = lerpf(s["start"], s["end"], 0.3 + 0.4 * c)
		var points := PackedVector2Array()
		for j in 6:
			var r: float = lerpf(s["inner"], s["outer"], j / 5.0)
			points.append(Vector2.from_angle(a + rng.randf_range(-0.04, 0.04)) * r)
		draw_polyline(points, CRACK_COLOR, 3.0)
