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
## Treibende Inseln (Treibeis) sind eine reine Funktion der Rundenzeit:
## set_time(elapsed) legt auf jedem PC dieselbe Lage fest.
## Bisse (Orca, siehe events/orca_event.gd) sind Kreise relativ zum Insel-
## mittelpunkt: Dort ist Wasser – außer im Kern, der bleibt unzerstörbar.

const RING_WIDTH := 70.0
## Ungefähre Bogenlänge eines Segments (Pixel)
const SEGMENT_LENGTH := 150.0
## Bots bleiben in diesem Anteil des sicheren Bereichs (Mitte bzw. Ringmitte)
const BOT_SAFE_FACTOR := 0.55
## Startplätze: Anteil des Radius bei Inseln ohne Loch
const SPAWN_FACTOR := 0.75
## Treibeis: zwei Walrosse auf einer Insel stehen so weit neben der Mitte
const SPAWN_PAIR_OFFSET := 40.0

const ICE_COLOR := Color(0.9, 0.96, 1.0)
const ICE_EDGE := Color(0.7, 0.85, 0.95)
const CRACK_COLOR := Color(0.35, 0.55, 0.75)
const WATER_COLOR := Color(0.05, 0.2, 0.4)

## ID der aktuellen Scholle (z. B. „klassisch“, „donut“)
var layout_id := ""
## Inseln: { center, hole, core, radius } – siehe FloeLayouts.
## Zusätzlich "start": Mittelpunkt bei t = 0, "drift": Richtung (falls sie treibt),
## "bites": Array von { "local": Vector2, "radius": float } (Orca-Bisse).
var islands: Array[Dictionary] = []
## Wer sprintet, ist in der Luft und fällt nicht ins Wasser (Treibeis)
var jump_by_sprint := false
## Treibeis: Tempo (px/s) und größte Verschiebung (px) der Außeninseln
var drift_speed := 0.0
var drift_max := 0.0
var _spawn_per_island := false
var _shift := 0.0
## Ein Segment: { island, ring, inner, outer, start, end, state } – Radien
## relativ zum Inselmittelpunkt; state: 0 heil, 1 rissig, 2 weg
var segments: Array[Dictionary] = []
var _time := 0.0


## Scholle nach einem Layout aus FloeLayouts neu aufbauen (alle Segmente heil).
func build(layout: Dictionary) -> void:
	layout_id = layout.get("id", "")
	jump_by_sprint = layout.get("jump_by_sprint", false)
	drift_speed = layout.get("drift_speed", 0.0)
	drift_max = layout.get("drift_max", 0.0)
	_spawn_per_island = layout.get("spawn_per_island", false)
	_shift = 0.0
	islands.clear()
	segments.clear()
	var layout_islands: Array = layout.get("islands", [])
	for island_index in layout_islands.size():
		var island: Dictionary = layout_islands[island_index].duplicate()
		island["core"] = clampf(island["core"], island["hole"], island["radius"])
		island["start"] = island["center"]
		island["bites"] = []
		islands.append(island)
		var core: float = island["core"]
		var radius: float = island["radius"]
		if island.get("single", false) and radius > core:
			# Ein einziges Segment über die ganze Insel (Treibeis)
			segments.append({
				"island": island_index, "ring": 0, "inner": core, "outer": radius,
				"start": 0.0, "end": TAU, "state": 0, "single": true,
			})
			continue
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


## Lage der treibenden Inseln zur Rundenzeit t (Sekunden). Läuft auf Host
## und Clients am Anfang jedes Physik-Ticks – gleiche Zeit, gleiche Lage.
func set_time(t: float) -> void:
	var shift := clampf(drift_speed * t, 0.0, drift_max)
	if shift == _shift:
		return
	_shift = shift
	for island in islands:
		if island.get("drift") is Vector2:
			island["center"] = island["start"] + island["drift"] * shift
	queue_redraw()


## Geschwindigkeit einer Insel (px/s); null, sobald sie ausgetrieben ist.
func island_velocity(index: int) -> Vector2:
	if index < 0 or index >= islands.size() or _shift >= drift_max:
		return Vector2.ZERO
	var drift: Variant = islands[index].get("drift")
	return drift * drift_speed if drift is Vector2 else Vector2.ZERO


## Geschwindigkeit des Eises an dieser Stelle (Wasser: null).
func ice_velocity_at(pos: Vector2) -> Vector2:
	if not is_on_ice(pos):
		return Vector2.ZERO
	return island_velocity(island_at(pos))


## Fällt ein Walross an dieser Stelle ins Wasser? Wer auf Treibeis sprintet,
## ist in der Luft und fällt erst, wenn er nach dem Sprint im Wasser steht.
func falls_into_water(pos: Vector2, sprinting: bool) -> bool:
	if jump_by_sprint and sprinting:
		return false
	return not is_on_ice(pos)


## Breite des Spalts zwischen zwei Inseln (Rand zu Rand, px).
func gap_between(a: int, b: int) -> float:
	var distance: float = islands[a]["center"].distance_to(islands[b]["center"])
	return distance - islands[a]["radius"] - islands[b]["radius"]


## Steht man an dieser Stelle auf Eis?
func is_on_ice(pos: Vector2) -> bool:
	for i in islands.size():
		var island := islands[i]
		var dist: float = (pos - island["center"]).length()
		if dist < island["hole"] or dist > island["radius"]:
			continue
		if dist <= island["core"] and island["core"] > island["hole"]:
			return true # Kern (Inseln ohne Kern, z. B. beim Treibeis, haben keinen)
		if _in_bite(island, pos):
			continue # weggebissen – Wasser
		var index := _segment_in_island(i, pos)
		if index >= 0 and segments[index]["state"] != 2:
			return true
	return false


## Liegt die Stelle im unzerstörbaren Kern einer Insel?
func is_core(pos: Vector2) -> bool:
	for island in islands:
		var dist: float = (pos - island["center"]).length()
		if dist >= island["hole"] and dist <= island["core"] and island["core"] > island["hole"]:
			return true
	return false


func _in_bite(island: Dictionary, pos: Vector2) -> bool:
	var local: Vector2 = pos - island["center"]
	for bite in island["bites"]:
		if local.distance_to(bite["local"]) <= bite["radius"]:
			return true
	return false


## Erster Eispunkt auf dem Strahl von außen (jenseits von extent()) zur
## Mitte in Richtung angle: { "pos", "island", "local" } – {} = kein Eis.
## local ist die Lage relativ zum Inselmittelpunkt (treibt mit der Insel).
func edge_point(angle: float) -> Dictionary:
	var dir := Vector2.from_angle(angle)
	var r := extent() + 10.0
	while r >= 0.0:
		var pos := dir * r
		if is_on_ice(pos):
			var island := island_at(pos)
			if island >= 0:
				return {"pos": pos, "island": island, "local": pos - islands[island]["center"]}
		r -= 2.0
	return {}


## Festes Eis: Kern oder ein heiles (nicht rissiges) Segment, nicht weggebissen.
func is_solid_ice(pos: Vector2) -> bool:
	if is_core(pos):
		return true
	if not is_on_ice(pos):
		return false
	var index := segment_at(pos)
	return index >= 0 and segments[index]["state"] == 0


## Zufälliger Punkt auf festem Eis, mindestens margin px vom Rand entfernt
## (ein Versuch): { "pos", "island", "local" } – {} = Versuch fehlgeschlagen.
## local ist die Lage relativ zum Inselmittelpunkt (treibt mit der Insel).
func random_ice_point(margin: float, rng: RandomNumberGenerator) -> Dictionary:
	var pos := Vector2.from_angle(rng.randf() * TAU) * extent() * sqrt(rng.randf())
	if not is_solid_ice(pos):
		return {}
	for i in 8:
		if not is_solid_ice(pos + Vector2.from_angle(TAU * i / 8.0) * margin):
			return {}
	var island := island_at(pos)
	if island < 0:
		return {}
	return {"pos": pos, "island": island, "local": pos - islands[island]["center"]}


## Orca-Biss: Kreis um local (relativ zum Inselmittelpunkt) wird Wasser.
## Der Kern bleibt Eis (is_on_ice prüft ihn zuerst).
func add_bite(island: int, local: Vector2, radius: float) -> void:
	if island < 0 or island >= islands.size():
		return
	islands[island]["bites"].append({"local": local, "radius": radius})
	queue_redraw()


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


## Größter Abstand vom Nullpunkt, an dem Eis sein kann (für Kamera und
## Möwen). Treibende Inseln zählen ganz ausgetrieben – die Kamera bleibt ruhig.
func extent() -> float:
	var result := 0.0
	for island in islands:
		var center: Vector2 = island["start"]
		if island.get("drift") is Vector2:
			center += island["drift"] * drift_max
		result = maxf(result, center.length() + island["radius"])
	return result


## n Startplätze, reihum auf die Inseln verteilt. Insel ohne Loch: Kreis bei
## 75 % des Radius, beginnend oben. Mit Loch: Kreis in der Ringmitte.
func spawn_points(n: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	if islands.is_empty():
		return result
	if _spawn_per_island:
		return _spawn_points_per_island(n)
	var count := islands.size()
	for i in n:
		var island := islands[i % count]
		# So viele Walrosse stehen auf dieser Insel
		var on_island := (n - i % count + count - 1) / count
		var slot := i / count
		var center: Vector2 = island["center"]
		result.append(center + Vector2.from_angle(TAU * slot / on_island - PI / 2) * _spawn_radius(island))
	return result


## Treibeis: Bis zu einem Walross pro Insel gleichmäßig auf die Inseln
## außerhalb des Kerns verteilt (in der Inselmitte); bei mehr Walrossen
## reihum zwei pro Insel, quer zur Außenrichtung ±SPAWN_PAIR_OFFSET versetzt.
func _spawn_points_per_island(n: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var spawn_islands: Array[Dictionary] = []
	for island in islands:
		if island["core"] < island["radius"]:
			spawn_islands.append(island)
	if spawn_islands.is_empty():
		spawn_islands = islands.duplicate()
	var count := spawn_islands.size()
	for i in n:
		var island: Dictionary
		var offset := 0.0
		if n <= count:
			island = spawn_islands[i * count / n]
		else:
			island = spawn_islands[i % count]
			var on_island := (n - i % count + count - 1) / count
			offset = (i / count - (on_island - 1) / 2.0) * 2.0 * SPAWN_PAIR_OFFSET
		var center: Vector2 = island["center"]
		var side := center.normalized().orthogonal() if center.length() > 0.1 else Vector2.RIGHT
		result.append(center + side * offset)
	return result


## Sicherer Bereich für einen Bot an dieser Position:
## { "center": Vector2, "radius": float }. Auf einer Insel ohne Loch ist
## das ihre Mitte, beim Donut der nächste Punkt der Ringmitte (sonst liefen
## Bots ins Loch).
func bot_home(pos: Vector2) -> Dictionary:
	var best := {"center": Vector2.ZERO, "radius": 200.0}
	var best_dist := INF
	for index in islands.size():
		var island := islands[index]
		if not _island_has_ice(index):
			continue # versunken – dort ist nichts mehr sicher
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


## Hat die Insel noch Eis (Kern oder ein nicht abgebrochenes Segment)?
func _island_has_ice(index: int) -> bool:
	if islands[index]["core"] > islands[index]["hole"]:
		return true
	for s in segments:
		if s["island"] == index and s["state"] != 2:
			return true
	return false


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
	# Segmente
	for s in segments:
		if s["state"] == 2:
			continue
		var col := ICE_COLOR
		if s["state"] == 1:
			var blink := 0.5 + 0.5 * sin(_time * 14.0)
			col = ICE_COLOR.lerp(Color(0.65, 0.8, 0.92), blink)
		if s.get("single", false) and s["inner"] <= 0.0:
			# Ganze Insel als Kreis (Treibeis) – kein Polygon
			var center: Vector2 = islands[s["island"]]["center"]
			draw_circle(center, s["outer"], col)
			draw_arc(center, s["outer"], 0, TAU, 64, ICE_EDGE, 1.5)
			if s["state"] == 1:
				_draw_cracks(s)
			continue
		var poly := _segment_polygon(s)
		draw_colored_polygon(poly, col)
		draw_polyline(poly + PackedVector2Array([poly[0]]), ICE_EDGE, 1.5)
		if s["state"] == 1:
			_draw_cracks(s)
	# Orca-Bisse (Wasser) über den Segmenten, darüber der unzerstörbare Kern
	for island in islands:
		for bite in island["bites"]:
			var at: Vector2 = island["center"] + bite["local"]
			draw_circle(at, bite["radius"], WATER_COLOR)
			draw_arc(at, bite["radius"], 0, TAU, 48, ICE_EDGE, 1.5)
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
