extends Node2D
## Anzeige über der Arena (z_index 5): Lebensbalken unter den Walrossen,
## der Frostring und das Fadenkreuz des eigenen Walrosses.
## Liest nur den Zustand der Arena – läuft auf allen PCs gleich.

const BAR_SIZE := Vector2(54, 7)
const BAR_OFFSET := Vector2(0, 38)
const FROST_COLOR := Color(0.75, 0.9, 1.0)

@onready var arena: Node = get_parent()


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if arena == null or arena.herd == null:
		return
	_draw_frost()
	var max_health: float = arena.max_health()
	for w: Walrus in arena.herd.get_alive_walruses():
		var health: float = arena.health.get(w.peer_id, max_health)
		var origin := w.position + BAR_OFFSET - BAR_SIZE / 2.0
		draw_rect(Rect2(origin - Vector2(1, 1), BAR_SIZE + Vector2(2, 2)), Color(0, 0, 0, 0.7))
		var part := clampf(health / maxf(max_health, 1.0), 0.0, 1.0)
		var col := Color(0.35, 0.9, 0.4).lerp(Color(1.0, 0.25, 0.2), 1.0 - part)
		draw_rect(Rect2(origin, Vector2(BAR_SIZE.x * part, BAR_SIZE.y)), col)
	_draw_crosshair()


## Frostring: außerhalb des sicheren Kreises liegt ein bläulicher Schleier.
func _draw_frost() -> void:
	var radius: float = arena.frost_radius
	var outer: float = arena.map.circumradius() + 40.0
	if radius >= outer:
		return
	var t := Time.get_ticks_msec() / 1000.0
	var width := outer - radius
	draw_arc(Vector2.ZERO, radius + width / 2.0, 0.0, TAU, 96, Color(FROST_COLOR, 0.35), width)
	draw_arc(Vector2.ZERO, maxf(radius, 1.0), 0.0, TAU, 96,
		Color(FROST_COLOR, 0.7 + 0.3 * sin(t * 6.0)), 5.0, true)


## Fadenkreuz am Mauszeiger, solange das eigene Walross lebt.
func _draw_crosshair() -> void:
	var me: Walrus = arena.herd.get_walrus(Network.my_id())
	if me == null or not me.alive:
		return
	var p: Vector2 = arena.map.clamp_point(get_global_mouse_position())
	var col := Color(me.color, 0.9)
	draw_arc(p, 12.0, 0.0, TAU, 24, col, 2.0, true)
	for dir in [Vector2.RIGHT, Vector2.LEFT, Vector2.UP, Vector2.DOWN]:
		draw_line(p + dir * 6.0, p + dir * 18.0, col, 2.0)
