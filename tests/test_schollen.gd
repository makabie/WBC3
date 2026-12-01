extends SceneTree
## Automatischer Test der Schollen (Insel-Modell, Klassisch, Donut, Treibeis).
## Start: Godot_console.exe --headless --path . -s res://tests/test_schollen.gd

## Grundmaße wie in config/spielmodi.cfg
const RADIUS_BASE := 260.0
const RADIUS_PER_PLAYER := 28.0
const CORE := 150.0
## Körperradius eines Walrosses (core/walrus/walrus.tscn)
const WALRUS_RADIUS := 26.0
## Treibeis-Werte wie in config/spielmodi.cfg
const GAP_START := 40.0
const GAP_MAX := 110.0
const DRIFT := 2.0

var _fails := 0
var _floe_script: GDScript
var _layouts: GDScript
var _walrus_scene: PackedScene


func _initialize() -> void:
	await process_frame
	_floe_script = load("res://modes/eisscholle/ice_floe.gd")
	_layouts = load("res://modes/eisscholle/floe_layouts.gd")
	_walrus_scene = load("res://core/walrus/walrus.tscn")

	_test_classic_unchanged()
	_test_donut()
	_test_spawns()
	_test_sudden_death()
	_test_bot_home()
	_test_layouts()
	_test_deterministic()
	_test_drift_layout()
	_test_drift_over_time()
	_test_drift_spawns()
	_test_drift_sinking()
	await _test_ice_carries()
	await _test_jump()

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
	for id in ["klassisch", "donut", "treibeis"]:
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
	_check(seen.has("klassisch") and seen.has("donut") and seen.has("treibeis") and seen.size() == 3,
		"Zufall lost Klassisch, Donut und Treibeis aus")
	_check(_layouts.display_name("treibeis") == "Treibeis", "Anzeigename Treibeis")
	_check(_layouts.display_name("donut") == "Der Donut", "Anzeigename")


## Zwei Schollen mit gleicher Aktionsfolge sind überall gleich.
func _test_deterministic() -> void:
	print("Gleich auf allen PCs")
	for id in ["klassisch", "donut", "treibeis"]:
		var a := _make(id, 7)
		var b := _make(id, 7)
		# Gleiche Zeit → gleiche Lage (b kommt über Zwischenschritte dorthin)
		b.set_time(5.0)
		b.set_time(12.5)
		a.set_time(12.5)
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


func _make_drift(players: int, t: float = 0.0) -> Node2D:
	var floe: Node2D = _floe_script.new()
	floe.build(_layouts.create("treibeis", _radius(players), CORE,
		{"gap_start": GAP_START, "drift": DRIFT, "gap_max": GAP_MAX}))
	floe.set_time(t)
	root.add_child(floe)
	return floe


## Größter Spalt zwischen benachbarten Inseln (Mitte–außen und außen–außen).
func _largest_gap(floe: Node2D) -> float:
	var result := 0.0
	for k in range(1, 7):
		result = maxf(result, floe.gap_between(0, k))
		result = maxf(result, floe.gap_between(k, k % 6 + 1))
	return result


func _smallest_gap(floe: Node2D) -> float:
	var result := INF
	for k in range(1, 7):
		result = minf(result, floe.gap_between(0, k))
		result = minf(result, floe.gap_between(k, k % 6 + 1))
	return result


func _test_drift_layout() -> void:
	print("Treibeis: Layout")
	for players in [2, 12]:
		var floe := _make_drift(players)
		var r := maxf(120.0, 0.32 * _radius(players))
		_check(floe.islands.size() == 7, "%d Spieler: sieben Inseln" % players)
		var same_size := true
		for island in floe.islands:
			if not is_equal_approx(island["radius"], r):
				same_size = false
		_check(same_size, "%d Spieler: alle Inseln haben r = max(120, 0,32 · R) = %.0f" % [players, r])
		var middle: Dictionary = floe.islands[0]
		_check(middle["center"] == Vector2.ZERO and is_equal_approx(middle["core"], middle["radius"]),
			"%d Spieler: mittlere Insel ist ganz Kern" % players)
		var singles := true
		for k in range(1, 7):
			var count := 0
			for s in floe.segments:
				if s["island"] == k:
					count += 1
					if not (s["inner"] == 0.0 and is_equal_approx(s["end"] - s["start"], TAU)):
						singles = false
			if count != 1:
				singles = false
		_check(singles and floe.segments.size() == 6, "%d Spieler: jede Außeninsel ist ein Vollkreis-Segment" % players)
		_check(floe.jump_by_sprint, "%d Spieler: Sprung per Sprint aktiv" % players)
		floe.free()
	var classic := _make("klassisch", 4)
	_check(not classic.jump_by_sprint, "Klassisch: kein Sprung per Sprint")
	classic.free()


## Lage zu t = 0 / 35 / 90 s, Spalt nie über 110 px, Kamera bleibt ruhig.
func _test_drift_over_time() -> void:
	print("Treibeis: Drift")
	var floe := _make_drift(6)
	var extent_start: float = floe.extent()
	_check(absf(_smallest_gap(floe) - GAP_START) < 0.01 and absf(_largest_gap(floe) - GAP_START) < 0.01,
		"t = 0 s: alle Spalten %.0f px" % GAP_START)
	_check(floe.island_velocity(1).is_equal_approx(Vector2.UP * DRIFT), "t = 0 s: Außeninsel treibt mit 2 px/s nach außen")
	_check(floe.island_velocity(0) == Vector2.ZERO, "Die mittlere Insel treibt nicht")
	floe.set_time(10.0)
	_check(absf(_largest_gap(floe) - (GAP_START + 20.0)) < 0.01, "t = 10 s: Spalt %.0f px" % (GAP_START + 20.0))
	floe.set_time(35.0)
	_check(absf(_smallest_gap(floe) - GAP_MAX) < 0.01 and absf(_largest_gap(floe) - GAP_MAX) < 0.01,
		"t = 35 s: alle Spalten %.0f px" % GAP_MAX)
	_check(floe.island_velocity(1) == Vector2.ZERO, "t = 35 s: Inseln treiben nicht mehr")
	var ok := true
	for t in range(0, 181, 5):
		floe.set_time(float(t))
		if _largest_gap(floe) > GAP_MAX + 0.01:
			ok = false
	floe.set_time(90.0)
	_check(ok and absf(_largest_gap(floe) - GAP_MAX) < 0.01, "t = 90 s (und bis 180 s): Spalt höchstens %.0f px" % GAP_MAX)
	_check(is_equal_approx(floe.extent(), extent_start), "Ausdehnung hängt nicht von der Zeit ab (Kamera bleibt ruhig)")
	var outer: Dictionary = floe.islands[1]
	_check(is_equal_approx(floe.extent(), outer["center"].length() + outer["radius"]),
		"Ausdehnung = ganz ausgetriebene Außeninsel")
	_check(floe.is_on_ice(outer["center"]) and floe.island_at(outer["center"]) == 1, "Eis wandert mit der Insel")
	var in_gap := Vector2(0, -floe.islands[0]["radius"] - GAP_MAX / 2.0)
	_check(not floe.is_on_ice(in_gap), "Im Spalt ist Wasser")
	_check(floe.ice_velocity_at(in_gap) == Vector2.ZERO, "Wasser bewegt nichts")
	floe.free()


## Bis 6 Spieler je einer pro Außeninsel, darüber zwei pro Insel, 40 px neben der Mitte.
func _test_drift_spawns() -> void:
	print("Treibeis: Startplätze")
	var single_ok := true
	for players in range(2, 7):
		var floe := _make_drift(players)
		var used := {}
		for p in floe.spawn_points(players):
			var island: int = floe.island_at(p)
			if island <= 0 or used.has(island) or not p.is_equal_approx(floe.islands[island]["center"]):
				single_ok = false
			used[island] = true
		floe.free()
	_check(single_ok, "2–6 Spieler: je einer in der Mitte einer eigenen Außeninsel")
	var floe2 := _make_drift(2)
	var two: Array = floe2.spawn_points(2)
	_check(floe2.island_at(two[0]) == 1 and floe2.island_at(two[1]) == 4, "2 Spieler: gegenüberliegende Inseln")
	floe2.free()
	var pair_ok := true
	for players in range(7, 13):
		var floe := _make_drift(players)
		var per_island := {}
		for p in floe.spawn_points(players):
			var island: int = floe.island_at(p)
			per_island[island] = per_island.get(island, []) + [p]
		if per_island.has(0) or per_island.has(-1) or per_island.size() != 6:
			pair_ok = false
		for island in per_island:
			var points: Array = per_island[island]
			var center: Vector2 = floe.islands[island]["center"] if island >= 0 else Vector2.ZERO
			if points.size() == 2:
				if absf(points[0].distance_to(center) - 40.0) > 0.01 or absf(points[1].distance_to(center) - 40.0) > 0.01:
					pair_ok = false
			elif points.size() != 1:
				pair_ok = false
		floe.free()
	_check(pair_ok, "7–12 Spieler: reihum zwei pro Außeninsel, 40 px neben der Mitte")


## Außeninseln versinken ganz, die mittlere bleibt; Bots meiden Versunkenes.
func _test_drift_sinking() -> void:
	print("Treibeis: Versinken")
	var floe := _make_drift(6, 40.0)
	var candidates: Array = floe.outermost_intact_segments()
	_check(candidates.size() == 6, "Sechs Außeninseln können versinken")
	var first: int = candidates[0]
	var island: int = floe.segments[first]["island"]
	var center: Vector2 = floe.islands[island]["center"]
	floe.set_segment_state(first, 2)
	_check(not floe.is_on_ice(center) and not floe.is_on_ice(center + Vector2(50, 0)), "Versunkene Insel ist Wasser")
	var home: Dictionary = floe.bot_home(center)
	_check(home["center"] != center, "Bots suchen sich eine andere Insel")
	for i in floe.intact_segments():
		floe.set_segment_state(i, 2)
	_check(floe.is_on_ice(Vector2.ZERO) and floe.is_on_ice(Vector2(floe.islands[0]["radius"] - 2.0, 0)),
		"Sudden Death: die mittlere Insel bleibt")
	_check(floe.outermost_intact_segments().is_empty(), "Sudden Death: keine Außeninsel mehr")
	floe.free()


## Ein echtes Walross auf treibendem Eis wird mitgenommen (Kraft, kein Positionssprung).
func _test_ice_carries() -> void:
	print("Treibeis: Mitnehmen")
	var w := _spawn_walrus(Vector2(5000, 5000), 0.0)
	w.ice_velocity = Vector2(60, 0)
	await _physics_frames(240)
	_check(absf(w.linear_velocity.x - 60.0) < 6.0 and absf(w.linear_velocity.y) < 1.0,
		"Walross übernimmt die Eis-Geschwindigkeit (%.1f px/s)" % w.linear_velocity.x)
	w.ice_velocity = Vector2.ZERO
	await _physics_frames(240)
	_check(w.linear_velocity.length() < 6.0, "Ruhendes Eis bremst wieder ab")
	w.free()


## Ein echtes Walross überquert den größten Spalt mit Sprint, ohne fällt es.
func _test_jump() -> void:
	print("Treibeis: Sprung")
	var floe := _make_drift(6, 90.0)
	var gap: float = floe.gap_between(0, 1)
	var middle_r: float = floe.islands[0]["radius"]
	var start := Vector2(0, -(middle_r - 5.0))
	_check(absf(gap - GAP_MAX) < 0.01, "Spalt zur oberen Insel ist der größte (%.0f px)" % gap)

	# Mit Sprint: aus dem Stand am Rand nach oben
	var w := _spawn_walrus(start, -PI / 2)
	await physics_frame
	w._start_sprint()
	var fell := await _run_falls(w, floe, 120)
	_check(not fell and floe.island_at(w.position) == 1 and floe.is_on_ice(w.position),
		"Mit Sprint: landet auf der Außeninsel (y = %.0f)" % w.position.y)
	w.free()

	# Ohne Sprint: einfach hinüberlaufen
	w = _spawn_walrus(start, -PI / 2)
	w.controls_enabled = true
	var input_sync: Node = root.get_node("InputSync")
	input_sync.set_input(w.peer_id, {"dir": Vector2.UP, "sprint": false, "tusk": false, "anchor": false})
	fell = await _run_falls(w, floe, 180)
	_check(fell, "Ohne Sprint: fällt in den Spalt")
	input_sync.clear()
	w.free()

	# Auf der klassischen Scholle trägt ein Sprint nicht über Wasser
	var classic := _make("klassisch", 6)
	w = _spawn_walrus(Vector2(0, -(_radius(6) - 5.0)), -PI / 2)
	await physics_frame
	w._start_sprint()
	fell = await _run_falls(w, classic, 60)
	_check(fell, "Klassisch: Sprint ins Wasser = Platsch")
	w.free()
	classic.free()
	floe.free()


## Physik laufen lassen und wie der Modus prüfen, ob das Walross fällt.
func _run_falls(w: Node, floe: Node2D, frames: int) -> bool:
	for i in frames:
		await physics_frame
		if floe.falls_into_water(w.position, w.sprint_time > 0.0):
			return true
	return false


func _spawn_walrus(pos: Vector2, facing: float) -> Node:
	var w: Node = _walrus_scene.instantiate()
	w.position = pos
	w.setup(900, 0, facing, true)
	root.add_child(w)
	return w


func _physics_frames(count: int) -> void:
	for i in count:
		await physics_frame


func _check(condition: bool, text: String) -> void:
	print(("  ✓ " if condition else "  ✗ ") + text)
	if not condition:
		_fails += 1
