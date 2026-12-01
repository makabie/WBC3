extends SceneTree
## Automatischer Test der Battle-Cry-Arena (Paket 1: Karte, Leben, Runden,
## Frostring, Fisch-Kanone, Bots) und der modusneutralen Kern-Haken.
## Start: Godot_console.exe --headless --path . -s res://tests/test_arena.gd
##
## Der Modus läuft ohne Netzwerk (Host = dieser PC). Die Uhr wird von Hand
## weitergestellt: mode.tick() – genau wie im Physik-Tick des Modus.

const STEP := 0.05

var _fails := 0


func _initialize() -> void:
	await process_frame
	_test_registry()
	_test_hook_defaults()
	_test_input_compat()
	_test_spawn_points()
	_test_map_geometry()
	_test_shot_hits()
	_test_shot_walls()
	await _test_knockout()
	await _test_double_knockout()
	await _test_frost_ends_round()
	_test_damage_rules()
	_test_bots()
	await _test_face_aim()

	root.get_node("Network").players = {}
	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------------------
# Hilfen
# ---------------------------------------------------------------------------

## Arena mit `count` Walrossen, Runde 1 vorbereitet und gestartet. Die Uhr
## steht – die Tests stellen sie selbst mit mode.tick().
func _make_mode(count: int = 2, extra: Dictionary = {}) -> Node:
	var network: Node = root.get_node("Network")
	var players := {}
	var ids: Array[int] = []
	for i in count:
		players[i + 1] = {"name": "Walross %d" % (i + 1), "color": i}
		ids.append(i + 1)
	network.players = players
	root.get_node("Stats").reset(ids)
	var input_sync: Node = root.get_node("InputSync")
	input_sync.clear()
	var mode: Node = load("res://modes/arena/arena.tscn").instantiate()
	mode.settings = root.get_node("ModeRegistry").get_settings("arena")
	mode.settings["nachlauf"] = 0.05
	mode.settings.merge(extra, true)
	mode.player_ids = ids
	root.add_child(mode)
	mode.setup_mode()
	mode.prepare_round(1)
	mode.begin_round()
	# Ohne Physik-Bilder läuft nur, was die Tests selbst anstoßen
	mode.set_physics_process(false)
	for w in mode.herd.walruses.values():
		w.set_physics_process(false)
	mode.herd.set_physics_process(false)
	return mode


func _done(mode: Node) -> void:
	mode.end_round()
	mode.free()


## Signale des Modus mitschreiben.
func _record(mode: Node) -> Dictionary:
	var rec := {"points": [], "finished": [], "callouts": []}
	mode.points_awarded.connect(func(id, points, reason): rec["points"].append([id, points, reason]))
	mode.round_finished.connect(func(winner): rec["finished"].append(winner))
	mode.callout.connect(func(key): rec["callouts"].append(key))
	return rec


## Schüsse fliegen lassen, bis keiner mehr unterwegs ist.
func _fly(mode: Node) -> void:
	for i in 400:
		if mode.weapons.shots.is_empty():
			return
		mode.weapons.tick(1.0 / 60.0)


func _walrus(mode: Node, id: int) -> Node:
	return mode.herd.get_walrus(id)


# ---------------------------------------------------------------------------
# Kern
# ---------------------------------------------------------------------------

func _test_registry() -> void:
	print("Modus-Liste")
	var registry: Node = root.get_node("ModeRegistry")
	_check(registry.has_mode("arena"), "Arena steht in config/spielmodi.cfg")
	_check(registry.get_mode_ids()[0] == "eisscholle", "Eisscholle bleibt der erste Modus (Standard)")
	_check(ResourceLoader.exists(registry.get_scene_path("arena")), "Szene der Arena existiert")
	_check(registry.get_settings("arena").get("siege_fuer_match") == 3, "Arena: 3 Siege für das Match")


func _test_hook_defaults() -> void:
	print("GameMode-Haken (Standard)")
	var plain: Node = load("res://core/match/game_mode.gd").new()
	_check(plain.get_abilities().is_empty(), "get_abilities(): leer = Standard-Fähigkeiten")
	_check(plain.get_charge() == -1.0, "get_charge(): -1 = Taste-E-Balken")
	_check(plain.get_stat_columns() == [["Rausschubser", "rausschubser"], ["Selbst-Platscher", "selbst_platscher"]],
		"get_stat_columns(): Rausschubser und Selbst-Platscher")
	plain.free()
	var stats: Node = root.get_node("Stats")
	_check(stats.DEFAULTS.has("abschuesse") and stats.DEFAULTS.has("schaden"), "Stats kennt abschuesse und schaden")
	var floe: Node = load("res://modes/eisscholle/eisscholle.tscn").instantiate()
	_check(floe.get_stat_columns()[0][1] == "rausschubser", "Eisscholle behält ihre Statistik-Spalten")
	_check(floe.get_node("Herde").splash_on_death, "Herde: Platscher beim Ausscheiden ist Standard")
	floe.free()
	var w: Node = load("res://core/walrus/walrus.tscn").instantiate()
	_check(not w.face_aim, "Walross: Blick folgt standardmäßig der Laufrichtung")
	w.free()


func _test_input_compat() -> void:
	print("Eingaben")
	var input_sync: Node = root.get_node("InputSync")
	var old := {"dir": Vector2.RIGHT, "sprint": true, "tusk": false, "anchor": true}
	_check(input_sync._pack_buttons(old) == 5, "Alte Eingabe ohne fire/aim lässt sich packen")
	_check(input_sync._pack_buttons({"dir": Vector2.ZERO, "fire": true}) == 8, "fire = Bit 8")
	_check(input_sync.EMPTY_INPUT.has("aim") and input_sync.EMPTY_INPUT["fire"] == false, "EMPTY_INPUT hat aim und fire")
	input_sync.clear()
	input_sync._receive_input(Vector2.RIGHT, 8 | 1, Vector2(120, -40))
	var got: Dictionary = input_sync.get_input(0)
	_check(got.get("fire") == true and got.get("sprint") == true and got.get("aim") == Vector2(120, -40),
		"Host entpackt fire und Zielpunkt")
	input_sync.clear()
	input_sync._receive_input(Vector2.RIGHT, 8, Vector2(NAN, 0))
	input_sync._receive_input(Vector2(INF, 0), 0, Vector2.ZERO)
	_check(not input_sync._inputs.has(0), "Nicht endliche Werte werden verworfen")
	input_sync.clear()

	# Arena mit Eingaben ohne neue Schlüssel (Bots, alte Tests)
	var mode := _make_mode(2)
	input_sync.set_input(1, old)
	input_sync.set_input(2, {"dir": Vector2.ZERO, "sprint": false, "tusk": false, "anchor": false})
	for i in 5:
		mode.tick(STEP)
		_walrus(mode, 1)._physics_process(STEP)
	_check(mode.weapons.shots.is_empty(), "Ohne fire: kein Schuss")
	_done(mode)


# ---------------------------------------------------------------------------
# Karte
# ---------------------------------------------------------------------------

func _test_spawn_points() -> void:
	print("Startplätze")
	for count in range(2, 13):
		var map: Node = load("res://modes/arena/arena_map.gd").new()
		map.build(count, 1100.0, 60.0)
		var points: Array = map.spawn_points(count)
		var ok := points.size() == count
		for i in points.size():
			if not map.is_free(points[i], 30.0):
				ok = false
			for j in i:
				if points[i].distance_to(points[j]) < 2.0 * 30.0:
					ok = false
		_check(ok, "%d Spieler: Startplätze frei, im Feld, nicht überlappend" % count)
		_check(is_equal_approx(map.rect.size.x / map.rect.size.y, 16.0 / 9.0)
			and is_equal_approx(map.rect.size.x, 1100.0 + 60.0 * count), "%d Spieler: Arena 16:9, %d px breit" % [count, map.rect.size.x])
		map.free()


func _test_map_geometry() -> void:
	print("Karte")
	var map: Node = load("res://modes/arena/arena_map.gd").new()
	map.build(4, 1100.0, 60.0)
	var symmetric := true
	for b in map.blocks:
		var mirrored := Rect2(-b.end, b.size)
		var found := false
		for other in map.blocks:
			if other.is_equal_approx(mirrored):
				found = true
		symmetric = symmetric and found
	_check(symmetric, "Blöcke sind punktsymmetrisch")
	_check(map.hits_wall(Vector2(-300, 0), Vector2(300, 0)), "Quer durch die Mitte: Block im Weg")
	_check(not map.hits_wall(Vector2(-300, map.rect.position.y + 40), Vector2(300, map.rect.position.y + 40), 10.0),
		"Am oberen Rand entlang: frei")
	var t: float = map.wall_hit(Vector2(0, 0) + Vector2(-400, 0), Vector2(400, 0), 0.0)
	_check(t > 0.0 and t < 0.5, "wall_hit liefert den ersten Kontakt (%.2f)" % t)
	_check(map.hits_wall(Vector2.ZERO + Vector2(0, map.rect.position.y + 20), Vector2(0, map.rect.position.y - 50)),
		"Raus aus dem Feld = Wand")
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var free_ok := true
	for i in 50:
		if not map.is_free(map.random_free_point(40.0, rng), 40.0):
			free_ok = false
	_check(free_ok, "random_free_point liegt frei")
	var body: StaticBody2D = map.get_node("Waende")
	_check(body.get_child_count() == 4 + map.blocks.size(), "Wände und Blöcke sind Physik-Körper")
	map.free()


# ---------------------------------------------------------------------------
# Fisch-Kanone
# ---------------------------------------------------------------------------

func _test_shot_hits() -> void:
	print("Fisch-Kanone: Treffer")
	var mode := _make_mode(3)
	var a: Node = _walrus(mode, 1)
	var b: Node = _walrus(mode, 2)
	var c: Node = _walrus(mode, 3)
	var top: float = mode.map.rect.position.y + 60.0
	a.position = Vector2(-300, top)
	b.position = Vector2(0, top)
	c.position = Vector2(300, top)
	_check(mode.weapons.try_fire(a, b.position), "Schuss wird abgegeben")
	_check(not mode.weapons.try_fire(a, b.position), "Abklingzeit: kein zweiter Schuss sofort")
	_fly(mode)
	_check(mode.health[2] == 90.0, "Getroffener verliert 10 Leben (%s)" % mode.health[2])
	_check(mode.health[3] == 100.0, "Der Schuss endet beim ersten Treffer (dahinter: %s)" % mode.health[3])
	_check(mode.health[1] == 100.0, "Schütze bleibt heil")
	_check(root.get_node("Stats").get_value(1, "schaden") == 10, "Schaden wird gezählt")
	# Rückwärts und quer: der Schütze trifft sich nie selbst
	mode.weapons._cooldowns.clear()
	mode.weapons.try_fire(a, a.position + Vector2(-50, 0))
	_fly(mode)
	_check(mode.health[1] == 100.0, "Schuss in die Wand trifft nicht den Schützen")
	# Reichweite: weiter als 870 px kommt nichts an
	var map_left: float = mode.map.rect.position.x
	a.position = Vector2(map_left + 40, top)
	b.position = Vector2(map_left + 40 + 950, top)
	c.position = Vector2(map_left + 40, top + 400)
	mode.weapons._cooldowns.clear()
	mode.weapons.try_fire(a, b.position)
	_fly(mode)
	_check(mode.health[2] == 90.0, "Außer Reichweite: kein Treffer")
	_done(mode)


func _test_shot_walls() -> void:
	print("Fisch-Kanone: Wände")
	var mode := _make_mode(2)
	var a: Node = _walrus(mode, 1)
	var b: Node = _walrus(mode, 2)
	a.position = Vector2(-160, 0)
	b.position = Vector2(160, 0)
	_check(mode.map.hits_wall(a.position, b.position), "Mittlerer Block steht dazwischen")
	mode.weapons.try_fire(a, b.position)
	# Schnelle Schüsse dürfen nicht durch dünne Wände tunneln: großer Schritt
	mode.weapons.tick(0.4)
	_fly(mode)
	_check(mode.health[2] == 100.0, "Kein Treffer durch den Block")
	_check(mode.weapons.shots.is_empty(), "Schuss ist an der Wand verschwunden")
	_done(mode)


# ---------------------------------------------------------------------------
# Leben, Abschuss, Rundenende
# ---------------------------------------------------------------------------

func _test_knockout() -> void:
	print("Abschuss")
	var mode := _make_mode(2)
	var rec := _record(mode)
	var a: Node = _walrus(mode, 1)
	var b: Node = _walrus(mode, 2)
	var top: float = mode.map.rect.position.y + 60.0
	for i in 10:
		a.position = Vector2(-200, top)
		b.position = Vector2(100, top)
		mode.weapons._cooldowns.clear()
		mode.weapons.try_fire(a, b.position)
		_fly(mode)
		if i == 8:
			_check(b.alive and mode.health[2] == 10.0, "Nach 9 Treffern noch 10 Leben")
	_check(not b.alive and mode.health[2] == 0.0, "10 Treffer = Abschuss")
	_check(rec["points"] == [[1, 1, "Abschuss"]], "1 Punkt für den Abschuss (%s)" % [rec["points"]])
	var stats: Node = root.get_node("Stats")
	_check(stats.get_value(1, "abschuesse") == 1 and stats.get_value(1, "schaden") == 100,
		"Statistik: 1 Abschuss, 100 Schaden")
	mode.tick(STEP)
	_check(rec["finished"].is_empty(), "Nachlauf: Runde endet noch nicht sofort")
	mode.deal_damage(a, 50.0, 2, "Test")
	_check(mode.health[1] == 100.0, "Im Nachlauf gibt es keinen Schaden")
	await create_timer(0.3).timeout
	_check(rec["finished"] == [1], "Letztes Walross gewinnt die Runde (%s)" % [rec["finished"]])
	_check([1, 3, "Rundensieg"] in rec["points"], "3 Punkte für den Rundensieg")
	_check("letztes_walross" in rec["callouts"], "Ansager: letztes Walross")
	_check(not a.controls_enabled, "Steuerung nach dem Rundenende aus")
	# Neue Runde: alle wieder voll da
	mode.prepare_round(2)
	_check(mode.health[1] == 100.0 and mode.health[2] == 100.0 and _walrus(mode, 2).alive,
		"Neue Runde: alle leben mit vollen Lebenspunkten")
	_done(mode)


func _test_double_knockout() -> void:
	print("Doppel-K.-o.")
	var mode := _make_mode(2)
	var rec := _record(mode)
	mode.health[1] = 1.0
	mode.health[2] = 1.0
	var outside: float = mode.map.rect.size.x / 2.0 - 40.0
	_walrus(mode, 1).position = Vector2(-outside, 0)
	_walrus(mode, 2).position = Vector2(outside, 0)
	mode.elapsed = float(mode.get_setting("frost_ab", 60.0)) + 30.0
	mode.tick(0.5)
	_check(not _walrus(mode, 1).alive and not _walrus(mode, 2).alive, "Beide im selben Tick ausgeschaltet")
	await create_timer(0.3).timeout
	_check(rec["finished"] == [0], "Doppel-K.-o. = Unentschieden (%s)" % [rec["finished"]])
	_check(rec["points"].is_empty(), "Frost gibt niemandem Punkte")
	_done(mode)


func _test_frost_ends_round() -> void:
	print("Frostring")
	for count in [2, 5, 12]:
		var mode := _make_mode(count)
		var rec := _record(mode)
		var frost_start: float = mode.get_setting("frost_ab", 60.0)
		var ends_at := 0.0
		var hurt_early := false
		while mode.elapsed < 200.0 and not mode._finishing:
			mode.tick(STEP)
			if mode.elapsed < frost_start - 0.001:
				for id in mode.health:
					if mode.health[id] < 100.0:
						hurt_early = true
		ends_at = mode.elapsed
		_check(not hurt_early, "%d Spieler: vor Sekunde %d kein Frostschaden" % [count, frost_start])
		# Sichere Zone weg bei 105 s, danach 100 Leben ÷ 8 pro Sekunde
		_check(mode._finishing and ends_at <= 105.0 + 100.0 / 8.0 + 0.5,
			"%d Spieler: Runde endet durch den Frost (%.1f s)" % [count, ends_at])
		_check("sudden_death" in rec["callouts"], "%d Spieler: Ansager ruft beim Frost" % count)
		await create_timer(0.3).timeout
		_check(rec["finished"].size() == 1, "%d Spieler: round_finished genau einmal" % count)
		_done(mode)


func _test_damage_rules() -> void:
	print("Schadensregeln")
	var mode := _make_mode(3)
	var c: Node = _walrus(mode, 3)
	mode.deal_damage(c, 250.0, 1, "Test")
	_check(mode.health[3] == 0.0 and root.get_node("Stats").get_value(1, "schaden") == 100,
		"Schaden wird am Restleben gekappt")
	mode._gone[2] = true
	var a: Node = _walrus(mode, 1)
	mode.deal_damage(a, 100.0, 2, "Test")
	_check(root.get_node("Stats").get_value(2, "abschuesse") == 0, "Gegangene Verursacher zählen als 0")
	_done(mode)
	# Selbstschaden gibt keinen Punkt
	mode = _make_mode(3)
	var rec := _record(mode)
	mode.deal_damage(_walrus(mode, 1), 100.0, 1, "Test")
	_check(rec["points"].is_empty() and root.get_node("Stats").get_value(1, "schaden") == 0,
		"Selbst-Abschuss: kein Punkt, kein Schaden in der Statistik")
	# Gesperrte Waffen beim Ausrutschen und Ankern
	var b: Node = _walrus(mode, 2)
	_check(mode.can_use_weapons(b), "Normal: Waffen frei")
	b.slip_time = 0.5
	_check(not mode.can_use_weapons(b), "Beim Ausrutschen keine Waffen")
	b.slip_time = 0.0
	b.anchor_time = 0.3
	_check(not mode.can_use_weapons(b), "Beim Ankern keine Waffen")
	b.anchor_time = 0.0
	b.controls_enabled = false
	_check(not mode.can_use_weapons(b), "Ohne Steuerung keine Waffen")
	_done(mode)


func _test_bots() -> void:
	print("Bots")
	var mode := _make_mode(3)
	var a: Node = _walrus(mode, 1)
	var b: Node = _walrus(mode, 2)
	var c: Node = _walrus(mode, 3)
	var top: float = mode.map.rect.position.y + 60.0
	a.position = Vector2(-200, top)
	b.position = Vector2(100, top)
	c.position = Vector2(mode.map.rect.end.x - 60.0, mode.map.rect.end.y - 60.0)
	var input: Dictionary = mode.herd._bot_input(1)
	_check(input.get("aim") == b.position, "Bot zielt auf den nächsten Gegner")
	_check(input.get("fire") == true, "Bot feuert bei freier Sicht unter 500 px")
	b.position = Vector2(500, top)
	a.position = Vector2(-300, top)
	input = mode.herd._bot_input(1)
	_check(input.get("fire") == false, "Über 500 px: kein Feuer")
	a.position = Vector2(-160, 0)
	b.position = Vector2(160, 0)
	input = mode.herd._bot_input(1)
	_check(input.get("fire") == false, "Block im Weg: kein Feuer")
	# Bot-Eingabe läuft über den Host-Tick bis zum Schuss
	a.position = Vector2(-200, top)
	b.position = Vector2(100, top)
	root.get_node("InputSync").set_input(1, mode.herd._bot_input(1))
	mode.tick(STEP)
	_check(mode.weapons.shots.size() == 1, "Bot-Schuss kommt im Tick an")
	_done(mode)


func _test_face_aim() -> void:
	print("Zielen")
	var mode := _make_mode(2)
	var a: Node = _walrus(mode, 1)
	var input_sync: Node = root.get_node("InputSync")
	_check(a.face_aim, "Arena: Blick folgt der Maus")
	a.position = Vector2(0, mode.map.rect.position.y + 100.0)
	input_sync.set_input(1, {"dir": Vector2.ZERO, "sprint": false, "tusk": false, "anchor": false,
		"aim": a.position + Vector2(0, 200), "fire": false})
	for i in 30:
		a._physics_process(STEP)
	_check(absf(angle_difference(a.facing, PI / 2.0)) < 0.05, "Im Stehen dreht das Walross zum Zielpunkt")
	a.slip_time = 1.0
	input_sync.set_input(1, {"dir": Vector2.ZERO, "sprint": false, "tusk": false, "anchor": false,
		"aim": a.position + Vector2(-200, 0), "fire": false})
	var before: float = a.facing
	a._physics_process(STEP)
	_check(is_equal_approx(a.facing, before), "Beim Ausrutschen dreht es nicht")
	_done(mode)


func _check(ok: bool, text: String) -> void:
	print(("  ok    " if ok else "  FEHLER ") + text)
	if not ok:
		_fails += 1
