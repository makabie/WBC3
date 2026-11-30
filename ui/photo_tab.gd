class_name PhotoTab
extends VBoxContainer
## Reiter „Foto“ auf der Seite „Mein Walross“: ein PNG/JPG auswählen, rund
## zuschneiden (verschieben, zoomen, drehen) und als Gesicht tragen.
##
## Gespeichert wird erst mit „Übernehmen“ – dann sofort auf der Platte und
## 0,5 s später an die Mitspieler. „Foto entfernen“ stellt das gezeichnete
## Gesicht wieder her.

const FILTERS := ["*.png, *.jpg, *.jpeg ; Bilder (PNG, JPG)"]

var _cropper: PhotoCropper
var _zoom_slider: HSlider
var _rotate_button: Button
var _apply_button: Button
var _remove_button: Button
var _info_label: Label
var _dialog: FileDialog


func _ready() -> void:
	name = "Foto"
	add_theme_constant_override("separation", 8)

	var intro := Label.new()
	intro.text = "Dein Gesicht auf dem Walross: Bild wählen, Ausschnitt verschieben (ziehen) und zoomen (Mausrad)."
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(intro)

	var choose := Button.new()
	choose.text = "Bild auswählen …"
	choose.pressed.connect(_open_dialog)
	add_child(choose)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	add_child(row)
	_cropper = PhotoCropper.new()
	_cropper.crop_changed.connect(_on_crop_changed)
	row.add_child(_cropper)

	var controls := VBoxContainer.new()
	controls.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	controls.add_theme_constant_override("separation", 8)
	row.add_child(controls)
	var zoom_label := Label.new()
	zoom_label.text = "Zoom:"
	controls.add_child(zoom_label)
	_zoom_slider = HSlider.new()
	_zoom_slider.min_value = 1.0
	_zoom_slider.max_value = FacePhoto.MAX_ZOOM
	_zoom_slider.step = 0.01
	_zoom_slider.exp_edit = true
	_zoom_slider.custom_minimum_size.x = 120
	_zoom_slider.value_changed.connect(func(value): _cropper.set_zoom(value))
	controls.add_child(_zoom_slider)
	_rotate_button = Button.new()
	_rotate_button.text = "Drehen (90°)"
	_rotate_button.tooltip_text = "Handyfotos kommen manchmal quer an – dann einfach drehen."
	_rotate_button.pressed.connect(func(): _cropper.rotate_clockwise())
	controls.add_child(_rotate_button)
	_apply_button = Button.new()
	_apply_button.text = "Übernehmen"
	_apply_button.pressed.connect(_apply)
	controls.add_child(_apply_button)
	_remove_button = Button.new()
	_remove_button.text = "Foto entfernen"
	_remove_button.tooltip_text = "Zurück zum gezeichneten Gesicht."
	_remove_button.pressed.connect(_remove)
	controls.add_child(_remove_button)

	_info_label = Label.new()
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_label.add_theme_color_override("font_color", Color(1, 0.85, 0.4))
	add_child(_info_label)

	var hint := Label.new()
	hint.text = "Nur deine Mitspieler sehen das Foto, und nur bis die Sitzung endet. Ortsangaben und andere Daten im Bild werden nicht mitgeschickt."
	hint.add_theme_color_override("font_color", Color(0.7, 0.85, 1))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(hint)

	_dialog = FileDialog.new()
	_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_dialog.use_native_dialog = true
	_dialog.filters = PackedStringArray(FILTERS)
	_dialog.title = "Foto auswählen"
	_dialog.file_selected.connect(load_file)
	add_child(_dialog)

	# Gespeichertes Foto zum Weiterbearbeiten anzeigen
	var own := FacePhoto.decode(Extras.get_own("foto"))
	if own:
		_cropper.set_image(own)
	_update()


func _open_dialog() -> void:
	_dialog.popup_centered_ratio(0.7)


## Bilddatei laden (Format nach den ersten Bytes, höchstens 20 MB).
## Gibt false zurück, wenn das Bild abgelehnt wurde.
func load_file(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		_info_label.text = "Die Datei konnte nicht geöffnet werden."
		return false
	if file.get_length() > FacePhoto.MAX_SOURCE_BYTES:
		_info_label.text = FacePhoto.ERROR_TOO_BIG
		return false
	var result := FacePhoto.load_source(file.get_buffer(file.get_length()))
	if result["image"] == null:
		_info_label.text = result["error"]
		return false
	_cropper.set_image(result["image"])
	_info_label.text = "Ausschnitt wählen, dann „Übernehmen“."
	_update()
	return true


func _apply() -> void:
	var bytes := FacePhoto.encode(_cropper.get_cropped())
	if bytes.is_empty() or not Extras.set_own("foto", bytes, Extras.SEND_DELAY):
		_info_label.text = "Das Foto konnte nicht übernommen werden."
		return
	_info_label.text = "Übernommen! Deine Mitspieler sehen dein Gesicht gleich auf deinem Walross."
	_update()


func _remove() -> void:
	Extras.clear_own("foto", Extras.SEND_DELAY)
	_cropper.set_image(null)
	_info_label.text = "Foto entfernt – dein Walross hat wieder sein gezeichnetes Gesicht."
	_update()


func _on_crop_changed() -> void:
	_zoom_slider.set_value_no_signal(_cropper.zoom)


func _update() -> void:
	var has_image := _cropper.has_image()
	_zoom_slider.editable = has_image
	_rotate_button.disabled = not has_image
	_apply_button.disabled = not has_image
	_remove_button.disabled = Extras.get_own("foto").is_empty() and not has_image
