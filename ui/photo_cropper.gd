class_name PhotoCropper
extends Control
## Kreis-Ausschnitt eines Bildes wählen (Reiter „Foto“): ziehen zum
## Verschieben, Mausrad (oder Regler im Reiter) zum Zoomen, 90°-Drehen per
## Knopf. Der Ausschnitt bleibt immer im Bild.
##
## Die Rechnerei (Ausschnitt, Begrenzung, Drehen) steckt in FacePhoto, hier
## nur Anzeige und Eingabe.

## Ausschnitt hat sich verändert (verschoben, gezoomt, gedreht oder neues Bild).
signal crop_changed

const VIEW_SIZE := 220.0
const WHEEL_STEP := 1.1
const SHADE := Color(0.05, 0.08, 0.12, 0.7)

var image: Image = null
var zoom := 1.0
## Mitte des Ausschnitts in Bildpixeln
var center := Vector2.ZERO

var _texture: ImageTexture = null
var _dragging := false


func _ready() -> void:
	custom_minimum_size = Vector2(VIEW_SIZE, VIEW_SIZE)
	clip_contents = true
	mouse_default_cursor_shape = Control.CURSOR_MOVE
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


## Neues Bild: ganz herausgezoomt, Ausschnitt in der Mitte.
func set_image(new_image: Image) -> void:
	image = new_image
	zoom = 1.0
	center = Vector2(image.get_size()) / 2.0 if image else Vector2.ZERO
	_update_texture()
	_changed()


func has_image() -> bool:
	return image != null


func set_zoom(value: float) -> void:
	zoom = clampf(value, 1.0, FacePhoto.MAX_ZOOM)
	_changed()


## 90° im Uhrzeigersinn drehen – der Ausschnitt dreht mit.
func rotate_clockwise() -> void:
	if image == null:
		return
	center = FacePhoto.rotate_center_clockwise(image.get_size(), center)
	image = FacePhoto.rotate_clockwise(image)
	_update_texture()
	_changed()


## Fertiger Ausschnitt (256×256, RGB) oder null ohne Bild.
func get_cropped() -> Image:
	return FacePhoto.crop(image, zoom, center) if image else null


func _gui_input(event: InputEvent) -> void:
	if image == null:
		return
	if event is InputEventMouseButton:
		var button := event as InputEventMouseButton
		match button.button_index:
			MOUSE_BUTTON_LEFT:
				_dragging = button.pressed
				accept_event()
			MOUSE_BUTTON_WHEEL_UP:
				if button.pressed:
					set_zoom(zoom * WHEEL_STEP)
				accept_event()
			MOUSE_BUTTON_WHEEL_DOWN:
				if button.pressed:
					set_zoom(zoom / WHEEL_STEP)
				accept_event()
	elif event is InputEventMouseMotion and _dragging:
		# Bild folgt der Maus: Mitte wandert entgegen
		center -= (event as InputEventMouseMotion).relative / _view_scale()
		_changed()
		accept_event()


func _draw() -> void:
	var view_center := size / 2.0
	var radius := _view_side() / 2.0
	draw_rect(Rect2(Vector2.ZERO, size), Color(0.12, 0.16, 0.22))
	if image == null:
		draw_circle(view_center, radius, Color(0.2, 0.26, 0.34))
		var font := get_theme_default_font()
		var text := "Noch kein Foto"
		var width := font.get_string_size(text).x
		draw_string(font, view_center + Vector2(-width / 2.0, 6), text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			16, Color(0.7, 0.8, 0.9))
		return
	var view_scale := _view_scale()
	draw_texture_rect(_texture, Rect2(view_center - center * view_scale, Vector2(image.get_size()) * view_scale),
		false)
	# Alles außerhalb des Kreises abdunkeln: ein sehr breiter Ring um den Kreis
	var cover := size.length()
	draw_arc(view_center, radius + cover / 2.0, 0, TAU, 64, SHADE, cover)
	draw_arc(view_center, radius, 0, TAU, 64, Color.WHITE, 2.0, true)


## Kantenlänge (Pixel auf dem Bildschirm), auf die der Ausschnitt gezeigt wird.
func _view_side() -> float:
	return minf(size.x, size.y) - 8.0


## Bildschirm-Pixel je Bildpixel.
func _view_scale() -> float:
	return _view_side() / FacePhoto.crop_side(image.get_size(), zoom)


func _changed() -> void:
	if image:
		center = FacePhoto.clamp_center(image.get_size(), zoom, center)
	queue_redraw()
	crop_changed.emit()


func _update_texture() -> void:
	if image == null:
		_texture = null
		return
	var display := image.duplicate() as Image
	display.generate_mipmaps()
	_texture = ImageTexture.create_from_image(display)
