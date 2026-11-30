class_name WalrusPainter
## Zeichnet ein Walross – nur aus Formen. Match (WalrusVisual) und Vorschau
## auf der Seite „Mein Walross“ verwenden denselben Code.
##
## Ohne Skin (WalrusLook ist Standard) sieht das Walross genauso aus wie vor
## den Extras. Mit Foto ersetzt ein rundes Foto den gezeichneten Kopf. Zubehör (Hut, Brille, Schnurrbart) wird in Gesichts-Koordinaten
## gezeichnet: Ursprung = Kopfmitte, +y = Blickrichtung, Augen bei (±8, -2).

const BODY_RADIUS := 26.0
## Kopfmitte in Blickrichtungs-Koordinaten (Walross schaut nach +x).
const HEAD_CENTER := Vector2(18, 0)

## Foto als Gesicht: Radius (gezeichneter Kopf: 15) und Versatz der Mitte in
## Blickrichtung. Größer als der Kopf, damit man bei 12 Spielern (Kamera-Zoom
## rund 0,52) noch etwas erkennt.
const PHOTO_RADIUS := 22.0
const PHOTO_OFFSET := 8.0
## Radius des gezeichneten Kopfes (Zubehör wird darauf bezogen)
const HEAD_RADIUS := 15.0
const PHOTO_RING_WIDTH := 3.0

const _SNOUT_COLOR := Color(0.85, 0.75, 0.65)
const _TUSK_COLOR := Color(0.97, 0.95, 0.88)
const _BLACK := Color.BLACK
const _MOUTH_COLOR := Color(0.4, 0, 0)


## Ganzes Walross zeichnen.
## base: Verschiebung/Skalierung des Ganzen (Match: keine; Vorschau: Mitte + Zoom)
## t: Zeit in Sekunden (für Ausrutschen-Animation)
static func draw_walrus(ci: CanvasItem, base: Transform2D, col: Color, facing: float, flags: int,
		t: float, look: WalrusLook) -> void:
	var dark := col.darkened(0.45)
	ci.draw_set_transform_matrix(base)

	# Anker: grauer Ring auf dem Eis
	if flags & Walrus.FLAG_ANCHOR:
		ci.draw_arc(Vector2.ZERO, BODY_RADIUS + 10, 0, TAU, 32, Color(0.6, 0.65, 0.7, 0.9), 4.0)

	# Ab hier alles in Blickrichtung gedreht
	var rot := facing
	if flags & Walrus.FLAG_SLIP:
		rot = facing + t * 18.0
	ci.draw_set_transform_matrix(base * Transform2D(rot, Vector2.ZERO))

	# Sprint: Speedlines hinter dem Walross
	if flags & Walrus.FLAG_SPRINT:
		for i in 3:
			var y := (i - 1) * 12.0
			ci.draw_line(Vector2(-BODY_RADIUS - 8, y), Vector2(-BODY_RADIUS - 34, y), Color(0.35, 0.5, 0.7, 0.8), 3.0)

	# Körper (etwas länglich)
	draw_ellipse(ci, Vector2(-4, 0), Vector2(BODY_RADIUS + 4, BODY_RADIUS - 2), dark)
	draw_ellipse(ci, Vector2(-4, 0), Vector2(BODY_RADIUS + 1, BODY_RADIUS - 5), col)

	if look != null and look.photo != null:
		_draw_photo_face(ci, base, col, rot, flags, t, look)
		ci.draw_set_transform_matrix(base)
	else:
		# Gezeichnetes Gesicht: Kopf, Schnauze und Augen
		ci.draw_circle(HEAD_CENTER, 15.0, col.lightened(0.15))
		ci.draw_circle(Vector2(27, -5), 6.0, _SNOUT_COLOR)
		ci.draw_circle(Vector2(27, 5), 6.0, _SNOUT_COLOR)
		ci.draw_circle(Vector2(16, -8), 3.0, _BLACK)
		ci.draw_circle(Vector2(16, 8), 3.0, _BLACK)

		# Stoßzähne (beim Hieb länger), beim Brüllen offenes Maul
		_draw_tusks(ci, 28.0, flags)
		if flags & Walrus.FLAG_ROAR:
			ci.draw_circle(Vector2(33, 0), 5.0, _MOUTH_COLOR)

		# Zubehör in Gesichts-Koordinaten
		if look != null and not look.is_default():
			var face := Transform2D(rot - PI / 2, HEAD_CENTER.rotated(rot))
			ci.draw_set_transform_matrix(base * face)
			draw_accessories(ci, look, col)

	ci.draw_set_transform_matrix(base)

	# Ausrutschen: kreisende Sternchen
	if flags & Walrus.FLAG_SLIP:
		for i in 3:
			var a := t * 6.0 + i * TAU / 3.0
			ci.draw_circle(Vector2.from_angle(a) * 22.0 + Vector2(0, -30), 3.5, Color.YELLOW)

	ci.draw_set_transform_matrix(Transform2D.IDENTITY)


## Stoßzähne ab x = `start` (Blickrichtungs-Koordinaten), beim Hieb länger.
static func _draw_tusks(ci: CanvasItem, start: float, flags: int) -> void:
	var tusk_len := 30.0 if flags & Walrus.FLAG_TUSK else 16.0
	ci.draw_line(Vector2(start, -5), Vector2(start + tusk_len, -3), _TUSK_COLOR, 4.0)
	ci.draw_line(Vector2(start, 5), Vector2(start + tusk_len, 3), _TUSK_COLOR, 4.0)


## Foto als Gesicht: rund, leicht in Blickrichtung versetzt, bleibt aufrecht
## (dreht sich nur beim Ausrutschen mit). Ring in Spielerfarbe, Stoßzähne ab
## dem Fotorand, Zubehör passend vergrößert darüber.
## Erwartet die Blickrichtungs-Transformation (base * Drehung um `rot`).
static func _draw_photo_face(ci: CanvasItem, base: Transform2D, col: Color, rot: float,
		flags: int, t: float, look: WalrusLook) -> void:
	# Stoßzähne zuerst: Sie ragen unter dem Foto hervor, Hiebe bleiben sichtbar.
	var edge := PHOTO_OFFSET + PHOTO_RADIUS
	_draw_tusks(ci, edge - 4.0, flags)
	var center := Vector2(PHOTO_OFFSET, 0).rotated(rot)
	var upright := t * 18.0 if flags & Walrus.FLAG_SLIP else 0.0
	ci.draw_set_transform_matrix(base * Transform2D(upright, center))
	var points := PackedVector2Array()
	var uvs := PackedVector2Array()
	for i in 32:
		var dir := Vector2.from_angle(i * TAU / 32.0)
		points.append(dir * PHOTO_RADIUS)
		uvs.append(dir * 0.5 + Vector2(0.5, 0.5))
	ci.draw_colored_polygon(points, Color.WHITE, uvs, look.photo)
	ci.draw_arc(Vector2.ZERO, PHOTO_RADIUS + PHOTO_RING_WIDTH / 2.0 - 0.5, 0, TAU, 40, col, PHOTO_RING_WIDTH, true)
	# Brüllen: offenes Maul am Fotorand in Blickrichtung
	if flags & Walrus.FLAG_ROAR:
		ci.draw_set_transform_matrix(base * Transform2D(rot, Vector2.ZERO))
		ci.draw_circle(Vector2(edge + 3, 0), 5.0, _MOUTH_COLOR)
	# Zubehör: Gesichts-Koordinaten (+y = nach unten im Foto), auf das Foto skaliert
	if look.hat != "" or look.glasses != "" or look.mustache != "":
		var zoom := PHOTO_RADIUS / HEAD_RADIUS
		ci.draw_set_transform_matrix(base * Transform2D(upright, Vector2(zoom, zoom), 0.0, center))
		draw_accessories(ci, look, col)


## Hut, Brille und Schnurrbart. Erwartet, dass die Gesichts-Transformation
## schon gesetzt ist (Kopfmitte = Ursprung, +y = Blickrichtung).
static func draw_accessories(ci: CanvasItem, look: WalrusLook, col: Color) -> void:
	_draw_mustache(ci, look.mustache)
	_draw_glasses(ci, look.glasses)
	_draw_hat(ci, look.hat, col)


static func _draw_mustache(ci: CanvasItem, kind: String) -> void:
	# Sitzt auf der Schnauze (Schnauzenmitte bei y = 9) und ragt seitlich heraus.
	var brown := Color(0.25, 0.15, 0.08)
	match kind:
		"kaiser":
			# Zwei Bögen nach außen, Enden nach oben gezwirbelt
			for side in [-1.0, 1.0]:
				ci.draw_polyline(PackedVector2Array([
					Vector2(side * 2, 10), Vector2(side * 8, 11), Vector2(side * 14, 10),
					Vector2(side * 18, 7), Vector2(side * 19, 3), Vector2(side * 17, 1)]), brown, 3.0, true)
		"buschig":
			var points := PackedVector2Array()
			for i in 13:
				var a := PI * i / 12.0
				points.append(Vector2(cos(a) * 15.0, 9.0 + sin(a) * 4.0))
			for i in 13:
				var a := PI - PI * i / 12.0
				points.append(Vector2(cos(a) * 13.0, 8.0 - sin(a) * 2.5))
			ci.draw_colored_polygon(points, brown)
		"duenn":
			for side in [-1.0, 1.0]:
				ci.draw_polyline(PackedVector2Array([
					Vector2(side * 2, 10), Vector2(side * 10, 10.5), Vector2(side * 16, 12)]), brown, 1.5, true)


static func _draw_glasses(ci: CanvasItem, kind: String) -> void:
	var eye_l := Vector2(-8, -2)
	var eye_r := Vector2(8, -2)
	match kind:
		"sonnenbrille":
			ci.draw_line(eye_l, eye_r, _BLACK, 2.0)
			for eye in [eye_l, eye_r]:
				draw_ellipse(ci, eye, Vector2(5.5, 4.5), Color(0.05, 0.05, 0.08))
				ci.draw_circle(eye + Vector2(-1.5, -1.5), 1.2, Color(1, 1, 1, 0.6))
		"nerdbrille":
			ci.draw_line(eye_l + Vector2(5, 0), eye_r - Vector2(5, 0), _BLACK, 2.0)
			for eye in [eye_l, eye_r]:
				var rect := Rect2(eye - Vector2(5, 4), Vector2(10, 8))
				ci.draw_rect(rect, Color(0.85, 0.95, 1.0, 0.45))
				ci.draw_rect(rect, _BLACK, false, 2.0)
		"monokel":
			ci.draw_circle(eye_r, 5.0, Color(0.85, 0.95, 1.0, 0.35))
			ci.draw_arc(eye_r, 5.0, 0, TAU, 20, Color(0.85, 0.7, 0.2), 1.5, true)
			var chain := PackedVector2Array([eye_r + Vector2(4, 3), Vector2(15, 6), Vector2(14, 12)])
			ci.draw_polyline(chain, Color(0.85, 0.7, 0.2), 1.0, true)


static func _draw_hat(ci: CanvasItem, kind: String, col: Color) -> void:
	# Hüte sitzen hinten auf dem Kopf, damit Augen und Brille sichtbar bleiben.
	var top := Vector2(0, -13)
	match kind:
		"zylinder":
			ci.draw_circle(top, 12.0, Color(0.08, 0.08, 0.1))
			ci.draw_arc(top, 8.5, 0, TAU, 24, Color(0.6, 0.1, 0.1), 2.5)
			ci.draw_circle(top, 7.5, Color(0.16, 0.16, 0.2))
		"wikingerhelm":
			var horn := Color(0.95, 0.92, 0.8)
			for side in [-1.0, 1.0]:
				ci.draw_colored_polygon(PackedVector2Array([
					top + Vector2(side * 9, -4), top + Vector2(side * 9, 3),
					top + Vector2(side * 22, -10)]), horn)
			ci.draw_circle(top, 11.0, Color(0.55, 0.58, 0.62))
			ci.draw_line(top + Vector2(0, -11), top + Vector2(0, 11), Color(0.4, 0.42, 0.46), 3.0)
			ci.draw_arc(top, 11.0, 0, TAU, 24, Color(0.35, 0.37, 0.4), 1.5)
		"krone":
			var gold := Color(1.0, 0.8, 0.15)
			var points := PackedVector2Array()
			for i in 10:
				var r := 12.0 if i % 2 == 0 else 7.5
				points.append(top + Vector2.from_angle(i * TAU / 10.0 - PI / 2) * r)
			ci.draw_colored_polygon(points, gold)
			ci.draw_circle(top, 4.0, Color(0.85, 0.1, 0.2))
		"pudelmuetze":
			var wool := col.inverted().lerp(Color.WHITE, 0.2)
			ci.draw_circle(top, 11.5, wool)
			ci.draw_arc(top, 7.0, 0, TAU, 20, wool.darkened(0.3), 2.5)
			ci.draw_circle(top, 5.0, Color(0.97, 0.97, 0.97))


static func draw_ellipse(ci: CanvasItem, center: Vector2, radii: Vector2, col: Color) -> void:
	var points := PackedVector2Array()
	for i in 24:
		var a := i * TAU / 24.0
		points.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
	ci.draw_colored_polygon(points, col)
