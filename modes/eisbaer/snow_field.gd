class_name SnowField
extends Node2D
## Das Eisfeld von „Herde gegen Eisbär“: eine runde Fläche mit Schneewall
## und sechs Eisblöcken als Deckung. Die Mitte liegt bei (0, 0).
##
## Alles ist ohne Zufall gebaut und auf allen PCs gleich. Wall (48 konvexe
## Stücke) und Blöcke sind nur auf dem Host echte StaticBody2D – die
## Clients zeigen sie bloß an.

## Der Wall liegt außerhalb des Spielfelds und ist so dick (Pixel)
const WALL_THICKNESS := 60.0
const WALL_PIECES := 48
## Sechs Eisblöcke (Kreise) bei diesem Anteil des Radius …
const BLOCK_COUNT := 6
const BLOCK_RADIUS := 40.0
const BLOCK_AT := 0.55
## … die Walrosse starten auf dem Kreis bei diesem Anteil
const SPAWN_AT := 0.8
## Abstände für freie Punkte (Fische): Wall, Blöcke; Wunschabstand zu Bär, Walrossen
const WALL_MARGIN := 60.0
const BLOCK_MARGIN := 70.0
const BEAR_DISTANCE := 160.0
const WALRUS_DISTANCE := 80.0
const FREE_POINT_TRIES := 30

const SNOW_COLOR := Color(0.9, 0.95, 1.0)
const SNOW_LINE := Color(0.72, 0.82, 0.92, 0.6)
const WALL_COLOR := Color(0.97, 0.98, 1.0)
const WALL_EDGE := Color(0.62, 0.74, 0.88)
const BLOCK_COLOR := Color(0.62, 0.8, 0.95)
const BLOCK_EDGE := Color(0.35, 0.55, 0.78)

## Radius des Spielfelds (ohne Wall)
var radius := 400.0
## Mittelpunkte der Eisblöcke
var blocks: Array[Vector2] = []

var _body: StaticBody2D


## Feld für `player_count` Spieler bauen: Radius = base + per_player × Spieler.
func build(player_count: int, base_radius: float, per_player: float) -> void:
	radius = base_radius + per_player * player_count
	blocks.clear()
	for i in BLOCK_COUNT:
		blocks.append(Vector2.from_angle(TAU * (i + 0.5) / BLOCK_COUNT) * radius * BLOCK_AT)
	if is_inside_tree() and multiplayer.is_server():
		_build_bodies()
	queue_redraw()


## Halbe Breite des sichtbaren Bildes samt Wall (für die Kamera).
func extent() -> float:
	return radius + WALL_THICKNESS


## Startplätze: Der Bär steht in der Mitte (nicht hier), die Walrosse
## gleichmäßig auf dem Kreis bei 80 % des Radius.
func spawn_points(count: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	for i in count:
		result.append(Vector2.from_angle(TAU * i / maxi(count, 1)) * radius * SPAWN_AT)
	return result


## Hält ein Kreis mit `margin` Abstand zum Wall und zu den Blöcken (Block
## und Rand zählen mit ihrer Größe) Abstand?
func is_clear(p: Vector2, wall_margin: float, block_margin: float) -> bool:
	if p.length() > radius - wall_margin:
		return false
	for b in blocks:
		if p.distance_to(b) < BLOCK_RADIUS + block_margin:
			return false
	return true


## Zufälliger Punkt für einen Fisch: 60 px vom Wall, 70 px von Blöcken und
## möglichst 160 px vom Bären und 80 px von Walrossen. Nach 30 Versuchen
## gilt der letzte Punkt, der Wall und Blöcke einhält; notfalls ein fester
## Punkt bei 80 %.
func random_free_point(rng: RandomNumberGenerator, bear_pos: Vector2, walrus_positions: Array) -> Vector2:
	var fallback := Vector2.INF
	var limit := radius - WALL_MARGIN
	for attempt in FREE_POINT_TRIES:
		var p := Vector2.from_angle(rng.randf() * TAU) * sqrt(rng.randf()) * limit
		if not is_clear(p, WALL_MARGIN, BLOCK_MARGIN):
			continue
		fallback = p
		if p.distance_to(bear_pos) < BEAR_DISTANCE:
			continue
		var near := false
		for other: Vector2 in walrus_positions:
			if p.distance_to(other) < WALRUS_DISTANCE:
				near = true
				break
		if not near:
			return p
	if fallback != Vector2.INF:
		return fallback
	return Vector2.RIGHT * radius * SPAWN_AT


## Liegt ein Punkt (Radius r) im Weg eines Blocks? Für die Bots.
func block_near(p: Vector2, r: float) -> int:
	for i in blocks.size():
		if p.distance_to(blocks[i]) < BLOCK_RADIUS + r:
			return i
	return -1


# ---------------------------------------------------------------------------
# Physik-Körper und Zeichnen
# ---------------------------------------------------------------------------

func _build_bodies() -> void:
	if _body:
		_body.free()
	_body = StaticBody2D.new()
	_body.name = "Waende"
	var material := PhysicsMaterial.new()
	material.friction = 0.05
	material.bounce = 0.35
	_body.physics_material_override = material
	# Wall: Ring aus 48 Trapezen (jedes für sich konvex)
	var outer := radius + WALL_THICKNESS
	for i in WALL_PIECES:
		var a0 := TAU * i / WALL_PIECES
		var a1 := TAU * (i + 1) / WALL_PIECES
		var shape := ConvexPolygonShape2D.new()
		shape.points = PackedVector2Array([
			Vector2.from_angle(a0) * radius, Vector2.from_angle(a1) * radius,
			Vector2.from_angle(a1) * outer, Vector2.from_angle(a0) * outer])
		var collision := CollisionShape2D.new()
		collision.shape = shape
		_body.add_child(collision)
	for b in blocks:
		var shape := CircleShape2D.new()
		shape.radius = BLOCK_RADIUS
		var collision := CollisionShape2D.new()
		collision.shape = shape
		collision.position = b
		_body.add_child(collision)
	add_child(_body)


func _draw() -> void:
	# Wall als dicker weißer Ring, darin das Eisfeld mit ein paar Linien
	draw_circle(Vector2.ZERO, radius + WALL_THICKNESS, WALL_COLOR)
	draw_arc(Vector2.ZERO, radius + WALL_THICKNESS - 2.0, 0.0, TAU, 96, WALL_EDGE, 4.0, true)
	draw_circle(Vector2.ZERO, radius, SNOW_COLOR)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 96, WALL_EDGE, 3.0, true)
	for ring in 3:
		draw_arc(Vector2.ZERO, radius * (ring + 1) / 4.0, 0.0, TAU, 64, SNOW_LINE, 1.0, true)
	for b in blocks:
		draw_circle(b, BLOCK_RADIUS, BLOCK_COLOR)
		draw_arc(b, BLOCK_RADIUS, 0.0, TAU, 32, BLOCK_EDGE, 4.0, true)
		draw_arc(b, BLOCK_RADIUS - 8.0, PI * 1.1, PI * 1.6, 8, Color(1, 1, 1, 0.8), 3.0, true)
