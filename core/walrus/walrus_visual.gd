extends Node2D
## Platzhalter-Grafik eines Walrosses – nur aus Formen gezeichnet.
## Später kann man das durch Sprites/Skins ersetzen, ohne die Physik anzufassen.

const BODY_RADIUS := 26.0

@onready var walrus: Walrus = get_parent()


func _draw() -> void:
	if not walrus.alive:
		return
	var f := walrus.flags
	var col := walrus.color
	var dark := col.darkened(0.45)
	var t := Time.get_ticks_msec() / 1000.0

	# Anker: grauer Ring auf dem Eis
	if f & Walrus.FLAG_ANCHOR:
		draw_arc(Vector2.ZERO, BODY_RADIUS + 10, 0, TAU, 32, Color(0.6, 0.65, 0.7, 0.9), 4.0)

	# Ab hier alles in Blickrichtung gedreht
	draw_set_transform(Vector2.ZERO, walrus.facing)
	if f & Walrus.FLAG_SLIP:
		draw_set_transform(Vector2.ZERO, walrus.facing + t * 18.0)

	# Sprint: Speedlines hinter dem Walross
	if f & Walrus.FLAG_SPRINT:
		for i in 3:
			var y := (i - 1) * 12.0
			draw_line(Vector2(-BODY_RADIUS - 8, y), Vector2(-BODY_RADIUS - 34, y), Color(0.35, 0.5, 0.7, 0.8), 3.0)

	# Körper (etwas länglich) und Kopf
	_draw_ellipse(Vector2(-4, 0), Vector2(BODY_RADIUS + 4, BODY_RADIUS - 2), dark)
	_draw_ellipse(Vector2(-4, 0), Vector2(BODY_RADIUS + 1, BODY_RADIUS - 5), col)
	draw_circle(Vector2(18, 0), 15.0, col.lightened(0.15))
	# Schnauze und Augen
	draw_circle(Vector2(27, -5), 6.0, Color(0.85, 0.75, 0.65))
	draw_circle(Vector2(27, 5), 6.0, Color(0.85, 0.75, 0.65))
	draw_circle(Vector2(16, -8), 3.0, Color.BLACK)
	draw_circle(Vector2(16, 8), 3.0, Color.BLACK)

	# Stoßzähne (beim Hieb länger)
	var tusk_len := 30.0 if f & Walrus.FLAG_TUSK else 16.0
	var tusk_col := Color(0.97, 0.95, 0.88)
	draw_line(Vector2(28, -5), Vector2(28 + tusk_len, -3), tusk_col, 4.0)
	draw_line(Vector2(28, 5), Vector2(28 + tusk_len, 3), tusk_col, 4.0)

	# Brüllen: offenes Maul
	if f & Walrus.FLAG_ROAR:
		draw_circle(Vector2(33, 0), 5.0, Color(0.4, 0, 0))

	draw_set_transform(Vector2.ZERO, 0.0)

	# Ausrutschen: kreisende Sternchen
	if f & Walrus.FLAG_SLIP:
		for i in 3:
			var a := t * 6.0 + i * TAU / 3.0
			draw_circle(Vector2.from_angle(a) * 22.0 + Vector2(0, -30), 3.5, Color.YELLOW)


func _draw_ellipse(center: Vector2, radii: Vector2, col: Color) -> void:
	var points := PackedVector2Array()
	for i in 24:
		var a := i * TAU / 24.0
		points.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	draw_colored_polygon(points, col)
