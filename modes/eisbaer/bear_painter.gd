class_name BearPainter
## Zeichnet den Eisbären – nur aus Formen. Aussehen gehört weiter dem
## Spieler: Hut, Brille und Schnurrbart kommen aus WalrusPainter, ein Foto
## ersetzt auch hier den Kopf; der Ring um den Körper trägt die Spielerfarbe.

## Der Bär wird so viel größer gezeichnet (der Kollisionskreis bleibt 26 px).
const SCALE := 1.35
const FUR := Color(0.97, 0.97, 1.0)
const FUR_SHADE := Color(0.72, 0.78, 0.86)
const _MOUTH_COLOR := Color(0.4, 0, 0)


## Als Callable für Walrus.painter: func(ci: CanvasItem, w: Walrus).
static func draw_bear(ci: CanvasItem, w: Walrus) -> void:
	var look: WalrusLook = Extras.get_look(w.peer_id)
	var t := Time.get_ticks_msec() / 1000.0
	paint(ci, w.color, w.facing, w.flags, t, look)


static func paint(ci: CanvasItem, col: Color, facing: float, flags: int, t: float, look: WalrusLook) -> void:
	var s := Vector2(SCALE, SCALE)
	ci.draw_set_transform_matrix(Transform2D(0.0, s, 0.0, Vector2.ZERO))
	if flags & Walrus.FLAG_ANCHOR:
		ci.draw_arc(Vector2.ZERO, WalrusPainter.BODY_RADIUS + 10, 0, TAU, 32, Color(0.6, 0.65, 0.7, 0.9), 4.0)
	var rot := facing
	if flags & Walrus.FLAG_SLIP:
		rot = facing + t * 18.0
	ci.draw_set_transform_matrix(Transform2D(rot, s, 0.0, Vector2.ZERO))
	if flags & Walrus.FLAG_SPRINT:
		for i in 3:
			var y := (i - 1) * 12.0
			ci.draw_line(Vector2(-34, y), Vector2(-62, y), Color(0.35, 0.5, 0.7, 0.8), 3.0)
	# Tatzen, Körper, Ring in Spielerfarbe
	for side in [-1.0, 1.0]:
		ci.draw_circle(Vector2(12, side * 21), 7.0, FUR_SHADE)
		ci.draw_circle(Vector2(-18, side * 19), 7.0, FUR_SHADE)
	WalrusPainter.draw_ellipse(ci, Vector2(-4, 0), Vector2(30, 24), FUR_SHADE)
	WalrusPainter.draw_ellipse(ci, Vector2(-4, 0), Vector2(28, 22), FUR)
	ci.draw_arc(Vector2(-4, 0), 25.0, 0.0, TAU, 32, col, 4.0, true)
	# Ohren
	ci.draw_circle(Vector2(12, -13), 5.0, FUR_SHADE)
	ci.draw_circle(Vector2(12, 13), 5.0, FUR_SHADE)
	if look != null and look.photo != null:
		_draw_photo_head(ci, col, rot, flags, t, look)
	else:
		ci.draw_circle(WalrusPainter.HEAD_CENTER, 14.0, FUR)
		ci.draw_arc(WalrusPainter.HEAD_CENTER, 14.0, 0.0, TAU, 24, FUR_SHADE, 2.0, true)
		WalrusPainter.draw_ellipse(ci, Vector2(30, 0), Vector2(8, 6), FUR_SHADE)
		ci.draw_circle(Vector2(37, 0), 3.0, Color.BLACK)
		ci.draw_circle(Vector2(22, -6), 2.5, Color.BLACK)
		ci.draw_circle(Vector2(22, 6), 2.5, Color.BLACK)
		if flags & Walrus.FLAG_ROAR:
			ci.draw_circle(Vector2(34, 0), 5.0, _MOUTH_COLOR)
		if look != null and not look.is_default():
			var face := Transform2D(rot - PI / 2, s, 0.0, WalrusPainter.HEAD_CENTER.rotated(rot) * SCALE)
			ci.draw_set_transform_matrix(face)
			WalrusPainter.draw_accessories(ci, look, col)
	# Ausrutschen: kreisende Sternchen
	ci.draw_set_transform_matrix(Transform2D(0.0, s, 0.0, Vector2.ZERO))
	if flags & Walrus.FLAG_SLIP:
		for i in 3:
			var a := t * 6.0 + i * TAU / 3.0
			ci.draw_circle(Vector2.from_angle(a) * 22.0 + Vector2(0, -34), 3.5, Color.YELLOW)
	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


## Foto als Kopf: rund, bleibt aufrecht, Ring in Spielerfarbe, Zubehör darüber.
static func _draw_photo_head(ci: CanvasItem, col: Color, rot: float, flags: int, t: float, look: WalrusLook) -> void:
	var r := WalrusPainter.PHOTO_RADIUS
	var center := Vector2(WalrusPainter.PHOTO_OFFSET + 10.0, 0).rotated(rot) * SCALE
	var upright := t * 18.0 if flags & Walrus.FLAG_SLIP else 0.0
	var s := Vector2(SCALE, SCALE)
	ci.draw_set_transform_matrix(Transform2D(upright, s, 0.0, center))
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	for i in 32:
		var dir := Vector2.from_angle(i * TAU / 32.0)
		points.append(dir * r)
		uvs.append(dir * 0.5 + Vector2(0.5, 0.5))
	ci.draw_colored_polygon(points, Color.WHITE, uvs, look.photo)
	ci.draw_arc(Vector2.ZERO, r + 1.0, 0, TAU, 40, col, WalrusPainter.PHOTO_RING_WIDTH, true)
	if flags & Walrus.FLAG_ROAR:
		ci.draw_circle(Vector2(r + 2.0, 0), 5.0, _MOUTH_COLOR)
	if look.hat != "" or look.glasses != "" or look.mustache != "":
		var zoom := r / WalrusPainter.HEAD_RADIUS
		ci.draw_set_transform_matrix(Transform2D(upright, s * zoom, 0.0, center))
		WalrusPainter.draw_accessories(ci, look, col)
