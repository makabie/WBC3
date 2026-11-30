extends SceneTree
## Bildvergleich: Sieht das Walross ohne Skin genauso aus wie vor dem Umbau
## auf WalrusPainter? Braucht ein Fenster (nicht --headless):
##   Godot_console.exe --path . -s res://tests/test_walross_bild.gd
##
## Die alte Zeichnung (walrus_visual.gd vor den Extras) steht unten als
## Referenz. Beide werden für mehrere Posen gerendert und pixelweise
## verglichen. Zusätzlich landet ein Bild mit allem Zubehör unter
## user://test_walross_zubehoer.png und eins mit Foto unter
## user://test_walross_foto.png – zum Anschauen.

const SIZE := Vector2i(160, 160)
const COLOR := Color("4363d8")
## [Blickrichtung, Zustands-Bits]
const POSES := [
	[0.0, 1], [1.2, 1], [-2.5, 1 | 2], [0.7, 1 | 4], [3.0, 1 | 8 | 512], [0.3, 1 | 16],
]

var _fails := 0
## Erst nach den Autoloads laden (Walrus nutzt Network)
var _painter: GDScript
var _look_script: GDScript


func _initialize() -> void:
	await process_frame
	if DisplayServer.get_name() == "headless":
		print("Dieser Test braucht ein Fenster (ohne --headless starten).")
		quit(2)
		return
	_painter = load("res://core/walrus/walrus_painter.gd")
	_look_script = load("res://core/walrus/walrus_look.gd")
	for pose in POSES:
		var old := await _render(LegacyDrawing.new(), pose)
		var new := await _render(_painter_drawing(), pose)
		var diff := _count_diff(old, new)
		_check(diff == 0, "Pose %s: %d abweichende Pixel" % [pose, diff])
	# Zubehör: muss sich vom Standard unterscheiden
	var plain := await _render(_painter_drawing(), [0.6, 1])
	var dressed_node := _painter_drawing()
	dressed_node.look = _look_script.from_dict({"hut": "krone", "brille": "sonnenbrille", "schnurrbart": "kaiser"})
	var dressed := await _render(dressed_node, [0.6, 1])
	_check(_count_diff(plain, dressed) > 50, "Zubehör ist zu sehen")
	dressed.save_png("user://test_walross_zubehoer.png")
	await _test_photo(plain)
	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


## Foto als Gesicht: oben rot, unten blau – so sieht man, ob es aufrecht bleibt.
func _test_photo(plain: Image) -> void:
	var image := Image.create_empty(256, 256, false, Image.FORMAT_RGBA8)
	image.fill_rect(Rect2i(0, 0, 256, 128), Color.RED)
	image.fill_rect(Rect2i(0, 128, 256, 128), Color.BLUE)
	image.generate_mipmaps()
	var texture := ImageTexture.create_from_image(image)
	var mid := Vector2(SIZE) / 2
	for facing in [0.0, PI / 2, -2.5]:
		var node := _painter_drawing()
		node.look.photo = texture
		var shot := await _render(node, [facing, 1])
		var center := mid + Vector2(_painter.PHOTO_OFFSET, 0).rotated(facing)
		var top := shot.get_pixelv(Vector2i(center + Vector2(0, -12)))
		var bottom := shot.get_pixelv(Vector2i(center + Vector2(0, 12)))
		_check(top.r > 0.8 and top.b < 0.3 and bottom.b > 0.8 and bottom.r < 0.3,
			"Blickrichtung %.1f: Foto sitzt in Blickrichtung und bleibt aufrecht" % facing)
		var ring := shot.get_pixelv(Vector2i(center + Vector2(0, -(_painter.PHOTO_RADIUS + 1))))
		_check(absf(ring.r - COLOR.r) < 0.1 and absf(ring.g - COLOR.g) < 0.1 and absf(ring.b - COLOR.b) < 0.1,
			"Blickrichtung %.1f: Ring in Spielerfarbe" % facing)
		if facing == 0.0:
			_check(_count_diff(plain, shot) > 500, "Foto ersetzt das gezeichnete Gesicht")
			var tusk := shot.get_pixelv(Vector2i(mid + Vector2(_painter.PHOTO_OFFSET + _painter.PHOTO_RADIUS + 6, -4)))
			_check(tusk.r > 0.9 and tusk.g > 0.9 and tusk.b > 0.8, "Stoßzähne ragen aus dem Fotorand")
			shot.save_png("user://test_walross_foto.png")


func _painter_drawing() -> PainterDrawing:
	var drawing := PainterDrawing.new()
	drawing.painter = _painter
	drawing.look = _look_script.new()
	return drawing


func _render(drawing: Node2D, pose: Array) -> Image:
	var viewport := SubViewport.new()
	viewport.size = SIZE
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(viewport)
	drawing.position = Vector2(SIZE) / 2
	drawing.set("facing", pose[0])
	drawing.set("flags", pose[1])
	viewport.add_child(drawing)
	await process_frame
	await process_frame
	await RenderingServer.frame_post_draw
	var image := viewport.get_texture().get_image()
	viewport.queue_free()
	return image


func _count_diff(a: Image, b: Image) -> int:
	var count := 0
	for y in a.get_height():
		for x in a.get_width():
			if not a.get_pixel(x, y).is_equal_approx(b.get_pixel(x, y)):
				count += 1
	return count


func _check(condition: bool, text: String) -> void:
	print(("  ✓ " if condition else "  ✗ ") + text)
	if not condition:
		_fails += 1


class PainterDrawing extends Node2D:
	var facing := 0.0
	var flags := 1
	var painter: GDScript
	var look: RefCounted

	func _draw() -> void:
		painter.draw_walrus(self, Transform2D.IDENTITY, COLOR, facing, flags, 1.0, look)


## Unveränderte Kopie der alten Zeichnung (nur Zeit fest auf 1,0 s).
class LegacyDrawing extends Node2D:
	const BODY_RADIUS := 26.0
	var facing := 0.0
	var flags := 1

	func _draw() -> void:
		var f := flags
		var col := COLOR
		var dark := col.darkened(0.45)
		var t := 1.0
		if f & 4: # FLAG_ANCHOR
			draw_arc(Vector2.ZERO, BODY_RADIUS + 10, 0, TAU, 32, Color(0.6, 0.65, 0.7, 0.9), 4.0)
		draw_set_transform(Vector2.ZERO, facing)
		if f & 16: # FLAG_SLIP
			draw_set_transform(Vector2.ZERO, facing + t * 18.0)
		if f & 2: # FLAG_SPRINT
			for i in 3:
				var y := (i - 1) * 12.0
				draw_line(Vector2(-BODY_RADIUS - 8, y), Vector2(-BODY_RADIUS - 34, y), Color(0.35, 0.5, 0.7, 0.8), 3.0)
		_draw_ellipse(Vector2(-4, 0), Vector2(BODY_RADIUS + 4, BODY_RADIUS - 2), dark)
		_draw_ellipse(Vector2(-4, 0), Vector2(BODY_RADIUS + 1, BODY_RADIUS - 5), col)
		draw_circle(Vector2(18, 0), 15.0, col.lightened(0.15))
		draw_circle(Vector2(27, -5), 6.0, Color(0.85, 0.75, 0.65))
		draw_circle(Vector2(27, 5), 6.0, Color(0.85, 0.75, 0.65))
		draw_circle(Vector2(16, -8), 3.0, Color.BLACK)
		draw_circle(Vector2(16, 8), 3.0, Color.BLACK)
		var tusk_len := 30.0 if f & 512 else 16.0
		var tusk_col := Color(0.97, 0.95, 0.88)
		draw_line(Vector2(28, -5), Vector2(28 + tusk_len, -3), tusk_col, 4.0)
		draw_line(Vector2(28, 5), Vector2(28 + tusk_len, 3), tusk_col, 4.0)
		if f & 8: # FLAG_ROAR
			draw_circle(Vector2(33, 0), 5.0, Color(0.4, 0, 0))
		draw_set_transform(Vector2.ZERO, 0.0)
		if f & 16: # FLAG_SLIP
			for i in 3:
				var a := t * 6.0 + i * TAU / 3.0
				draw_circle(Vector2.from_angle(a) * 22.0 + Vector2(0, -30), 3.5, Color.YELLOW)

	func _draw_ellipse(center: Vector2, radii: Vector2, col: Color) -> void:
		var points := PackedVector2Array()
		for i in 24:
			var a := i * TAU / 24.0
			points.append(center + Vector2(cos(a) * radii.x, sin(a) * radii.y))
		draw_colored_polygon(points, col)
