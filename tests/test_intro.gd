extends SceneTree
## Automatischer Test des Intros.
## Start: Godot_console.exe --headless --path . -s res://tests/test_intro.gd
##
## Prüft: Hauptszene ist das Intro, Gesamtdauer 30–45 s, alle Bilder und Texte
## vorhanden, Szene 6 nutzt assets/titelbild.png, die Kamerafahrt zeigt nie einen
## Rand, Test-Argumente und --headless überspringen das Intro, --intro erzwingt
## es. Ein Tastendruck führt ins Hauptmenü, F11 und Tastenwiederholungen nicht.
## Das Hauptmenü zeigt das Titelbild, das auch Programmsymbol ist.
##
## Szenen werden erst zur Laufzeit geladen (sie nutzen die Autoloads).

const TEST_DIR := "user://test_intro/"
const INTRO_SCENE := "res://ui/intro.tscn"
const MENU_SCENE := "res://ui/main_menu.tscn"
const TITLE_IMAGE := "res://assets/titelbild.png"

var _fails := 0


func _initialize() -> void:
	# Autoloads sind hier noch nicht garantiert fertig → einen Frame warten
	await process_frame
	var settings: Node = root.get_node("Settings")
	DirAccess.make_dir_recursive_absolute(TEST_DIR)
	settings.path = TEST_DIR + "einstellungen.cfg"
	settings.base_dir = TEST_DIR
	settings.reload()

	var intro_script: GDScript = load("res://ui/intro.gd")
	_test_project()
	_test_content(intro_script)
	_test_arguments(intro_script)
	_test_camera(intro_script)
	await _test_headless_goes_to_menu()
	await _test_full_run()
	await _test_skip()

	# Aufräumen
	root.get_node("LanDiscovery").stop_search()
	root.get_node("Network").leave()
	root.get_node("Announcer").stop()
	root.get_node("Music").stop()
	if current_scene:
		current_scene.queue_free()
	await create_timer(0.5).timeout # Audio-Server gibt Wiedergaben verzögert frei
	DirAccess.remove_absolute(TEST_DIR + "einstellungen.cfg")
	DirAccess.remove_absolute(TEST_DIR)
	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


func _test_project() -> void:
	print("Projekt")
	_check(ProjectSettings.get_setting("application/run/main_scene") == INTRO_SCENE,
		"Hauptszene ist das Intro")
	_check(ProjectSettings.get_setting("application/config/icon") == TITLE_IMAGE,
		"Programmsymbol ist das Titelbild")
	var image: Texture2D = load(TITLE_IMAGE)
	_check(image != null and image.get_width() == 554 and image.get_height() == 554,
		"Titelbild ist da (554 × 554)")
	var menu: Control = load(MENU_SCENE).instantiate()
	var title: TextureRect = menu.get_node("%Titelbild")
	_check(title.texture != null and title.texture.resource_path == TITLE_IMAGE,
		"Hauptmenü zeigt das Titelbild")
	menu.free()


func _test_content(intro_script: GDScript) -> void:
	print("Bilder, Texte, Dauer")
	var scenes: Array = intro_script.SCENES
	_check(scenes.size() == 6, "sechs Szenen")
	var announcer: Node = root.get_node("Announcer")
	for i in scenes.size():
		var scene: Dictionary = scenes[i]
		var path: String = intro_script.image_path(scene["bild"])
		_check(path != "" and load(path) is Texture2D, "Szene %d: Bild %s vorhanden" % [i + 1, scene["bild"]])
		_check(announcer.get_text(scene["text"]) != "", "Szene %d: Text %s vorhanden" % [i + 1, scene["text"]])
		_check(intro_script.scene_duration(scene) >= announcer.get_length(scene["text"]),
			"Szene %d: dauert mindestens so lange wie die Stimme" % (i + 1))
	for i in 5:
		_check(ResourceLoader.exists("res://assets/intro/bild_%d.svg" % (i + 1)),
			"eigenes Bild assets/intro/bild_%d.svg" % (i + 1))
	_check(intro_script.image_path(scenes[-1]["bild"]) == TITLE_IMAGE, "Szene 6 nutzt das Titelbild")
	var total: float = intro_script.total_duration()
	_check(total >= 30.0 and total <= 45.0, "Gesamtdauer %.1f s liegt zwischen 30 und 45 s" % total)


func _test_arguments(intro_script: GDScript) -> void:
	print("Start-Argumente")
	_check(intro_script.should_play(PackedStringArray(), false), "normaler Start: Intro läuft")
	_check(not intro_script.should_play(PackedStringArray(), true), "--headless: direkt ins Menü")
	_check(not intro_script.should_play(PackedStringArray(["--name=Horst", "--host"]), false),
		"Test-Argumente: direkt ins Menü")
	_check(not intro_script.should_play(PackedStringArray(["--bot"]), false), "--bot: direkt ins Menü")
	_check(intro_script.should_play(PackedStringArray(["--intro", "--screenshot=a.png"]), false),
		"--intro erzwingt das Intro, auch mit --screenshot")
	_check(intro_script.should_play(PackedStringArray(["--intro"]), true), "--intro auch mit --headless")


func _test_camera(intro_script: GDScript) -> void:
	print("Kamerafahrt")
	var size := Vector2(1280, 720)
	var ok := true
	var zooms_ok := true
	for scene: Dictionary in intro_script.SCENES:
		for step in 11:
			var rect: Rect2 = intro_script.camera_rect(scene, step / 10.0, size)
			# Bild deckt die Fläche immer ganz
			if rect.position.x > 0.01 or rect.position.y > 0.01 or rect.end.x < size.x - 0.01 or rect.end.y < size.y - 0.01:
				ok = false
		var limit := 1.08 if scene["bild"] == "titel" else 1.15
		for z: float in scene["zoom"]:
			if z < 1.0 or z > limit + 0.0001:
				zooms_ok = false
	_check(ok, "kein sichtbarer Rand während der Fahrt")
	_check(zooms_ok, "Zoom 100–115 %, beim Titelbild höchstens 108 %")
	var scene: Dictionary = intro_script.SCENES[0]
	_check(intro_script.camera_rect(scene, 0.0, size) != intro_script.camera_rect(scene, 1.0, size),
		"die Kamera bewegt sich")


## Ohne force_play (Test läuft --headless): sofort ins Hauptmenü.
func _test_headless_goes_to_menu() -> void:
	print("Ohne Fenster")
	var intro: Control = _start_intro(false)
	await process_frame
	await process_frame
	_check(_in_menu(), "--headless: direkt ins Hauptmenü")
	_check(not is_instance_valid(intro) or intro.is_queued_for_deletion(), "Intro ist weg")
	await _leave_menu()


func _test_full_run() -> void:
	print("Ganzer Ablauf")
	var intro: Control = _start_intro(true)
	await process_frame
	var music: Node = root.get_node("Music")
	_check(intro.current_scene() == 0, "beginnt mit Szene 1")
	_check(music.current_track() == "intro" or not ResourceLoader.exists("res://assets/music/intro.wav"),
		"Musik „intro“ läuft")
	_check(intro.get_node("Hinweis").text == "Beliebige Taste = überspringen", "Hinweis zum Überspringen")
	var seen: Array[int] = [intro.current_scene()]
	var time := 0.0
	while not intro.is_leaving() and time < 60.0:
		intro.advance(0.1)
		time += 0.1
		if seen[-1] != intro.current_scene():
			seen.append(intro.current_scene())
	_check(seen == [0, 1, 2, 3, 4, 5], "alle sechs Szenen nacheinander (gesehen: %s)" % [seen])
	_check(time >= 30.0 and time <= 45.5, "Intro endet nach %.1f s" % time)
	var title: TextureRect = intro.find_child("Titelbild", true, false)
	_check(title != null and title.texture != null and title.texture.resource_path == TITLE_IMAGE,
		"endet mit dem Titelbild")
	await create_timer(1.2).timeout
	_check(_in_menu(), "danach Hauptmenü")
	await _leave_menu()


func _test_skip() -> void:
	print("Überspringen")
	var intro: Control = _start_intro(true)
	await process_frame
	_press(KEY_A)
	_check(not intro.is_leaving(), "Taste gleich nach dem Start zählt noch nicht")
	intro.advance(1.0)
	_press(KEY_F11)
	_check(not intro.is_leaving(), "F11 überspringt nicht")
	var echo := _key(KEY_SPACE)
	echo.echo = true
	root.push_input(echo)
	_check(not intro.is_leaving(), "Tastenwiederholung überspringt nicht")
	_press(KEY_SPACE)
	_check(intro.is_leaving(), "Leertaste überspringt")
	_check(not root.get_node("Announcer").is_speaking(), "Stimme verstummt")
	_check(not root.get_node("Music").is_playing(), "Musik wird angehalten")
	await create_timer(0.6).timeout
	_check(_in_menu(), "Tastendruck führt ins Hauptmenü")
	await _leave_menu()

	print("Überspringen mit der Maus")
	intro = _start_intro(true)
	await process_frame
	intro.advance(0.5)
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = true
	root.push_input(click)
	_check(intro.is_leaving(), "Mausklick überspringt")
	await create_timer(0.6).timeout
	_check(_in_menu(), "Mausklick führt ins Hauptmenü")
	await _leave_menu()


# ---------------------------------------------------------------------------
# Hilfen
# ---------------------------------------------------------------------------

func _start_intro(force: bool) -> Control:
	var intro: Control = load(INTRO_SCENE).instantiate()
	intro.force_play = force
	root.add_child(intro)
	current_scene = intro
	return intro


func _in_menu() -> bool:
	return current_scene != null and current_scene.scene_file_path == MENU_SCENE


func _leave_menu() -> void:
	root.get_node("LanDiscovery").stop_search()
	if current_scene:
		current_scene.queue_free()
		current_scene = null
	await process_frame


func _key(keycode: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	event.physical_keycode = keycode
	event.pressed = true
	return event


func _press(keycode: Key) -> void:
	root.push_input(_key(keycode))


func _check(ok: bool, text: String) -> void:
	print("  %s %s" % ["✓" if ok else "✗ FEHLER:", text])
	if not ok:
		_fails += 1
