class_name MicPanel
extends VBoxContainer
## Lobby-Bereich „Battle Cry & Mikrofon“:
## - Auslösen per Taste, Mikrofon oder beidem
## - Push-to-Roar an/aus
## - Mikrofon auswählen, Pegelanzeige
## - Brüll-Test (Kalibrierung) und Test-Anzeige, ob ein Schrei erkannt wird

## Der Brüll-Test ist gelungen.
signal calibration_succeeded

const MEASURE_TIME := 3.0
const METER_MIN_DB := -60.0

var _source_select: OptionButton
var _push_to_roar: CheckBox
var _device_select: OptionButton
var _meter: ProgressBar
var _meter_label: Label
var _calibrate_button: Button
var _info_label: Label
var _mic_rows: Array[Control] = []
var _calibrating := false
var _flash_time := 0.0


func _ready() -> void:
	add_theme_constant_override("separation", 6)
	add_child(HSeparator.new())
	var title := Label.new()
	title.text = "Battle Cry"
	add_child(title)

	# Quelle + Push-to-Roar
	var row := HBoxContainer.new()
	add_child(row)
	_add_label(row, "Auslösen per:")
	_source_select = OptionButton.new()
	for i in Mic.SOURCE_NAMES.size():
		_source_select.add_item(Mic.SOURCE_NAMES[i], i)
	_source_select.select(Mic.source)
	_source_select.item_selected.connect(func(index):
		Mic.set_source(index)
		_update())
	row.add_child(_source_select)
	_push_to_roar = CheckBox.new()
	_push_to_roar.text = "Push-to-Roar (E halten + brüllen)"
	_push_to_roar.tooltip_text = "Das Mikro zählt nur, solange du E hältst.\nGut, wenn deine Sitznachbarn laut sind."
	_push_to_roar.button_pressed = Mic.push_to_roar
	_push_to_roar.toggled.connect(func(on): Mic.set_push_to_roar(on))
	row.add_child(_push_to_roar)
	_mic_rows.append(_push_to_roar)

	# Mikrofon-Auswahl
	var device_row := HBoxContainer.new()
	add_child(device_row)
	_mic_rows.append(device_row)
	_add_label(device_row, "Mikrofon:")
	_device_select = OptionButton.new()
	_device_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_device_select.clip_text = true
	var devices := Mic.get_devices()
	for device in devices:
		_device_select.add_item(device)
		if device == Mic.get_device():
			_device_select.select(_device_select.item_count - 1)
	_device_select.item_selected.connect(func(index): Mic.set_device(_device_select.get_item_text(index)))
	device_row.add_child(_device_select)

	# Pegel
	var meter_row := HBoxContainer.new()
	add_child(meter_row)
	_mic_rows.append(meter_row)
	_meter = ProgressBar.new()
	_meter.min_value = METER_MIN_DB
	_meter.max_value = 0.0
	_meter.show_percentage = false
	_meter.custom_minimum_size = Vector2(220, 18)
	_meter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meter_row.add_child(_meter)
	_meter_label = _add_label(meter_row, "")
	_calibrate_button = Button.new()
	_calibrate_button.text = "Brüll-Test starten"
	_calibrate_button.pressed.connect(_run_calibration)
	meter_row.add_child(_calibrate_button)

	_info_label = Label.new()
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_label.add_theme_color_override("font_color", Color(1, 0.85, 0.4))
	add_child(_info_label)
	_mic_rows.append(_info_label)

	Mic.cry_detected.connect(_on_cry_detected)
	_update()


func _add_label(parent: Control, text: String) -> Label:
	var label := Label.new()
	label.text = text
	parent.add_child(label)
	return label


func _update() -> void:
	for row in _mic_rows:
		row.visible = Mic.uses_mic()
	if Mic.uses_mic() and not _calibrating:
		if Mic.get_devices().is_empty():
			_info_label.text = "Kein Mikrofon gefunden. Battle Cry geht trotzdem mit Taste E."
		elif not Mic.calibrated:
			_info_label.text = "Bitte einmal den Brüll-Test machen – sonst weiß das Spiel nicht, wie laut du brüllst."
		else:
			_info_label.text = "Brüll zum Testen! Erkannte Schreie werden hier angezeigt."


func _process(delta: float) -> void:
	if not Mic.uses_mic():
		return
	_meter.value = maxf(Mic.current_db, METER_MIN_DB)
	var col := Color(0.4, 0.8, 1.0)
	if Mic.calibrated and Mic.current_db >= Mic.threshold_db:
		col = Color(1, 0.4, 0.3)
	_meter.modulate = col
	if not _calibrating:
		_meter_label.text = "%4.0f dB" % Mic.current_db + \
			("   (Schwelle %.0f dB)" % Mic.threshold_db if Mic.calibrated else "")
	if _flash_time > 0.0:
		_flash_time -= delta
		if _flash_time <= 0.0:
			_update()


func _on_cry_detected(level: int, peak_db: float) -> void:
	if InputSync.active:
		return
	var names := ["", "Grunzen", "BRÜLLEN", "URSCHREI!!!"]
	_info_label.text = "Erkannt: %s (%.0f dB)" % [names[level], peak_db]
	_flash_time = 2.0


func _run_calibration() -> void:
	if _calibrating:
		return
	_calibrating = true
	_calibrate_button.disabled = true

	_info_label.text = "Gleich: 3 Sekunden ganz NORMAL sprechen, z. B. „Ich bin ein friedliches Walross.“"
	await get_tree().create_timer(2.0).timeout
	Mic.begin_measurement()
	await _countdown("Sprich jetzt normal …")
	var speak := Mic.end_measurement()

	_info_label.text = "Und jetzt: 3 Sekunden so LAUT BRÜLLEN, wie du dich traust!"
	await get_tree().create_timer(1.5).timeout
	Mic.begin_measurement()
	await _countdown("BRÜLLEN!!!")
	var roar := Mic.end_measurement()

	var error := Mic.apply_calibration(speak, roar)
	_calibrating = false
	_calibrate_button.disabled = false
	_calibrate_button.text = "Brüll-Test wiederholen"
	if error != "":
		_info_label.text = error
	else:
		_info_label.text = "Geschafft! Ab %.0f dB wird gegrunzt, ab %.0f dB gebrüllt, ab %.0f dB kommt der URSCHREI." \
			% [Mic.threshold_db, Mic.level2_db, Mic.level3_db]
		_flash_time = 6.0
		calibration_succeeded.emit()


func _countdown(text: String) -> void:
	var remaining := MEASURE_TIME
	while remaining > 0.0:
		_meter_label.text = "%s %.0f" % [text, ceilf(remaining)]
		await get_tree().create_timer(0.1).timeout
		remaining -= 0.1
