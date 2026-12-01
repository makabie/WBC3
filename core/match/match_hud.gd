class_name MatchHud
extends CanvasLayer
## Anzeige während des Matches (für alle Modi gleich):
## - oben links: Runde, Modus und Status des Modus (z. B. Zeit)
## - oben rechts: Punktetafel
## - Mitte: große Meldungen (Countdown, Rundensieger)
## - oberes Drittel: Ansager-Rufe (gespeist von Announcer.line_started)
## - unten: eigene Fähigkeiten mit Abklingzeiten (der Modus kann die Liste
##   über get_abilities() ersetzen, den Ladebalken über get_charge())
## - Matchende: Endbildschirm mit Statistik (Host: zur Lobby / Siegerehrung);
##   die modusabhängigen Spalten liefert get_stat_columns() des Modus
## - Esc: Match verlassen (zweimal drücken)
##
## Die Oberfläche wird hier im Code gebaut, damit alles an einer Stelle steht.

const OUTLINE := Color(0, 0, 0, 0.9)

var _match: Node
var _mode_name := ""
var _message_time := 0.0
var _esc_time := 0.0
var _cry_charge := -1.0

var _round_label: Label
var _status_label: Label
var _score_box: VBoxContainer
var _message_label: Label
var _callout_label: Label
var _callout_tween: Tween
var _ability_labels: Dictionary = {}
var _ability_row: HBoxContainer
## Schlüssel und Texte der gerade gebauten Fähigkeiten-Zeile
var _ability_layout: Array = []
var _charge_bar: ProgressBar
var _mic_bar: ProgressBar
var _popup_box: VBoxContainer
var _end_panel: PanelContainer


func setup(match_node: Node, mode_name: String) -> void:
	_match = match_node
	_mode_name = mode_name
	_build()
	InputSync.key_cry_charge_changed.connect(func(c): _cry_charge = c)
	Announcer.line_started.connect(show_callout)


# ---------------------------------------------------------------------------
# Öffentliche Funktionen (vom Match aufgerufen)
# ---------------------------------------------------------------------------

func set_round(number: int) -> void:
	_round_label.text = "Runde %d  ·  %s" % [number, _mode_name]


func update_scores(scores: Dictionary) -> void:
	for child in _score_box.get_children():
		child.queue_free()
	var ids := scores.keys()
	# Sortiert nach Rundensiegen, dann Punkten
	ids.sort_custom(func(a, b):
		if scores[a]["siege"] != scores[b]["siege"]:
			return scores[a]["siege"] > scores[b]["siege"]
		return scores[a]["punkte"] > scores[b]["punkte"])
	var grid := GridContainer.new()
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 14)
	for header in ["Name", "Siege", "Punkte"]:
		grid.add_child(_make_label(header, 14, Color(0.8, 0.9, 1)))
	for id in ids:
		var col := Network.player_color(id)
		var name_text := Network.player_name(id) if Network.players.has(id) else "(weg)"
		grid.add_child(_make_label(name_text, 17, col))
		for value in [scores[id]["siege"], scores[id]["punkte"]]:
			var label := _make_label(str(value), 17, col)
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			grid.add_child(label)
	_score_box.add_child(grid)


func show_message(text: String, duration: float) -> void:
	_message_label.text = text
	_message_label.modulate.a = 1.0
	_message_time = duration


## Ansager-Ruf kurz aufploppen lassen (oberes Drittel).
func show_callout(text: String, duration: float) -> void:
	_callout_label.text = text
	_callout_label.pivot_offset = _callout_label.size / 2.0
	if _callout_tween and _callout_tween.is_valid():
		_callout_tween.kill()
	_callout_label.modulate.a = 1.0
	_callout_label.scale = Vector2(0.4, 0.4)
	_callout_tween = create_tween()
	_callout_tween.tween_property(_callout_label, "scale", Vector2.ONE, 0.25) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_callout_tween.tween_interval(maxf(duration, 0.6))
	_callout_tween.tween_property(_callout_label, "modulate:a", 0.0, 0.35)


func get_callout_text() -> String:
	return _callout_label.text if _callout_label.modulate.a > 0.0 else ""


func show_points_popup(peer_id: int, points: int, reason: String) -> void:
	var label := _make_label("+%d %s – %s" % [points, Network.player_name(peer_id), reason], 18,
		Network.player_color(peer_id))
	_popup_box.add_child(label)
	var tween := create_tween()
	tween.tween_interval(2.5)
	tween.tween_property(label, "modulate:a", 0.0, 0.5)
	tween.tween_callback(label.queue_free)


func show_match_end(winner_id: int, scores: Dictionary) -> void:
	_message_label.text = ""
	_end_panel.visible = true
	var box: VBoxContainer = _end_panel.get_child(0).get_child(0)
	for child in box.get_children():
		child.queue_free()

	var title := "%s ist der WALROSS-KÖNIG!" % Extras.full_name(winner_id) if winner_id else "Kein Sieger …"
	box.add_child(_make_label(title, 40, Network.player_color(winner_id)))
	box.add_child(_make_label("Das Eis bebt. Die Legenden werden noch Generationen davon erzählen.", 16, Color(0.8, 0.9, 1)))

	# Statistik-Tabelle (die mittleren Spalten bestimmt der Modus)
	var columns := _stat_columns()
	var headers: Array = ["Name", "Siege", "Punkte"]
	for column in columns:
		headers.append(column[0])
	headers.append_array(["Battle Cries", "Lautester Schrei"])
	var grid := GridContainer.new()
	grid.columns = headers.size()
	grid.add_theme_constant_override("h_separation", 18)
	for header in headers:
		grid.add_child(_make_label(header, 15, Color(0.8, 0.9, 1)))
	var ids := scores.keys()
	ids.sort_custom(func(a, b): return scores[a]["siege"] * 1000 + scores[a]["punkte"] > scores[b]["siege"] * 1000 + scores[b]["punkte"])
	for id in ids:
		var col := Network.player_color(id)
		var loudest: float = Stats.get_value(id, "lautester_schrei")
		grid.add_child(_make_label(Network.player_name(id), 17, col))
		grid.add_child(_make_label(str(scores[id]["siege"]), 17, col))
		grid.add_child(_make_label(str(scores[id]["punkte"]), 17, col))
		for column in columns:
			grid.add_child(_make_label(str(Stats.get_value(id, column[1])), 17, col))
		grid.add_child(_make_label(str(Stats.get_value(id, "battle_cries")), 17, col))
		grid.add_child(_make_label("%.1f dB" % loudest if loudest > -100.0 else "–", 17, col))
	box.add_child(grid)

	if Network.is_host():
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 14)
		var button := Button.new()
		button.text = "Zurück zur Lobby"
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.pressed.connect(func(): _match.back_to_lobby())
		row.add_child(button)
		var ceremony := Button.new()
		ceremony.name = "EhrungKnopf"
		ceremony.text = "Siegerehrung starten"
		ceremony.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		ceremony.pressed.connect(func(): _match.start_ceremony())
		row.add_child(ceremony)
		box.add_child(row)
		button.grab_focus.call_deferred()
	else:
		box.add_child(_make_label("Der Host bringt euch gleich zurück in die Lobby …", 16, Color(0.8, 0.9, 1)))


# ---------------------------------------------------------------------------
# Laufende Aktualisierung
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	# Große Meldung ausblenden
	if _message_time > 0.0:
		_message_time -= delta
		if _message_time < 0.3:
			_message_label.modulate.a = maxf(_message_time / 0.3, 0.0)
	if _esc_time > 0.0:
		_esc_time -= delta

	_status_label.text = _match.mode.get_status_text() if _match and _match.mode else ""
	_update_abilities()


## Spalten der Endtabelle vom Modus (Standard: Rausschubser, Selbst-Platscher).
func _stat_columns() -> Array:
	if _match and _match.mode:
		return _match.mode.get_stat_columns()
	return [["Rausschubser", "rausschubser"], ["Selbst-Platscher", "selbst_platscher"]]


## Die vier Standard-Fähigkeiten aus den Zustands-Bits des eigenen Walrosses.
func _default_abilities() -> Array[Dictionary]:
	var w: Walrus = null
	if _match and _match.mode and _match.mode.herd:
		w = _match.mode.herd.get_walrus(Network.my_id())
	var flags := w.flags if w and w.alive else 0
	return [
		{"key": "sprint", "label": "Sprint [Leertaste]", "ready": flags & Walrus.FLAG_SPRINT_READY != 0},
		{"key": "tusk", "label": "Hieb [F]", "ready": flags & Walrus.FLAG_TUSK_READY != 0},
		{"key": "anchor", "label": "Anker [Shift]", "ready": flags & Walrus.FLAG_ANCHOR_READY != 0},
		{"key": "cry", "label": "Battle Cry [E / Mikro]", "ready": flags & Walrus.FLAG_CRY_READY != 0},
	]


func _update_abilities() -> void:
	var abilities: Array[Dictionary] = []
	if _match and _match.mode:
		abilities = _match.mode.get_abilities()
	if abilities.is_empty():
		abilities = _default_abilities()
	_build_ability_row(abilities)
	for entry in abilities:
		_set_ability(entry["key"], entry.get("ready", false))
	var charge := _cry_charge
	if _match and _match.mode and _match.mode.get_charge() >= 0.0:
		charge = _match.mode.get_charge()
	_charge_bar.visible = charge >= 0.0
	_charge_bar.value = maxf(charge, 0.0) * 100.0
	# Mikro-Pegel: rot, sobald es über der Schwelle ist
	_mic_bar.visible = Mic.uses_mic() and Mic.calibrated
	if _mic_bar.visible:
		_mic_bar.value = maxf(Mic.current_db, _mic_bar.min_value)
		var over := Mic.current_db >= Mic.threshold_db
		_mic_bar.modulate = Color(1, 0.35, 0.25) if over else Color(0.4, 0.8, 1.0)


## Fähigkeiten-Zeile (neu) bauen – nur wenn sich Schlüssel oder Texte ändern.
func _build_ability_row(abilities: Array[Dictionary]) -> void:
	var layout := []
	for entry in abilities:
		layout.append([entry["key"], entry["label"]])
	if layout == _ability_layout:
		return
	_ability_layout = layout
	for child in _ability_row.get_children():
		child.queue_free()
	_ability_labels.clear()
	for entry in layout:
		var label := _make_label(entry[1], 18, Color.WHITE)
		_ability_labels[entry[0]] = label
		_ability_row.add_child(label)


## Texte der Fähigkeiten-Zeile (für Tests).
func get_ability_texts() -> PackedStringArray:
	var result := PackedStringArray()
	for entry in _ability_layout:
		result.append(entry[1])
	return result


func _set_ability(key: String, is_ready: bool) -> void:
	if not _ability_labels.has(key):
		return
	var label: Label = _ability_labels[key]
	label.modulate = Color(0.5, 1, 0.6) if is_ready else Color(0.55, 0.55, 0.6)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _esc_time > 0.0:
			_match.leave_match()
		else:
			_esc_time = 2.0
			show_message("Nochmal Esc = Match verlassen", 2.0)
	elif event.is_action_pressed("toggle_fullscreen"):
		var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)


# ---------------------------------------------------------------------------
# Aufbau der Oberfläche
# ---------------------------------------------------------------------------

func _build() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Oben links: Runde + Status
	var top_left := VBoxContainer.new()
	top_left.position = Vector2(16, 10)
	root.add_child(top_left)
	_round_label = _make_label("", 22, Color.WHITE)
	_status_label = _make_label("", 18, Color(1, 0.85, 0.4))
	top_left.add_child(_round_label)
	top_left.add_child(_status_label)

	# Oben rechts: Punktetafel
	_score_box = VBoxContainer.new()
	_score_box.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_score_box.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_score_box.position = Vector2(-16, 10)
	root.add_child(_score_box)

	# Punkte-Meldungen links mittig
	_popup_box = VBoxContainer.new()
	_popup_box.set_anchors_preset(Control.PRESET_CENTER_LEFT)
	_popup_box.position = Vector2(16, 0)
	root.add_child(_popup_box)

	# Mitte: große Meldung
	_message_label = _make_label("", 64, Color.WHITE)
	_message_label.set_anchors_preset(Control.PRESET_CENTER)
	_message_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_message_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	_message_label.add_theme_constant_override("outline_size", 12)
	root.add_child(_message_label)

	# Oberes Drittel: Ansager-Ruf (Countdown und Rundensieger bleiben in der Mitte)
	_callout_label = _make_label("", 52, Color(1, 0.82, 0.3))
	_callout_label.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_callout_label.anchor_top = 0.22
	_callout_label.anchor_bottom = 0.22
	_callout_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_callout_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_callout_label.grow_vertical = Control.GROW_DIRECTION_BOTH
	_callout_label.add_theme_constant_override("outline_size", 12)
	_callout_label.modulate.a = 0.0
	_callout_label.resized.connect(func(): _callout_label.pivot_offset = _callout_label.size / 2.0)
	root.add_child(_callout_label)

	# Unten: Fähigkeiten
	var bottom := VBoxContainer.new()
	bottom.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	bottom.grow_horizontal = Control.GROW_DIRECTION_BOTH
	bottom.grow_vertical = Control.GROW_DIRECTION_BEGIN
	bottom.position.y = -12
	bottom.alignment = BoxContainer.ALIGNMENT_END
	root.add_child(bottom)
	_mic_bar = ProgressBar.new()
	_mic_bar.min_value = -60.0
	_mic_bar.max_value = 0.0
	_mic_bar.custom_minimum_size = Vector2(300, 8)
	_mic_bar.show_percentage = false
	_mic_bar.visible = false
	bottom.add_child(_mic_bar)
	_charge_bar = ProgressBar.new()
	_charge_bar.custom_minimum_size = Vector2(300, 14)
	_charge_bar.show_percentage = false
	_charge_bar.visible = false
	bottom.add_child(_charge_bar)
	# Fähigkeiten: gebaut in _build_ability_row (Liste kommt vom Modus)
	_ability_row = HBoxContainer.new()
	_ability_row.add_theme_constant_override("separation", 28)
	bottom.add_child(_ability_row)

	# Endbildschirm (zuerst unsichtbar)
	_end_panel = PanelContainer.new()
	_end_panel.set_anchors_preset(Control.PRESET_CENTER)
	_end_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_end_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	_end_panel.visible = false
	var panel_style := StyleBoxFlat.new()
	panel_style.bg_color = Color(0.07, 0.12, 0.22, 0.97)
	panel_style.border_color = Color(0.6, 0.8, 1.0)
	panel_style.set_border_width_all(3)
	panel_style.set_corner_radius_all(10)
	_end_panel.add_theme_stylebox_override("panel", panel_style)
	var margin := MarginContainer.new()
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 28)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 14)
	margin.add_child(box)
	_end_panel.add_child(margin)
	root.add_child(_end_panel)


func _make_label(text: String, size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", OUTLINE)
	label.add_theme_constant_override("outline_size", 5)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label
