class_name VoiceTab
extends VBoxContainer
## Reiter „Stimme“ auf der Seite „Mein Walross“: Grunzen, Brüllen, Urschrei
## und Platsch-Schrei selbst aufnehmen (je höchstens 3 s), probehören, neu
## aufnehmen oder zurück zum Standard.
##
## Aufnahmen werden sofort gespeichert und 0,5 s später an die Mitspieler
## geschickt. Wird die Seite verlassen oder das Match gestartet, bricht eine
## laufende Aufnahme ab (nichts wird gespeichert).

const METER_MIN_DB := -60.0

var _device_select: OptionButton
var _meter: ProgressBar
var _info_label: Label
## Pro Sound: {"status": Label, "record": Button, "listen": Button, "reset": Button}
var _rows: Dictionary = {}
## Welcher Sound wird gerade aufgenommen? ("" = keiner)
var _recording_key := ""


func _ready() -> void:
	name = "Stimme"
	add_theme_constant_override("separation", 8)

	var intro := Label.new()
	intro.text = "Nimm deine eigenen Schreie auf (je höchstens 3 Sekunden). Deine Mitspieler hören sie im Match."
	intro.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(intro)

	var device_row := HBoxContainer.new()
	add_child(device_row)
	_add_label(device_row, "Mikrofon:")
	_device_select = OptionButton.new()
	_device_select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_device_select.clip_text = true
	for device in Mic.get_devices():
		_device_select.add_item(device)
		if device == Mic.get_device():
			_device_select.select(_device_select.item_count - 1)
	_device_select.item_selected.connect(func(index): Mic.set_device(_device_select.get_item_text(index)))
	device_row.add_child(_device_select)

	var meter_row := HBoxContainer.new()
	add_child(meter_row)
	_add_label(meter_row, "Pegel:")
	_meter = ProgressBar.new()
	_meter.min_value = METER_MIN_DB
	_meter.max_value = 0.0
	_meter.show_percentage = false
	_meter.custom_minimum_size = Vector2(220, 18)
	_meter.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_meter.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	meter_row.add_child(_meter)

	var grid := GridContainer.new()
	grid.columns = 5
	grid.add_theme_constant_override("h_separation", 8)
	add_child(grid)
	for i in Extras.VOICE_KEYS.size():
		_add_row(grid, Extras.VOICE_KEYS[i], Extras.VOICE_NAMES[i])

	_info_label = Label.new()
	_info_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_info_label.add_theme_color_override("font_color", Color(1, 0.85, 0.4))
	add_child(_info_label)

	var hint := Label.new()
	hint.text = "Ohne Aufnahme gelten die Standard-Sounds (beim Platsch-Schrei: nur der Platscher)."
	hint.add_theme_color_override("font_color", Color(0.7, 0.85, 1))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(hint)

	Mic.recording_limit_reached.connect(_finish_recording)
	Network.game_started.connect(func(_mode): _cancel_recording())
	if Mic.get_devices().is_empty():
		_info_label.text = "Kein Mikrofon gefunden – Aufnehmen geht nicht, die Standard-Sounds bleiben."
	_update()


## Hinweis unter den Aufnahmen anzeigen.
func show_info(text: String) -> void:
	_info_label.text = text


func _add_label(parent: Control, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = 110
	parent.add_child(label)
	return label


func _add_row(grid: GridContainer, key: String, title: String) -> void:
	var name_label := Label.new()
	name_label.text = title + ":"
	name_label.custom_minimum_size.x = 110
	grid.add_child(name_label)
	var status := Label.new()
	status.custom_minimum_size.x = 90
	status.mouse_filter = Control.MOUSE_FILTER_PASS # für den Tooltip
	grid.add_child(status)
	var record := Button.new()
	record.custom_minimum_size.x = 110
	record.pressed.connect(_on_record_pressed.bind(key))
	grid.add_child(record)
	var listen := Button.new()
	listen.text = "Anhören"
	listen.pressed.connect(func(): Extras.play_voice(Network.my_id(), key))
	grid.add_child(listen)
	var reset := Button.new()
	reset.text = "Standard"
	reset.tooltip_text = "Aufnahme löschen – dann gilt wieder der Standard-Sound."
	reset.pressed.connect(func():
		Extras.clear_own(key, Extras.SEND_DELAY)
		_info_label.text = ""
		_update())
	grid.add_child(reset)
	_rows[key] = {"status": status, "record": record, "listen": listen, "reset": reset}


func _update() -> void:
	var has_devices := not Mic.get_devices().is_empty()
	for key: String in _rows:
		var row: Dictionary = _rows[key]
		var bytes := Extras.get_own(key)
		var recording := _recording_key == key
		row["status"].text = "nimmt auf …" if recording \
			else ("%.1f s" % VoiceClip.duration(bytes) if not bytes.is_empty() else "–")
		row["status"].tooltip_text = "" if not bytes.is_empty() else "Noch nicht aufgenommen – es gilt der Standard-Sound."
		row["record"].text = "Stopp" if recording else ("Neu aufnehmen" if not bytes.is_empty() else "Aufnehmen")
		row["record"].disabled = not has_devices or (_recording_key != "" and not recording)
		# Ohne Aufnahme gibt es für den Platsch-Schrei nichts zu hören
		row["listen"].disabled = _recording_key != "" or (bytes.is_empty() and key == "platsch_schrei")
		row["reset"].disabled = _recording_key != "" or bytes.is_empty()


func _process(_delta: float) -> void:
	_meter.value = maxf(Mic.current_db, METER_MIN_DB) if Mic.is_running() else METER_MIN_DB
	_meter.modulate = Color(1, 0.4, 0.3) if _recording_key != "" else Color(0.4, 0.8, 1.0)


func _on_record_pressed(key: String) -> void:
	if _recording_key == key:
		_finish_recording()
		return
	if _recording_key != "":
		return
	if not Mic.begin_recording():
		_info_label.text = "Das Mikrofon ist gerade beschäftigt (Brüll-Test). Gleich nochmal versuchen."
		return
	_recording_key = key
	_info_label.text = "Los, %s! (höchstens %.0f Sekunden, dann „Stopp“)" % [
		Extras.VOICE_NAMES[Extras.VOICE_KEYS.find(key)].to_upper(), Mic.MAX_RECORDING_TIME]
	_update()


## Aufnahme beenden, aufbereiten und speichern.
func _finish_recording() -> void:
	if _recording_key == "":
		return
	var key := _recording_key
	_recording_key = ""
	var result := VoiceClip.process(Mic.end_recording(), Mic.get_recording_rate())
	if result["error"] != "":
		_info_label.text = result["error"]
	elif Extras.set_own(key, result["bytes"], Extras.SEND_DELAY):
		_info_label.text = "Aufgenommen (%.1f s). Mit „Anhören“ probehören." % VoiceClip.duration(result["bytes"])
	else:
		_info_label.text = "Die Aufnahme konnte nicht übernommen werden. Nochmal versuchen."
	_update()


func _cancel_recording() -> void:
	if _recording_key == "":
		return
	_recording_key = ""
	Mic.cancel_recording()
	_info_label.text = "Aufnahme abgebrochen."
	_update()


func _notification(what: int) -> void:
	# Seite verlassen, anderer Reiter oder Szenenwechsel ins Match: sauber abbrechen
	if what == NOTIFICATION_VISIBILITY_CHANGED and not is_visible_in_tree():
		_cancel_recording()
	elif what == NOTIFICATION_EXIT_TREE:
		_cancel_recording()
