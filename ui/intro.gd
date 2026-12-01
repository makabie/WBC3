extends Control
## Episches Intro (Startszene des Spiels).
##
## Sechs Szenen: fünf gezeichnete Standbilder (assets/intro/bild_N.svg) und
## zum Schluss das Titelbild (assets/titelbild.png). Jedes Bild zoomt und
## schwenkt langsam (Kamerafahrt), dazwischen eine Überblendung. Dazu
## Erzählerstimme und Untertitel (Announcer, Texte aus config/stimme.cfg),
## Musik „intro“ und schwarze Balken oben und unten.
##
## Jede Taste (außer F11 = Vollbild) oder ein Mausklick überspringt, frühestens
## nach SKIP_DELAY. Danach geht es ins Hauptmenü.
##
## Mit --headless oder irgendeinem Test-Argument geht es sofort ins Menü
## (Tests und Bots bleiben schnell). --intro erzwingt das Intro, auch mit
## --screenshot. Alle übrigen Argumente wertet weiter das Menü aus.
##
## Eigene Bilder: bild_N.png oder .jpg neben die SVG-Datei legen, sie gehen vor.

const MENU_SCENE := "res://ui/main_menu.tscn"
const IMAGE_DIR := "res://assets/intro/"
## Bildendungen in dieser Reihenfolge: eigene Bilder gehen vor.
const IMAGE_EXTENSIONS := [".png", ".jpg", ".svg"]
const TITLE_IMAGE := "res://assets/titelbild.png"
const GAME_NAME := "WALROSS BATTLE CRY"

## Bild, Text-Schlüssel (config/stimme.cfg), Mindestdauer (s) und Kamerafahrt:
## „zoom“ von → nach (1.0 = bildfüllend, nie kleiner), „von“/„nach“ = Blickpunkt
## (0..1 je Achse; 0.5 = Mitte). So bleibt nie ein Rand sichtbar.
const SCENES := [
	{"bild": "bild_1", "text": "intro_1", "dauer": 6.5,
		"zoom": [1.0, 1.15], "von": Vector2(0.2, 0.2), "nach": Vector2(0.6, 0.8)},
	{"bild": "bild_2", "text": "intro_2", "dauer": 7.0,
		"zoom": [1.15, 1.0], "von": Vector2(0.1, 0.8), "nach": Vector2(0.6, 0.6)},
	{"bild": "bild_3", "text": "intro_3", "dauer": 6.5,
		"zoom": [1.0, 1.15], "von": Vector2(0.5, 0.4), "nach": Vector2(0.5, 0.75)},
	{"bild": "bild_4", "text": "intro_4", "dauer": 7.0,
		"zoom": [1.05, 1.15], "von": Vector2(0.0, 0.7), "nach": Vector2(1.0, 0.7)},
	{"bild": "bild_5", "text": "intro_5", "dauer": 6.0,
		"zoom": [1.15, 1.0], "von": Vector2(0.5, 0.8), "nach": Vector2(0.5, 0.5)},
	# Höhepunkt: Titelbild, nur wenig Zoom (554 px sind klein für ein Vollbild)
	{"bild": "titel", "text": "intro_6", "dauer": 7.0,
		"zoom": [1.0, 1.08], "von": Vector2(0.5, 0.5), "nach": Vector2(0.5, 0.5)},
]
## Abstand nach dem Ende der Stimme, bevor die nächste Szene beginnt (s).
const VOICE_PADDING := 0.6
## Überblendung zwischen zwei Szenen (s).
const CROSSFADE := 0.8
## Überspringen erst nach dieser Zeit (s), damit ein Tastendruck vom Start nicht zählt.
const SKIP_DELAY := 0.3
## Ausblenden beim Überspringen (s).
const SKIP_FADE := 0.3
## Ausblenden am regulären Ende (s).
const END_FADE := 0.8
## Schwarze Balken oben / unten (Anteil der Bildhöhe).
const BAR_TOP := 0.08
const BAR_BOTTOM := 0.16

## Gesamtzeit seit dem Start (s)
var _elapsed := 0.0
## Aktuelle Szene (-1 = noch keine)
var _index := -1
## Zeit in der aktuellen Szene (s)
var _scene_time := 0.0
## Dauer je Szene (s), siehe scene_duration()
var _durations: Array[float] = []
## Sichtbare Szenen: { "node": Control, "scene": int, "time": float }
var _layers: Array[Dictionary] = []
var _leaving := false
var _active := false
## Test-Hilfe: Intro auch ohne Fenster und mit Test-Argumenten abspielen.
var force_play := false

var _stage: Control
var _subtitle: Label
var _game_name: Label
var _hint: Label
var _black: ColorRect


## Soll das Intro laufen? args = Benutzerargumente (nach „--“).
static func should_play(args: PackedStringArray, headless: bool) -> bool:
	if args.has("--intro"):
		return true
	return not headless and args.is_empty()


## Dauer einer Szene: Mindestdauer, aber nie kürzer als die Stimme plus Pause.
static func scene_duration(scene: Dictionary) -> float:
	return maxf(float(scene["dauer"]), Announcer.get_length(scene["text"]) + VOICE_PADDING)


## Gesamtdauer des Intros (s).
static func total_duration() -> float:
	var total := 0.0
	for scene: Dictionary in SCENES:
		total += scene_duration(scene)
	return total


## Pfad des Bildes einer Szene („titel“ = Titelbild). Leer, wenn es fehlt.
static func image_path(image: String) -> String:
	if image == "titel":
		return TITLE_IMAGE
	for ext: String in IMAGE_EXTENSIONS:
		var path: String = IMAGE_DIR + image + ext
		if ResourceLoader.exists(path):
			return path
	return ""


## Kamera einer Szene bei Fortschritt t (0..1) für eine Fläche der Größe size:
## Rechteck, auf das das Bild gelegt wird. Es bedeckt die Fläche immer ganz.
static func camera_rect(scene: Dictionary, t: float, size: Vector2) -> Rect2:
	t = clampf(t, 0.0, 1.0)
	var eased := t * t * (3.0 - 2.0 * t) # sanft anfahren und abbremsen
	var zoom: float = maxf(1.0, lerpf(scene["zoom"][0], scene["zoom"][1], eased))
	var focus: Vector2 = (scene["von"] as Vector2).lerp(scene["nach"], eased).clamp(Vector2.ZERO, Vector2.ONE)
	var scaled := size * zoom
	return Rect2((size - scaled) * focus, scaled)


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if not force_play and not should_play(args, DisplayServer.get_name() == "headless"):
		_go_to_menu.call_deferred()
		return
	_active = true
	for scene: Dictionary in SCENES:
		_durations.append(scene_duration(scene))
	_build()
	Music.play("intro", false)
	_next_scene()
	if args.has("--intro"):
		DevArgs.screenshot_if_requested(self)


func _process(delta: float) -> void:
	if _active and not _leaving:
		advance(delta)


## Zeit voranschreiten lassen (auch für Tests).
func advance(delta: float) -> void:
	_elapsed += delta
	_scene_time += delta
	for layer: Dictionary in _layers:
		layer["time"] = float(layer["time"]) + delta
	_update_layers()
	if _scene_time >= _durations[_index]:
		if _index + 1 < SCENES.size():
			_next_scene()
		else:
			_finish(END_FADE)


func current_scene() -> int:
	return _index


func is_leaving() -> bool:
	return _leaving


func _input(event: InputEvent) -> void:
	if not _active or _leaving:
		return
	if event.is_action_pressed("toggle_fullscreen"):
		var full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED if full else DisplayServer.WINDOW_MODE_FULLSCREEN)
		get_viewport().set_input_as_handled()
		return
	if _elapsed < SKIP_DELAY or not _is_skip_event(event):
		return
	get_viewport().set_input_as_handled()
	_finish(SKIP_FADE)


## Jede Taste (außer F11 und Wiederholungen), Maus- oder Controllerknopf.
func _is_skip_event(event: InputEvent) -> bool:
	if event is InputEventKey:
		var key := event as InputEventKey
		return key.pressed and not key.echo and key.keycode != KEY_F11 and key.physical_keycode != KEY_F11
	if event is InputEventMouseButton or event is InputEventJoypadButton:
		return event.pressed
	return false


# ---------------------------------------------------------------------------
# Ablauf
# ---------------------------------------------------------------------------

func _next_scene() -> void:
	_index += 1
	_scene_time = 0.0
	var scene: Dictionary = SCENES[_index]
	var node := _build_scene(scene)
	node.modulate.a = 0.0
	_stage.add_child(node)
	_layers.append({"node": node, "scene": _index, "time": 0.0})
	_update_layers()
	Announcer.stop()
	Announcer.say(scene["text"])
	_subtitle.text = Announcer.get_text(scene["text"])
	_subtitle.modulate.a = 1.0
	_game_name.modulate.a = 0.0


func _update_layers() -> void:
	var size := _stage.size
	var newest: Dictionary = _layers[-1]
	for layer: Dictionary in _layers:
		var scene: Dictionary = SCENES[layer["scene"]]
		# Die Fahrt läuft über die ganze Szene samt Überblendung danach.
		var t := float(layer["time"]) / (_durations[layer["scene"]] + CROSSFADE)
		var rect := camera_rect(scene, t, size)
		var node: Control = layer["node"]
		node.position = rect.position
		node.size = size
		node.scale = Vector2.ONE * (rect.size.x / maxf(size.x, 1.0))
	(newest["node"] as Control).modulate.a = clampf(float(newest["time"]) / CROSSFADE, 0.0, 1.0)
	# Ältere Szenen verschwinden, sobald die neue ganz deckt.
	if newest["node"].modulate.a >= 1.0:
		while _layers.size() > 1:
			(_layers.pop_front()["node"] as Node).queue_free()
	# Schlussszene: nach der Stimme groß den Spielnamen zeigen
	if _index == SCENES.size() - 1:
		var voice_end := Announcer.get_length(SCENES[_index]["text"]) + 0.2
		var k := clampf((_scene_time - voice_end) / 0.6, 0.0, 1.0)
		_game_name.modulate.a = k
		_subtitle.modulate.a = 1.0 - k


func _finish(fade: float) -> void:
	if _leaving:
		return
	_leaving = true
	Announcer.stop()
	Music.stop(fade)
	_hint.visible = false
	var tween := create_tween()
	tween.tween_property(_black, "modulate:a", 1.0, fade)
	tween.tween_callback(_go_to_menu)


func _go_to_menu() -> void:
	get_tree().change_scene_to_file(MENU_SCENE)


# ---------------------------------------------------------------------------
# Aufbau
# ---------------------------------------------------------------------------

func _build() -> void:
	var back := ColorRect.new()
	back.color = Color.BLACK
	back.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(back)

	_stage = Control.new()
	_stage.set_anchors_preset(Control.PRESET_FULL_RECT)
	_stage.clip_contents = true
	_stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_stage)

	# Schwarze Balken (Kinoformat)
	for top in [true, false]:
		var bar := ColorRect.new()
		bar.color = Color.BLACK
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.anchor_right = 1.0
		if top:
			bar.anchor_bottom = BAR_TOP
		else:
			bar.anchor_top = 1.0 - BAR_BOTTOM
			bar.anchor_bottom = 1.0
		add_child(bar)

	_subtitle = _make_label(30, Color(1, 1, 1))
	_subtitle.anchor_top = 1.0 - BAR_BOTTOM
	add_child(_subtitle)

	_game_name = _make_label(64, Color(1.0, 0.85, 0.4))
	_game_name.text = GAME_NAME
	_game_name.anchor_top = 1.0 - BAR_BOTTOM
	_game_name.modulate.a = 0.0
	add_child(_game_name)

	_hint = Label.new()
	_hint.name = "Hinweis"
	_hint.text = "Beliebige Taste = überspringen"
	_hint.modulate = Color(1, 1, 1, 0.55)
	_hint.add_theme_font_size_override("font_size", 16)
	_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_hint.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hint.offset_right = -16
	_hint.offset_bottom = -8
	add_child(_hint)

	_black = ColorRect.new()
	_black.color = Color.BLACK
	_black.modulate.a = 0.0
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(_black)


func _make_label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.anchor_right = 1.0
	label.anchor_bottom = 1.0
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 8)
	return label


## Eine Szene: Standbild bildfüllend oder (Szene 6) das Titelbild mit Rahmen.
func _build_scene(scene: Dictionary) -> Control:
	var root := Control.new()
	root.name = "Szene%d" % (_index + 1)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var path := image_path(scene["bild"])
	var texture: Texture2D = load(path) if path != "" else null
	if texture == null:
		push_warning("[Intro] Bild fehlt: %s" % scene["bild"])
	if scene["bild"] != "titel":
		root.add_child(_covering(texture))
		return root

	# Hintergrund: abgedunkelte, stark vergrößerte Kopie des Titelbilds
	var backdrop := _covering(texture)
	backdrop.modulate = Color(0.28, 0.32, 0.4)
	backdrop.anchor_left = -0.25
	backdrop.anchor_right = 1.25
	backdrop.anchor_top = -0.25
	backdrop.anchor_bottom = 1.25
	root.add_child(backdrop)

	# Mitte: das Titelbild auf volle Höhe zwischen den Balken, mit Eisrahmen
	var frame := PanelContainer.new()
	frame.name = "Titelrahmen"
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.85, 0.95, 1.0)
	style.set_border_width_all(6)
	style.border_color = Color(0.92, 0.98, 1.0)
	style.set_corner_radius_all(6)
	style.shadow_color = Color(0.5, 0.8, 1.0, 0.5)
	style.shadow_size = 18
	frame.add_theme_stylebox_override("panel", style)
	frame.anchor_left = 0.5
	frame.anchor_right = 0.5
	frame.anchor_top = BAR_TOP + 0.02
	frame.anchor_bottom = 1.0 - BAR_BOTTOM - 0.02
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(frame)

	var title := TextureRect.new()
	title.name = "Titelbild"
	title.texture = texture
	title.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	title.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	title.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.add_child(title)
	# Quadratisch: Breite = Höhe, mittig
	frame.resized.connect(func():
		var side := frame.size.y
		frame.offset_left = -side / 2.0
		frame.offset_right = side / 2.0)
	return root


func _covering(texture: Texture2D) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = texture
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	rect.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	return rect
