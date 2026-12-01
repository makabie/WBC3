class_name AwardCeremony
extends Control
## Siegerehrung des Abends (Szene ui/award_ceremony.tscn).
##
## Der Host startet sie (Evening.start_ceremony()); jeder PC spielt den Ablauf
## aus denselben Daten (Evening.ceremony_ranking / ceremony_awards) selbst ab:
##
##   Begrüßung → vier Sonderpreise (je Stimme, Titel, Porträt, Name, Wert)
##   → Podest: Platz 3, 2, 1 fahren hoch (mit Fanfare)
##   → „NAME – Walross-Häuptling des Abends“ mit Konfetti
##   → Schlussbild: Podest und alle Preise zusammen
##
## Der Host kann jederzeit „Zurück zur Lobby“ drücken, alle anderen verlassen
## mit zweimal Esc. Namen spricht die Stimme nicht (sie sind vorher
## unbekannt) – sie stehen groß im Bild.
##
## Die Oberfläche wird hier im Code gebaut (wie match_hud.gd).

const LOBBY_SCENE := "res://ui/main_menu.tscn"
const OUTLINE := Color(0, 0, 0, 0.9)
const TEXT_COLOR := Color(0.8, 0.9, 1)
const GOLD := Color(1, 0.82, 0.3)
const GREETING_TIME := 3.5
const AWARD_TIME := 4.0
const PODIUM_STEP := 1.4
const CHIEF_TIME := 4.0
## Podest: Höhe der Stufen für Platz 1, 2, 3.
const PODIUM_HEIGHTS := [190.0, 140.0, 100.0]
const PODIUM_COLORS := [Color(1, 0.82, 0.3), Color(0.78, 0.82, 0.88), Color(0.8, 0.55, 0.3)]
const CHIEF_TITLE := "Walross-Häuptling des Abends"

## Rangliste (bester zuerst) und Preise – siehe Evening.ranking()/awards().
var ranking: Array = []
var awards: Array = []
## Aktueller Abschnitt: begruessung, preis, podest, haeuptling, ende
var phase := ""

## Ablauf: [{ "action": Callable, "dauer": float }]
var _steps: Array = []
var _step_left := 0.0
var _esc_time := 0.0

var _title_label: Label
var _stage: VBoxContainer
var _chief_label: Label
var _podium: HBoxContainer
## Platz (1–3) → { "column": VBoxContainer, "block": PanelContainer }
var _places: Dictionary = {}
var _hint_label: Label
var _lobby_button: Button
var _confetti: ConfettiRain


func _ready() -> void:
	_build()
	Network.returned_to_lobby.connect(_go_to_menu)
	Network.disconnected.connect(func(_reason): _go_to_menu())
	start(Evening.ceremony_ranking, Evening.ceremony_awards)


func _exit_tree() -> void:
	Announcer.stop()
	Music.stop(1.0)


## Ablauf mit diesen Daten (neu) beginnen.
func start(ranking_data: Array, awards_data: Array) -> void:
	ranking = ranking_data
	awards = awards_data
	_steps.clear()
	_step_left = 0.0
	Music.play("siegerehrung")
	_add_step(_show_greeting, maxf(GREETING_TIME, Announcer.get_length("ehrung_start") + 0.6))
	for award in awards:
		var voice: float = Announcer.get_length(award["key"])
		_add_step(_show_award.bind(award), maxf(AWARD_TIME, voice + 2.0))
	_add_step(_start_podium, 0.6)
	for place in [3, 2, 1]:
		if place <= ranking.size():
			_add_step(_raise_place.bind(place), PODIUM_STEP)
	if not ranking.is_empty():
		_add_step(_show_chief, maxf(CHIEF_TIME, Announcer.get_length("haeuptling") + 1.0))
	_add_step(_show_final, 0.0)


## Spult so viele Sekunden vor (Test-Hilfe; läuft sonst über _process).
func advance(seconds: float) -> void:
	_step_left -= seconds
	while _step_left <= 0.0 and not _steps.is_empty():
		var step: Dictionary = _steps.pop_front()
		step["action"].call()
		_step_left += step["dauer"]


## Direkt zum Schlussbild (ohne die Zwischenschritte).
func skip_to_end() -> void:
	_steps.clear()
	_step_left = 0.0
	for place in [3, 2, 1]:
		if place <= ranking.size():
			_raise_place(place, false)
	_show_final()


func is_finished() -> bool:
	return phase == "ende"


## Anzeigename: mit Titel, falls der Spieler noch verbunden ist.
static func display_name(row: Dictionary) -> String:
	var peer_id := int(row.get("peer_id", 0))
	var player_name := str(row.get("name", ""))
	if Network.players.has(peer_id) and str(Network.players[peer_id]["name"]).to_lower() == player_name.to_lower():
		return Extras.full_name(peer_id)
	return player_name


# ---------------------------------------------------------------------------
# Abschnitte
# ---------------------------------------------------------------------------

func _show_greeting() -> void:
	phase = "begruessung"
	_clear_stage()
	_stage.add_child(_make_label("Die Stunde der Wahrheit", 54, GOLD))
	_stage.add_child(_make_label("%d Walrosse, ein Abend voller Platscher." % ranking.size(), 22, TEXT_COLOR))
	Announcer.say("ehrung_start")


func _show_award(award: Dictionary) -> void:
	phase = "preis"
	_clear_stage()
	_stage.add_child(_make_label("Sonderpreis", 22, TEXT_COLOR))
	_stage.add_child(_make_label(award["titel"], 48, GOLD))
	var names: Array = award["namen"]
	if names.is_empty():
		_stage.add_child(_make_label("nicht vergeben", 30, TEXT_COLOR))
	else:
		var portraits := HBoxContainer.new()
		portraits.alignment = BoxContainer.ALIGNMENT_CENTER
		portraits.add_theme_constant_override("separation", 24)
		var shown: Array = []
		for player_name in names:
			var row := _row_named(player_name)
			portraits.add_child(PlayerPortrait.for_row(row, 150.0))
			shown.append(display_name(row))
		_stage.add_child(portraits)
		_stage.add_child(_make_label(" & ".join(shown), 36, Color.WHITE))
		_stage.add_child(_make_label(award["text"], 26, TEXT_COLOR))
	Announcer.say(award["key"])
	if award["key"] == "preis_schrei" and not names.is_empty():
		# Nach dem Ansager: der Schrei selbst (eigene Aufnahme, sonst Standard)
		var delay := Announcer.get_length(award["key"]) + 0.3
		get_tree().create_timer(delay).timeout.connect(_play_scream.bind(award))


func _start_podium() -> void:
	phase = "podest"
	_clear_stage()
	_stage.add_child(_make_label("Das Podest des Abends", 48, GOLD))
	Sfx.play("fanfare", 0.0, 0.0)


func _raise_place(place: int, animate: bool = true) -> void:
	var entry: Dictionary = _places[place]
	var column: VBoxContainer = entry["column"]
	var block: PanelContainer = entry["block"]
	var row: Dictionary = ranking[place - 1]
	if column.visible:
		return
	column.visible = true
	var portrait := PlayerPortrait.for_row(row, 110.0)
	portrait.name = "Portraet"
	portrait.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(portrait)
	column.move_child(portrait, 0)
	var label := _make_label(display_name(row), 22, Network.PLAYER_COLORS[posmod(int(row["color"]), Network.PLAYER_COLORS.size())])
	label.name = "Name"
	column.add_child(label)
	column.move_child(label, 1)
	var height: float = PODIUM_HEIGHTS[place - 1]
	if animate:
		block.custom_minimum_size.y = 0.0
		create_tween().tween_property(block, "custom_minimum_size:y", height, 0.8) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		Sfx.play("rundensieg" if place > 1 else "fanfare", 0.0, 0.0)
	else:
		block.custom_minimum_size.y = height


func _show_chief() -> void:
	phase = "haeuptling"
	_chief_label.text = "%s – %s" % [display_name(ranking[0]), CHIEF_TITLE]
	_chief_label.visible = true
	_confetti.start()
	Announcer.say("haeuptling")


func _show_final() -> void:
	phase = "ende"
	if not ranking.is_empty():
		_chief_label.text = "%s – %s" % [display_name(ranking[0]), CHIEF_TITLE]
		_chief_label.visible = true
	_clear_stage()
	var grid := GridContainer.new()
	grid.name = "Preise"
	grid.columns = 3
	grid.add_theme_constant_override("h_separation", 28)
	for award in awards:
		grid.add_child(_make_label(award["titel"], 20, GOLD, HORIZONTAL_ALIGNMENT_LEFT))
		var names: Array = award["namen"]
		var shown: Array = []
		for player_name in names:
			shown.append(display_name(_row_named(player_name)))
		grid.add_child(_make_label(" & ".join(shown) if not shown.is_empty() else "–", 20, Color.WHITE, HORIZONTAL_ALIGNMENT_LEFT))
		grid.add_child(_make_label(award["text"], 20, TEXT_COLOR, HORIZONTAL_ALIGNMENT_LEFT))
	var center := CenterContainer.new()
	center.add_child(grid)
	_stage.add_child(center)


func _play_scream(award: Dictionary) -> void:
	if not is_inside_tree() or award["namen"].is_empty():
		return
	var row := _row_named(award["namen"][0])
	var portrait := PlayerPortrait.for_row(row, 1.0)
	if portrait.is_connected_player():
		Extras.play_voice(portrait.peer_id, "schrei_3")
	else:
		Sfx.play("schrei_3", 0.0, 0.0)
	portrait.free()


# ---------------------------------------------------------------------------
# Laufende Aktualisierung und Eingaben
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _esc_time > 0.0:
		_esc_time -= delta
		if _esc_time <= 0.0:
			_update_hint()
	if not _steps.is_empty() or _step_left > 0.0:
		advance(delta)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		if _esc_time > 0.0:
			_leave()
		else:
			_esc_time = 2.0
			_hint_label.text = "Nochmal Esc = Spiel verlassen"
	elif event.is_action_pressed("toggle_fullscreen"):
		var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)


func _on_lobby_pressed() -> void:
	Network.return_to_lobby()


## Spiel verlassen (zweimal Esc) – wie im Match.
func _leave() -> void:
	Network.leave()
	_go_to_menu()


func _go_to_menu() -> void:
	if is_inside_tree():
		get_tree().change_scene_to_file(LOBBY_SCENE)


func _update_hint() -> void:
	_hint_label.text = "" if Network.is_host() else "Der Host bringt euch danach zurück in die Lobby."


# ---------------------------------------------------------------------------
# Aufbau der Oberfläche
# ---------------------------------------------------------------------------

func _build() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color(0.05, 0.09, 0.17)
	background.set_anchors_preset(Control.PRESET_FULL_RECT)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)

	var margin := MarginContainer.new()
	margin.set_anchors_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 20)
	add_child(margin)
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 10)
	margin.add_child(layout)

	_title_label = _make_label("Siegerehrung des Abends", 30, TEXT_COLOR)
	layout.add_child(_title_label)

	_stage = VBoxContainer.new()
	_stage.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_stage.alignment = BoxContainer.ALIGNMENT_CENTER
	_stage.add_theme_constant_override("separation", 10)
	layout.add_child(_stage)

	_chief_label = _make_label("", 40, GOLD)
	_chief_label.add_theme_constant_override("outline_size", 10)
	_chief_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_chief_label.visible = false
	layout.add_child(_chief_label)

	# Podest: Platz 2 links, 1 in der Mitte, 3 rechts
	_podium = HBoxContainer.new()
	_podium.alignment = BoxContainer.ALIGNMENT_CENTER
	_podium.add_theme_constant_override("separation", 12)
	_podium.custom_minimum_size.y = PODIUM_HEIGHTS[0] + 150.0
	layout.add_child(_podium)
	for place in [2, 1, 3]:
		var column := VBoxContainer.new()
		column.name = "Platz%d" % place
		column.alignment = BoxContainer.ALIGNMENT_END
		column.custom_minimum_size.x = 220.0
		column.visible = false
		var block := PanelContainer.new()
		var style := StyleBoxFlat.new()
		style.bg_color = PODIUM_COLORS[place - 1]
		style.set_corner_radius_all(6)
		block.add_theme_stylebox_override("panel", style)
		block.add_child(_make_label(str(place), 44, Color.WHITE))
		column.add_child(block)
		_podium.add_child(column)
		_places[place] = {"column": column, "block": block}

	var footer := HBoxContainer.new()
	_hint_label = _make_label("", 16, TEXT_COLOR, HORIZONTAL_ALIGNMENT_LEFT)
	_hint_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	footer.add_child(_hint_label)
	_lobby_button = Button.new()
	_lobby_button.text = "Zurück zur Lobby"
	_lobby_button.visible = Network.is_host()
	_lobby_button.pressed.connect(_on_lobby_pressed)
	footer.add_child(_lobby_button)
	layout.add_child(footer)
	_update_hint()

	_confetti = ConfettiRain.new()
	_confetti.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_confetti)


func _clear_stage() -> void:
	for child in _stage.get_children():
		_stage.remove_child(child)
		child.queue_free()


func _row_named(player_name: String) -> Dictionary:
	for row in ranking:
		if str(row["name"]) == player_name:
			return row
	return {"name": player_name}


func _add_step(action: Callable, duration: float) -> void:
	_steps.append({"action": action, "dauer": duration})


func _make_label(text: String, font_size: int, color: Color,
		align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = align
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", OUTLINE)
	label.add_theme_constant_override("outline_size", 5)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## Konfetti: bunte Rechtecke, die von oben herabtrudeln.
class ConfettiRain:
	extends Control

	const COUNT := 160
	var _pieces: Array = []

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func start() -> void:
		_pieces.clear()
		for i in COUNT:
			_pieces.append({
				"pos": Vector2(randf() * maxf(size.x, 1.0), -randf() * size.y),
				"speed": randf_range(90.0, 220.0),
				"drift": randf_range(-40.0, 40.0),
				"spin": randf_range(-6.0, 6.0),
				"angle": randf() * TAU,
				"color": Network.PLAYER_COLORS.pick_random(),
			})

	func is_running() -> bool:
		return not _pieces.is_empty()

	func _process(delta: float) -> void:
		if _pieces.is_empty():
			return
		for piece in _pieces:
			piece["pos"] += Vector2(piece["drift"], piece["speed"]) * delta
			piece["angle"] += piece["spin"] * delta
			if piece["pos"].y > size.y + 20.0:
				piece["pos"] = Vector2(randf() * size.x, -20.0)
		queue_redraw()

	func _draw() -> void:
		for piece in _pieces:
			draw_set_transform(piece["pos"], piece["angle"])
			draw_rect(Rect2(-5, -3, 10, 6), piece["color"])
		draw_set_transform(Vector2.ZERO)
