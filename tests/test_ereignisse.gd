extends SceneTree
## Automatischer Test der Zufallsevents (Orca, Schneesturm, Robbenparade).
## Start: Godot_console.exe --headless --path . -s res://tests/test_ereignisse.gd
##
## Der Modus „Eisscholle“ läuft ohne Netzwerk (Host = dieser PC). Die Zeit
## wird von Hand weitergestellt: elapsed setzen, dann events.tick() – genau
## wie im Physik-Tick des Modus.

const IDS := ["orca", "schneesturm", "robben"]
const FLOES := ["klassisch", "donut", "treibeis"]
const STEP := 0.05

var _fails := 0


func _initialize() -> void:
	await process_frame
	_test_switches()
	_test_schedule()
	for floe_id in FLOES:
		_test_orca(floe_id)
		_test_storm(floe_id)
		await _test_seals(floe_id)
	_test_core_survives()
	_test_finishing()
	_test_same_picture()

	root.get_node("Network").players = {}
	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------------------
# Hilfen
# ---------------------------------------------------------------------------

## Modus mit `count` Walrossen und der Scholle floe_id, Runde vorbereitet.
## Die Uhr steht (_running = false) – die Tests stellen sie selbst.
func _make_mode(floe_id: String, extra: Dictionary = {}, count: int = 3, seed_value: int = 1) -> Node:
	var network: Node = root.get_node("Network")
	var players := {}
	var ids: Array[int] = []
	for i in count:
		players[i + 1] = {"name": "Walross %d" % (i + 1), "color": i}
		ids.append(i + 1)
	network.players = players
	root.get_node("Stats").reset(ids)
	var mode: Node = load("res://modes/eisscholle/eisscholle.tscn").instantiate()
	mode.settings = root.get_node("ModeRegistry").get_settings("eisscholle")
	mode.settings["scholle"] = floe_id
	mode.settings.merge(extra, true)
	mode.player_ids = ids
	root.add_child(mode)
	mode.setup_mode()
	mode.events.rng.seed = seed_value
	mode.prepare_round(1)
	return mode


## Uhr bis `until` (elapsed) weiterstellen, wie der Host im Physik-Tick.
func _run(mode: Node, until: float) -> void:
	while mode.elapsed < until - 0.0001:
		mode.elapsed += STEP
		mode.floe.set_time(mode.elapsed)
		mode.events.tick(STEP)


## Ein bestimmtes Event jetzt starten (Parameter wie beim Host ausgelost),
## danach lost der Host keine weiteren aus.
func _start(mode: Node, id: String) -> Node2D:
	var director: Node = mode.events
	var probe: Node2D = director.EVENT_SCRIPTS[id].new()
	probe.setup(director, {}, mode.elapsed)
	var params: Dictionary = probe.make_params()
	probe.free()
	director._start_event(id, mode.elapsed, params)
	director.next_start = INF # in diesen Tests kein weiteres Event auslosen
	return director.current


func _done(mode: Node) -> void:
	mode.end_round()
	mode.free()


# ---------------------------------------------------------------------------
# Schalter und Ablauf
# ---------------------------------------------------------------------------

func _test_switches() -> void:
	print("Schalter")
	var mode := _make_mode("klassisch", {"zufallsevents": false})
	_run(mode, 90.0)
	_check(mode.events.history.is_empty(), "Zufallsevents aus: in 90 s kein Event (%d)" % mode.events.history.size())
	_done(mode)
	for id in IDS:
		var seen := {}
		for round_seed in 4:
			mode = _make_mode("klassisch", {"event_" + id: false}, 3, round_seed + 10)
			_run(mode, 89.0)
			for entry in mode.events.history:
				seen[entry[0]] = true
			_done(mode)
		_check(not seen.has(id), "%s aus: erscheint nie (gesehen: %s)" % [id, seen.keys()])
		_check(seen.size() == 2, "Die anderen beiden kommen weiter (%s)" % [seen.keys()])


func _test_schedule() -> void:
	print("Ablauf")
	var gaps_ok := true
	var first_ok := true
	var repeat := false
	var all_seen := {}
	var min_gap := INF
	var max_gap := 0.0
	for round_seed in 12:
		var mode := _make_mode(FLOES[round_seed % 3], {}, 3 + round_seed % 6, round_seed + 100)
		var announcements := []
		mode.announcement.connect(func(text, _d): announcements.append(text))
		# Nie zwei zugleich: Ein Event endet erst, wenn seine Zeit um ist
		var overlap := false
		var running: Node2D = null
		while mode.elapsed < 89.0:
			_run(mode, mode.elapsed + STEP)
			if running and mode.events.current != running:
				if running.time() < running.duration():
					overlap = true
			running = mode.events.current
		_check(not overlap, "Seed %d: nie zwei Events zugleich" % round_seed)
		var history: Array = mode.events.history
		_check(announcements.size() == history.size(), "Seed %d: jedes Event wird angesagt" % round_seed)
		if history.is_empty() or history[0][1] < 16.0 - STEP or history[0][1] > 24.0 + STEP:
			first_ok = false
		for i in history.size():
			all_seen[history[i][0]] = true
			if i == 0:
				continue
			var gap: float = history[i][1] - history[i - 1][1]
			min_gap = minf(min_gap, gap)
			max_gap = maxf(max_gap, gap)
			if gap < 16.0 - STEP or gap > 24.0 + STEP:
				gaps_ok = false
			if history[i][0] == history[i - 1][0]:
				repeat = true
		_done(mode)
	_check(first_ok, "Erstes Event nach 16–24 s")
	_check(gaps_ok, "Abstand zwischen zwei Events 16–24 s (%.1f … %.1f)" % [min_gap, max_gap])
	_check(not repeat, "Nie zweimal dasselbe hintereinander")
	_check(all_seen.size() == 3, "Alle drei Events kommen vor (%s)" % [all_seen.keys()])


# ---------------------------------------------------------------------------
# Die drei Events auf allen Schollen
# ---------------------------------------------------------------------------

func _test_orca(floe_id: String) -> void:
	print("Orca auf %s" % floe_id)
	var mode := _make_mode(floe_id)
	mode.elapsed = 20.0
	var orca := _start(mode, "orca")
	var island := int(orca.params["island"])
	var edge: Vector2 = orca.edge_position()
	_check(island >= 0 and not mode.floe.is_core(edge), "Ziel ist ein Randpunkt außerhalb des Kerns")
	if floe_id == "treibeis":
		_check(island != 0, "Treibeis: Die Kern-Insel wird nicht angegriffen")
	var inward: Vector2 = edge - orca._outward() * 20.0
	_check(mode.floe.is_on_ice(inward), "Vor dem Biss ist dort Eis")
	_run(mode, 20.0 + orca.WARNING - 0.2)
	_check(mode.floe.islands[island]["bites"].is_empty(), "Vorwarnung: %.1f s lang kein Biss" % orca.WARNING)
	_run(mode, 20.0 + orca.WARNING + 0.1)
	_check(mode.floe.islands[island]["bites"].size() == 1, "Nach der Vorwarnung: ein Biss")
	inward = mode.floe.islands[island]["center"] + orca.params["local"] - orca._outward() * 20.0
	_check(not mode.floe.is_on_ice(inward), "Der Biss ist Wasser")
	_run(mode, 20.0 + orca.duration() + 0.1)
	_check(mode.events.current == null, "Event ist nach %.1f s vorbei" % orca.duration())
	_check(mode.floe.islands[island]["bites"].size() == 1, "Genau ein Biss")
	# Ab dem Sudden Death kommt kein Orca mehr
	mode._sudden_death = true
	var probe: Node2D = mode.events.EVENT_SCRIPTS["orca"].new()
	probe.setup(mode.events, {}, mode.elapsed)
	_check(not probe.can_start(), "Im Sudden Death kein Orca")
	probe.free()
	_done(mode)


func _test_storm(floe_id: String) -> void:
	print("Schneesturm auf %s" % floe_id)
	var mode := _make_mode(floe_id)
	mode.elapsed = 20.0
	var storm := _start(mode, "schneesturm")
	var walruses: Array = mode.herd.get_alive_walruses()
	_run(mode, 20.0 + storm.WARNING - 0.2)
	_check(walruses.all(func(w): return w.wind == Vector2.ZERO), "Vorwarnung: noch kein Wind")
	_run(mode, 20.0 + storm.WARNING + 0.5)
	var expected: Vector2 = storm.direction() * storm.WIND_SPEED
	_check(walruses.all(func(w): return w.wind.is_equal_approx(expected)),
		"Wind mit %d px/s in die ausgeloste Richtung" % storm.WIND_SPEED)
	_check(storm.z_index == 15, "Sturm-Ebene über den Walrossen, unter den Möwen")
	_run(mode, 20.0 + storm.WARNING + storm.WIND_TIME + 0.1)
	_check(walruses.all(func(w): return w.wind == Vector2.ZERO), "Nach %d s ist der Wind weg" % storm.WIND_TIME)
	# Reset mitten im Sturm
	mode.elapsed = 50.0
	_start(mode, "schneesturm")
	_run(mode, 53.0)
	_check(walruses.all(func(w): return w.wind != Vector2.ZERO), "Zweiter Sturm weht")
	mode._reset_round("")
	_check(walruses.all(func(w): return w.wind == Vector2.ZERO), "Reset: Wind verschwindet")
	_check(mode.events.current == null, "Reset: kein Event mehr")
	_done(mode)


func _test_seals(floe_id: String) -> void:
	print("Robbenparade auf %s" % floe_id)
	var mode := _make_mode(floe_id)
	mode.elapsed = 20.0
	var seals := _start(mode, "robben")
	var w: RigidBody2D = mode.herd.get_walrus(1)
	var other: RigidBody2D = mode.herd.get_walrus(2)
	# Walross 1 mitten auf die Bahn stellen, Walross 2 hat es zuletzt geschubst
	var spot: Vector2 = seals.direction() * 60.0
	w.position = spot
	w.mark_touch(2)
	other.position = seals.direction().orthogonal() * 400.0
	var length: float = seals.params["length"]
	_check(length > 2.0 * mode.floe.extent(), "Bahn reicht über die ganze Scholle")
	_check(seals.seal_positions(seals.WARNING - 0.1).is_empty(), "Vorwarnung: noch keine Robbe")
	_run(mode, 20.0 + seals.WARNING)
	_check(not seals._last_push.has(1), "Vorwarnung: kein Stoß")
	# Robben laufen gerade durch die Mitte
	var mid: float = seals.WARNING + length / 2.0 / seals.SPEED
	var first: Vector2 = seals.seal_positions(mid)[0]
	_check(first.length() < 1.0, "Erste Robbe kommt durch die Mitte")
	_check(seals.seal_positions(mid).size() == seals.COUNT, "Fünf Robben hintereinander")
	var push_times := []
	while mode.events.current != null:
		var before: float = seals._last_push.get(1, -1.0)
		_run(mode, mode.elapsed + STEP)
		if seals._last_push.get(1, -1.0) != before:
			push_times.append(seals._last_push[1])
	_check(not push_times.is_empty(), "Robben schubsen das Walross auf der Bahn (%d Stöße)" % push_times.size())
	var spaced := true
	for i in range(1, push_times.size()):
		if push_times[i] - push_times[i - 1] < seals.PUSH_COOLDOWN - 0.001:
			spaced = false
	_check(spaced, "Höchstens ein Stoß alle %.1f s pro Walross" % seals.PUSH_COOLDOWN)
	_check(w.last_touched_by == 2, "Letzter Schubser bleibt stehen (Robbe = ID 0)")
	_check(not seals._last_push.has(2), "Walross neben der Bahn bleibt unberührt")
	await physics_frame
	await physics_frame
	_check(w.linear_velocity.length() > 50.0, "Der Stoß bewegt das Walross (%.0f px/s)" % w.linear_velocity.length())
	_done(mode)


## Bisse lassen den Kern stehen; ohne beißbaren Rand kein Orca.
func _test_core_survives() -> void:
	print("Kern ist unzerstörbar")
	for floe_id in FLOES:
		var mode := _make_mode(floe_id)
		var floe: Node2D = mode.floe
		for i in floe.islands.size():
			floe.add_bite(i, Vector2.ZERO, 5000.0)
		var core_ok := true
		var rest_gone := true
		for x in range(-800, 801, 20):
			for y in range(-800, 801, 20):
				var p := Vector2(x, y)
				if floe.is_core(p) and not floe.is_on_ice(p):
					core_ok = false
				if not floe.is_core(p) and floe.is_on_ice(p):
					rest_gone = false
		_check(core_ok, "%s: Kern bleibt Eis" % floe_id)
		_check(rest_gone, "%s: alles andere ist weggebissen" % floe_id)
		var probe: Node2D = mode.events.EVENT_SCRIPTS["orca"].new()
		probe.setup(mode.events, {}, 0.0)
		_check(not probe.can_start(), "%s: Nur noch Kern → kein Orca" % floe_id)
		probe.free()
		_done(mode)


## Steht der Sieger fest, wirkt kein Event mehr.
func _test_finishing() -> void:
	print("Rundenende")
	var mode := _make_mode("klassisch")
	mode.elapsed = 20.0
	var storm := _start(mode, "schneesturm")
	_run(mode, 20.0 + storm.WARNING + 0.5)
	mode._finishing = true
	_run(mode, mode.elapsed + 0.2)
	_check(mode.herd.get_alive_walruses().all(func(w): return w.wind == Vector2.ZERO),
		"Nach dem Rundenende kein Wind mehr")
	mode._finishing = false
	_done(mode)


## Gleiche Parameter und Zeit → auf jedem PC dasselbe Bild.
func _test_same_picture() -> void:
	print("Alle PCs zeichnen dasselbe")
	var a := _make_mode("treibeis")
	var params := {"angle": 1.234, "length": 1500.0}
	a.elapsed = 30.0
	a.events._start_event("robben", 25.0, params)
	var seals_a: Array = a.events.current.seal_positions(a.events.current.time())
	var edge_a: Dictionary = a.floe.edge_point(2.0)
	a.floe.add_bite(edge_a["island"], edge_a["local"], 75.0)
	var grid_a := _ice_grid(a.floe)
	_done(a)
	var b := _make_mode("treibeis", {}, 3, 999)
	b.elapsed = 30.0
	b.events._start_event("robben", 25.0, params)
	var seals_b: Array = b.events.current.seal_positions(b.events.current.time())
	var edge_b: Dictionary = b.floe.edge_point(2.0)
	b.floe.add_bite(edge_b["island"], edge_b["local"], 75.0)
	_check(seals_a == seals_b and not seals_a.is_empty(), "Robben stehen an derselben Stelle")
	_check(edge_a == edge_b, "Randpunkt des Orcas ist derselbe")
	_check(grid_a == _ice_grid(b.floe), "Nach dem Biss ist überall dasselbe Eis")
	_done(b)


func _ice_grid(floe: Node2D) -> PackedByteArray:
	var result := PackedByteArray()
	for x in range(-700, 701, 10):
		for y in range(-700, 701, 10):
			result.append(1 if floe.is_on_ice(Vector2(x, y)) else 0)
	return result


func _check(condition: bool, text: String) -> void:
	print(("  ✓ " if condition else "  ✗ ") + text)
	if not condition:
		_fails += 1
