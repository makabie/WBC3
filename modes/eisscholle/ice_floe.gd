class_name IceFloe
extends Node2D
## Die Eisscholle: eine oder mehrere Inseln aus Ringsegmenten.
##
##   - Jede Insel (siehe FloeLayouts) hat einen Kern, der nie abbricht.
##     Der Donut hat in der Mitte ein Loch – dort ist Wasser.
##   - Um den Kern liegen Ringe, jeder Ring ist in Stücke (Segmente) geteilt.
##   - Ein Segment kann „reißen“ (Risse sichtbar) und dann „abbrechen“.
##
## Die Scholle wird auf allen PCs gleich aufgebaut (gleiches Layout →
## gleiche Segmente). Übers Netz gehen nur Schollen-ID und Segment-Nummern.

const RING_WIDTH := 70.0
## Ungefähre Bogenlänge eines Segments (Pixel)
const SEGMENT_LENGTH := 150.0
## Bots bleiben in diesem Anteil des sicheren Bereichs (Mitte bzw. Ringmitte)
const BOT_SAFE_FACTOR := 0.55
## Startplätze: Anteil des Radius bei Inseln ohne Loch
const SPAWN_FACTOR := 0.75

const ICE_COLOR := Color(0.9, 0.96, 1.0)
const ICE_EDGE := Color(0.7, 0.85, 0.95)
const CRACK_COLOR := Color(0.35, 0.55, 0.75)
const WATER_COLOR := Color(0.05, 0.2, 0.4)

## ID der aktuellen Scholle (z. B. „klassisch“, „donut“)
var layout_id := ""
## Inseln: { center, hole, core, radius } – siehe FloeLayouts
var islands: Array[Dictionary] = []
## Ein Segment: { island, ring, inner, outer, start, end, state } – Radien
## relativ zum Inselmittelpunkt; state: 0 heil, 1 rissig, 2 weg
var segments: Array[Dictionary] = []
var _time := 0.0


## Scholle nach einem Layout aus FloeLayouts neu aufbauen (alle Segmente heil).
func build(layout: Dictionary) -> void:
	layout_id = layout.get("id", "")
	islands.clear()
	segments.clear()
	var layout_islands: Array = layout.get("islands", [])
	for island_index in layout_islands.size():
		var island: Dictionary = layout_islands[island_index].duplicate()
		island["core"] = clampf(island["core"], island["hole"], island["radius"])
		islands.append(island)
		var core: float = island["core"]
		var radius: float = island["radius"]
		var ring_count := ceili((radius - core) / RING_WIDTH)
		for ring in ring_count:
			var inner := core + ring * (radius - core) / ring_count
			var outer := core + (ring + 1) * (radius - core) / ring_count
			var count := maxi(6, roundi(TAU * outer / SEGMENT_LENGTH))
			for i in count:
				segments.append({
					"island": island_index, "ring": ring, "inner": inner, "outer": outer,
					"start": TAU * i / count, "end": TAU * (i + 1) / count, "state": 0,
				})
	queue_redraw()


## Steht man an dieser Stelle auf Eis?
func is_on_ice(pos: Vector2) -> bool:
	for i in islands.size():
		var island := islands[i]
		var dist: float = (pos - island["center"]).length()
		if dist < island["hole"] or dist > island["radius"]:
			continue
		if dist <= island["core"]:
			return true
		var index := _segment_in_island(i, pos)
		if index >= 0 and segments[index]["state"] != 2:
			return true
	return false


## Nummer des Segments an dieser Stelle (-1 = Kern, Loch oder außerhalb).
func segment_at(pos: Vector2) -> int:
	for i in islands.size():
		var index := _segment_in_island(i, pos)
		if index >= 0:
			return index
	return -1


## Nummer der Insel an dieser Stelle (-1 = Wasser oder Loch).
## Abgebrochene Segmente zählen noch zur Insel.
func island_at(pos: Vector2) -> int:
	for i in islands.size():
		var dist: float = (pos - islands[i]["center"]).length()
		if dist >= islands[i]["hole"] and dist <= islands[i]["radius"]:
			return i
	return -1


## Größter Abstand vom Nullpunkt, an dem Eis sein kann (für Kamera und Möwen).
func extent() -> float:
	var result := 0.0
	for island in islands:
		result = maxf(result, island["center"].length() + island["radius"])
	return result


## n Startplätze, reihum auf die Inseln verteilt. Insel ohne Loch: Kreis bei
## 75 % des Radius, beginnend oben. Mit Loch: Kreis in der Ringmitte.
func spawn_points(n: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	if islands.is_empty():
		return result
	var count := islands.size()
	for i in n:
		var island := islands[i % count]
		# So viele Walrosse stehen auf dieser Insel
		var on_island := (n - i % count + count - 1) / count
		var slot := i / count
		var center: Vector2 = island["center"]
		result.append(center + Vector2.from_angle(TAU * slot / on_island - PI / 2) * _spawn_radius(island))
	return result


## Sicherer Bereich für einen Bot an dieser Position:
## { "center": Vector2, "radius": float }. Auf einer Insel ohne Loch ist
## das ihre Mitte, beim Donut der nächste Punkt der Ringmitte (sonst liefen
## Bots ins Loch).
func bot_home(pos: Vector2) -> Dictionary:
	var best := {"center": Vector2.ZERO, "radius": 200.0}
	var best_dist := INF
	for island in islands:
		var center: Vector2 = island["center"]
		var home := center
		var safe: float = island["radius"] * BOT_SAFE_FACTOR
		if island["hole"] > 0.0:
			var offset := pos - center
			var dir := offset.normalized() if offset.length() > 0.1 else Vector2.UP
			home = center + dir * _ring_middle(island)
			safe = (island["radius"] - island["hole"]) / 2.0 * BOT_SAFE_FACTOR
		var dist := pos.distance_to(home)
		if dist < best_dist:
			best_dist = dist
			best = {"center": home, "radius": safe}
	return best


func _ring_middle(island: Dictionary) -> float:
	return (island["hole"] + island["radius"]) / 2.0


func _spawn_radius(island: Dictionary) -> float:
	return _ring_middle(island) if island["hole"] > 0.0 else island["radius"] * SPAWN_FACTOR


func _segment_in_island(island_index: int, pos: Vector2) -> int:
	var local: Vector2 = pos - islands[island_index]["center"]
	var dist := local.length()
	var angle := fposmod(local.angle(), TAU)
	for i in segments.size():
		var s := segments[i]
		if s["island"] == island_index and dist >= s["inner"] and dist <= s["outer"] \
				and angle >= s["start"] and angle < s["end"]:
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
		var r := extent() + 60.0 + i * 70.0
		draw_arc(Vector2.ZERO, r, 0, TAU, 96, Color(1, 1, 1, 0.04), 3.0)
	# Kerne (beim Donut ein Ring um das Loch)
	for island in islands:
		var center: Vector2 = island["center"]
		if island["hole"] > 0.0:
			# Als Kreisring aus Stücken (ein Polygon kann kein Loch haben)
			for i in 16:
				draw_colored_polygon(_ring_polygon(center, island["hole"], island["core"] + 1.0,
					TAU * i / 16, TAU * (i + 1) / 16), ICE_COLOR)
			draw_arc(center, island["hole"], 0, TAU, 128, ICE_EDGE, 1.5)
		else:
			draw_circle(center, island["core"] + 1.0, ICE_COLOR)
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
	return _ring_polygon(islands[s["island"]]["center"], s["inner"], s["outer"], s["start"], s["end"])


## Polygon eines Kreisring-Stücks zwischen zwei Radien und zwei Winkeln.
func _ring_polygon(center: Vector2, inner: float, outer: float, start: float, end: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	var steps := 8
	for i in steps + 1:
		points.append(center + Vector2.from_angle(lerpf(start, end, float(i) / steps)) * outer)
	for i in range(steps, -1, -1):
		points.append(center + Vector2.from_angle(lerpf(start, end, float(i) / steps)) * inner)
	return points


## Zickzack-Risse über das Segment (immer gleich, damit nichts flackert).
func _draw_cracks(s: Dictionary) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2(s["start"], s["inner"]))
	var center: Vector2 = islands[s["island"]]["center"]
	for c in 2:
		var a: float = lerpf(s["start"], s["end"], 0.3 + 0.4 * c)
		var points := PackedVector2Array()
		for j in 6:
			var r: float = lerpf(s["inner"], s["outer"], j / 5.0)
			points.append(center + Vector2.from_angle(a + rng.randf_range(-0.04, 0.04)) * r)
		draw_polyline(points, CRACK_COLOR, 3.0)
