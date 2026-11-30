extends SceneTree
## Automatischer Test der Schollen (Insel-Modell, Klassisch, Donut).
## Start: Godot_console.exe --headless --path . -s res://tests/test_schollen.gd

## Grundmaße wie in config/spielmodi.cfg
const RADIUS_BASE := 260.0
const RADIUS_PER_PLAYER := 28.0
const CORE := 150.0
## Körperradius eines Walrosses (core/walrus/walrus.tscn)
const WALRUS_RADIUS := 26.0

var _fails := 0
var _floe_script: GDScript
var _layouts: GDScript


func _initialize() -> void:
	await process_frame
	_floe_script = load("res://modes/eisscholle/ice_floe.gd")
	_layouts = load("res://modes/eisscholle/floe_layouts.gd")

	_test_classic_unchanged()
	_test_donut()
	_test_spawns()
	_test_sudden_death()
	_test_bot_home()
	_test_layouts()
	_test_deterministic()

	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


func _radius(players: int) -> float:
	return RADIUS_BASE + RADIUS_PER_PLAYER * players


func _make(id: String, players: int) -> Node2D:
	var floe: Node2D = _floe_script.new()
	floe.build(_layouts.create(id, _radius(players), CORE))
	root.add_child(floe)
	return floe


## Klassische Scholle: gleiche Segmente und Startplätze wie vor dem Insel-Modell.
func _test_classic_unchanged() -> void:
	print("Klassisch wie bisher")
	var all_same := true
	var spawns_same := true
	for players in range(2, 13):
		var floe := _make("klassisch", players)
		var old := _old_segments(_radius(players), CORE)
		if floe.segments.size() != old.size():
			all_same = false
		else:
			for i in old.size():
				for key in old[i]:
					if not is_equal_approx(float(floe.segments[i][key]), float(old[i][key])):
						all_same = false
		var points: Array = floe.spawn_points(players)
		for i in players:
			var expected := Vector2.from_angle(TAU * i / players - PI / 2) * _radius(players) * 0.75
			if not points[i].is_equal_approx(expected):
				spawns_same = false
		if not is_equal_approx(floe.extent(), _radius(players)):
			all_same = false
		floe.free()
	_check(all_same, "Segmente und Ausdehnung sind dieselben wie zuvor (2–12 Spieler)")
	_check(spawns_same, "Startplätze sind dieselben wie zuvor (2–12 Spieler)")


## So hat IceFloe.build(radius, core_radius) die Segmente bisher gebaut.
func _old_segments(radius: float, core_radius: float) -> Array:
	var result := []
	var ring_count := ceili((radius - core_radius) / 70.0)
	for ring in ring_count:
		var inner := core_radius + ring * (radius - core_radius) / ring_count
		var outer := core_radius + (ring + 1) * (radius - core_radius) / ring_count
		var count := maxi(6, roundi(TAU * outer / 150.0))
		for i in count:
			result.append({"ring": ring, "inner": inner, "outer": outer,
				"start": TAU * i / count, "end": TAU * (i + 1) / count, "state": 0})
	return result


func _test_donut() -> void:
	print("Donut")
	var floe := _make("donut", 4)
	var island: Dictionary = floe.islands[0]
	var radius := _radius(4) + 60.0
	var hole: float = island["hole"]
	_check(is_equal_approx(island["radius"], radius), "Radius = Grundradius + 60")
	_check(is_equal_approx(hole, 0.28 * radius), "Loch = 0,28 · Radius")
	_check(is_equal_approx(island["core"], hole + 110.0), "Kernring 110 px breit")
	_check(not floe.is_on_ice(Vector2.ZERO), "Die Mitte ist Wasser")
	_check(not floe.is_on_ice(Vector2(hole - 2.0, 0)), "Das Loch ist Wasser")
	_check(floe.island_at(Vector2.ZERO) == -1, "Das Loch gehört zu keiner Insel")
	_check(floe.is_on_ice(Vector2(0, hole + 5.0)), "Der Kernring ist Eis")
	_check(floe.is_on_ice(Vector2(radius - 5.0, 0)), "Der Außenrand ist Eis")
	_check(not floe.is_on_ice(Vector2(radius + 5.0, 0)), "Außerhalb ist Wasser")
	_check(floe.segment_at(Vector2(0, hole + 5.0)) == -1, "Im Kernring liegt kein Segment")
	_check(is_equal_approx(floe.extent(), radius), "Ausdehnung = Außenradius")
	var all_outside := true
	for s in floe.segments:
		if s["inner"] < island["core"] - 0.01:
			all_outside = false
	_check(all_outside, "Alle Segmente liegen außerhalb des Kernrings")
	floe.free()


## Startplätze für 2–12 Spieler auf Eis und überlappungsfrei.
func _test_spawns() -> void:
	print("Startplätze")
	for id in ["klassisch", "donut"]:
		var ok := true
		for players in range(2, 13):
			var floe := _make(id, players)
			var points: Array = floe.spawn_points(players)
			if points.size() != players:
				ok = false
			for i in points.size():
				# Das ganze Walross steht auf Eis
				for k in 8:
					if not floe.is_on_ice(points[i] + Vector2.from_angle(TAU * k / 8) * WALRUS_RADIUS):
						ok = false
				for j in range(i + 1, points.size()):
					if points[i].distance_to(points[j]) < 2.0 * WALRUS_RADIUS + 10.0:
						ok = false
			floe.free()
		_check(ok, "%s: 2–12 Walrosse stehen auf Eis, ohne sich zu überlappen" % id)


## Sudden Death: alle Segmente brechen, der Kern bleibt.
func _test_sudden_death() -> void:
	print("Sudden Death")
	for id in ["klassisch", "donut"]:
		var floe := _make(id, 6)
		for i in floe.intact_segments():
			floe.set_segment_state(i, 2)
		var island: Dictionary = floe.islands[0]
		var in_core: Vector2 = Vector2.from_angle(1.0) * (island["hole"] + island["core"]) / 2.0
		var outside_core: Vector2 = Vector2.from_angle(1.0) * (island["core"] + 20.0)
		_check(floe.is_on_ice(in_core), "%s: Kern übersteht den Sudden Death" % id)
		_check(not floe.is_on_ice(outside_core), "%s: Außerhalb des Kerns ist dann Wasser" % id)
		_check(floe.outermost_intact_segments().is_empty(), "%s: Kein heiles Segment mehr" % id)
		floe.free()


## Bots: beim Donut ist der sichere Bereich die Ringmitte, nicht das Loch.
func _test_bot_home() -> void:
	print("Bot-Heimatpunkt")
	var donut := _make("donut", 4)
	var island: Dictionary = donut.islands[0]
	var middle: float = (island["hole"] + island["radius"]) / 2.0
	var home: Dictionary = donut.bot_home(Vector2(30, 0))
	_check(home["center"].is_equal_approx(Vector2(middle, 0)), "Donut: nächster Punkt der Ringmitte")
	_check(donut.is_on_ice(home["center"]), "Donut: Heimatpunkt liegt auf Eis")
	_check(home["radius"] < (island["radius"] - island["hole"]) / 2.0, "Donut: sicherer Bereich bleibt im Ring")
	donut.free()
	var classic := _make("klassisch", 4)
	home = classic.bot_home(Vector2(300, 100))
	_check(home["center"] == Vector2.ZERO and is_equal_approx(home["radius"], _radius(4) * 0.55),
		"Klassisch: Mitte und 55 % des Radius wie bisher")
	classic.free()


func _test_layouts() -> void:
	print("Layouts")
	_check(_layouts.create("zufall", 300.0, CORE)["id"] == "klassisch", "„zufall“ selbst baut die klassische Scholle")
	_check(_layouts.create("quatsch", 300.0, CORE)["id"] == "klassisch", "Unbekannte ID → klassisch")
	var seen := {}
	for i in 200:
		seen[_layouts.pick_random()] = true
	_check(seen.has("klassisch") and seen.has("donut") and seen.size() == 2, "Zufall lost Klassisch und Donut aus")
	_check(_layouts.display_name("donut") == "Der Donut", "Anzeigename")


## Zwei Schollen mit gleicher Aktionsfolge sind überall gleich.
func _test_deterministic() -> void:
	print("Gleich auf allen PCs")
	for id in ["klassisch", "donut"]:
		var a := _make(id, 7)
		var b := _make(id, 7)
		for i in [3, 11, 0, 25, 7]:
			a.set_segment_state(i, 2)
			b.set_segment_state(i, 2)
		var same: bool = a.segments.size() == b.segments.size()
		for x in range(-800, 801, 20):
			for y in range(-800, 801, 20):
				if a.is_on_ice(Vector2(x, y)) != b.is_on_ice(Vector2(x, y)):
					same = false
		_check(same, "%s: gleiches Eis auf dem ganzen Raster" % id)
		a.free()
		b.free()


func _check(condition: bool, text: String) -> void:
	print(("  ✓ " if condition else "  ✗ ") + text)
	if not condition:
		_fails += 1
