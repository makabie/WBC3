class_name ArenaMap
extends Node2D
## Karte der Battle-Cry-Arena: ein Rechteck im Format 16:9 mit Eisblöcken.
##
## Die Mitte der Arena liegt bei (0, 0). Die Blöcke stehen punktsymmetrisch
## (zu jedem Block gibt es einen gegenüber) und ohne Zufall – so ist die
## Karte auf allen PCs gleich und für jeden Startplatz fair.
## Wände und Blöcke sind StaticBody2D: Die Walrosse prallen auf dem Host
## daran ab. Schüsse prüfen Wände selbst (wall_hit).

## Wanddicke außerhalb des Spielfelds (Pixel)
const WALL_THICKNESS := 60.0
## Blöcke als Anteile von Breite/Höhe: [Mitte x, Mitte y, halbe Breite, halbe Höhe].
## Zu jedem Block außer dem mittleren gehört der gespiegelte (−x, −y).
const BLOCKS: Array = [
	[0.0, 0.0, 0.04, 0.08],
	[-0.22, -0.2, 0.05, 0.035], [0.22, 0.2, 0.05, 0.035],
	[0.22, -0.2, 0.05, 0.035], [-0.22, 0.2, 0.05, 0.035],
	[0.0, -0.28, 0.08, 0.03], [0.0, 0.28, 0.08, 0.03],
	[-0.36, 0.0, 0.02, 0.1], [0.36, 0.0, 0.02, 0.1],
]
## Startplätze liegen auf einer Ellipse mit diesem Abstand zum Rand
const SPAWN_MARGIN := 80.0

const FLOOR_COLOR := Color(0.78, 0.88, 0.96)
const FLOOR_LINE := Color(0.62, 0.76, 0.9, 0.6)
const WALL_COLOR := Color(0.3, 0.45, 0.62)
const BLOCK_COLOR := Color(0.62, 0.8, 0.95)
const BLOCK_EDGE := Color(0.35, 0.55, 0.78)

## Spielfeld (ohne Wände)
var rect := Rect2(-550, -310, 1100, 620)
## Eisblöcke (Weltkoordinaten)
var blocks: Array[Rect2] = []

var _body: StaticBody2D


## Karte für `player_count` Spieler bauen: Breite = base + per_player × Spieler.
func build(player_count: int, base_width: float, per_player: float) -> void:
	var width := base_width + per_player * player_count
	var height := width * 9.0 / 16.0
	rect = Rect2(-width / 2.0, -height / 2.0, width, height)
	blocks.clear()
	for b in BLOCKS:
		var center := Vector2(b[0] * width, b[1] * height)
		var half := Vector2(b[2] * width, b[3] * height)
		blocks.append(Rect2(center - half, half * 2.0))
	_build_bodies()
	queue_redraw()


## Halber Durchmesser des Spielfelds (Mitte bis Ecke) – Startradius des Frostrings.
func circumradius() -> float:
	return rect.size.length() / 2.0


## Ist ein Kreis mit `radius` um p ganz im Spielfeld und frei von Blöcken?
func is_free(p: Vector2, radius: float = 0.0) -> bool:
	if not rect.grow(-radius).has_point(p):
		return false
	for b in blocks:
		if b.grow(radius).has_point(p):
			return false
	return true


## Punkt ins Spielfeld begrenzen (z. B. den Zielpunkt der Maus).
func clamp_point(p: Vector2) -> Vector2:
	return p.clamp(rect.position, rect.end)


## `count` Startplätze auf einer Ellipse um die Mitte, gleichmäßig verteilt.
func spawn_points(count: int) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var radii := rect.size / 2.0 - Vector2(SPAWN_MARGIN, SPAWN_MARGIN)
	for i in count:
		# Bei 2 Spielern links und rechts, sonst reihum (Blöcke liegen innen)
		var angle := PI + TAU * i / count
		result.append(Vector2(cos(angle) * radii.x, sin(angle) * radii.y))
	return result


## Trifft eine Kugel mit `radius` auf der Strecke a → b eine Wand oder einen
## Block? Ergebnis: Anteil der Strecke bis zum ersten Kontakt (0..1),
## -1 = frei.
func wall_hit(a: Vector2, b: Vector2, radius: float = 0.0) -> float:
	var best := -1.0
	# Spielfeldrand: ab wann verlässt die Kugel das (verkleinerte) Feld?
	var inner := rect.grow(-radius)
	if not inner.has_point(b):
		best = _exit_fraction(a, b, inner)
	for block in blocks:
		var t := _segment_rect(a, b, block.grow(radius))
		if t >= 0.0 and (best < 0.0 or t < best):
			best = t
	return best


## Kurzform: ist die Strecke a → b durch eine Wand versperrt?
func hits_wall(a: Vector2, b: Vector2, radius: float = 0.0) -> bool:
	return wall_hit(a, b, radius) >= 0.0


## Zufälliger freier Punkt mit `margin` Abstand zu Wänden und Blöcken.
func random_free_point(margin: float, rng: RandomNumberGenerator = null) -> Vector2:
	var inner := rect.grow(-margin)
	for attempt in 200:
		var x := rng.randf() if rng else randf()
		var y := rng.randf() if rng else randf()
		var p := inner.position + Vector2(x, y) * inner.size
		if is_free(p, margin):
			return p
	return Vector2(0.0, rect.position.y + margin) # Notfall: oberer Rand, Mitte


# ---------------------------------------------------------------------------
# Geometrie
# ---------------------------------------------------------------------------

## Erster Eintritt der Strecke a → b in das Rechteck r (Anteil 0..1), -1 = nie.
## Startet a schon im Rechteck, zählt das als Treffer bei 0.
static func _segment_rect(a: Vector2, b: Vector2, r: Rect2) -> float:
	if r.has_point(a):
		return 0.0
	var d := b - a
	var t_min := 0.0
	var t_max := 1.0
	for axis in 2:
		var lo := r.position[axis]
		var hi := r.end[axis]
		if absf(d[axis]) < 0.000001:
			if a[axis] < lo or a[axis] > hi:
				return -1.0
			continue
		var t1 := (lo - a[axis]) / d[axis]
		var t2 := (hi - a[axis]) / d[axis]
		if t1 > t2:
			var tmp := t1
			t1 = t2
			t2 = tmp
		t_min = maxf(t_min, t1)
		t_max = minf(t_max, t2)
		if t_min > t_max:
			return -1.0
	return t_min


## Wann verlässt die Strecke a → b das Rechteck r? (a liegt drin, b nicht)
static func _exit_fraction(a: Vector2, b: Vector2, r: Rect2) -> float:
	if not r.has_point(a):
		return 0.0
	var d := b - a
	var t := 1.0
	for axis in 2:
		if d[axis] > 0.0:
			t = minf(t, (r.end[axis] - a[axis]) / d[axis])
		elif d[axis] < 0.0:
			t = minf(t, (r.position[axis] - a[axis]) / d[axis])
	return clampf(t, 0.0, 1.0)


# ---------------------------------------------------------------------------
# Physik-Körper und Zeichnen
# ---------------------------------------------------------------------------

func _build_bodies() -> void:
	if _body:
		_body.queue_free()
	_body = StaticBody2D.new()
	_body.name = "Waende"
	var walls: Array[Rect2] = [
		Rect2(rect.position.x - WALL_THICKNESS, rect.position.y - WALL_THICKNESS,
			rect.size.x + 2.0 * WALL_THICKNESS, WALL_THICKNESS),
		Rect2(rect.position.x - WALL_THICKNESS, rect.end.y,
			rect.size.x + 2.0 * WALL_THICKNESS, WALL_THICKNESS),
		Rect2(rect.position.x - WALL_THICKNESS, rect.position.y, WALL_THICKNESS, rect.size.y),
		Rect2(rect.end.x, rect.position.y, WALL_THICKNESS, rect.size.y),
	]
	walls.append_array(blocks)
	for r in walls:
		var shape := RectangleShape2D.new()
		shape.size = r.size
		var collision := CollisionShape2D.new()
		collision.shape = shape
		collision.position = r.get_center()
		_body.add_child(collision)
	add_child(_body)


func _draw() -> void:
	# Wand als Rahmen, darin glattes Eis mit leichten Linien
	draw_rect(rect.grow(WALL_THICKNESS * 0.5), WALL_COLOR)
	draw_rect(rect, FLOOR_COLOR)
	var step := 120.0
	var x := rect.position.x + step
	while x < rect.end.x:
		draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), FLOOR_LINE, 1.0)
		x += step
	var y := rect.position.y + step
	while y < rect.end.y:
		draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), FLOOR_LINE, 1.0)
		y += step
	for b in blocks:
		draw_rect(b, BLOCK_COLOR)
		draw_rect(b, BLOCK_EDGE, false, 4.0)
		# Glanzlicht oben links
		draw_line(b.position + Vector2(6, 6), b.position + Vector2(b.size.x * 0.5, 6), Color(1, 1, 1, 0.8), 3.0)
