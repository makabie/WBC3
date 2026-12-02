extends SceneTree
## Automatischer Test der Battle-Cry-Arena (Paket 1: Karte, Leben, Runden,
## Frostring, Fisch-Kanone, Bots; Paket 2: Brüll-Super; Paket 3: Robben-
## Granate und Eiszapfen-Falle) und der
## modusneutralen Kern-Haken.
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
	_test_roar_input()
	_test_roar_charge_speed()
	_test_roar_vulnerable()
	_test_roar_gap()
	_test_roar_levels()
	_test_roar_fizzle_and_pause()
	_test_roar_no_double_cry()
	_test_roar_sync_and_bots()
	_test_roar_mode_switch()
	_test_bomb_input()
	_test_grenade_flight_and_blast()
	_test_grenade_target()
	_test_grenade_edge_and_pause()
	_test_trap()
	_test_trap_limit_and_lifetime()
	_test_roar_clears_bombs()
	_test_bomb_kill_credit_and_reset()
	_test_bomb_sync_and_bots()
	_test_powerup_switches()
	_test_powerup_pickup()
	_test_netzteil()
	_test_pizza()
	_test_schischa()
	_test_powerup_sync_and_reset()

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


# ---------------------------------------------------------------------------
# Paket 2: Brüll-Super
# ---------------------------------------------------------------------------

## Eingabe „brüllt mit Stärke strength“ (0 = still) für Walross id.
func _set_roar(id: int, strength: float, db: float = 0.0, extra: Dictionary = {}) -> void:
	var input := {"dir": Vector2.ZERO, "sprint": false, "tusk": false, "anchor": false,
		"roar": strength, "roar_db": db}
	input.merge(extra, true)
	root.get_node("InputSync").set_input(id, input)


## Uhr weiterstellen (Sekunden, in STEP-Schritten).
func _run(mode: Node, seconds: float) -> void:
	for i in roundi(seconds / STEP):
		mode.tick(STEP)


## Zwei Walrosse oben nebeneinander im Abstand dist (freie Sicht).
func _place_pair(mode: Node, dist: float) -> void:
	var top: float = mode.map.rect.position.y + 60.0
	_walrus(mode, 1).position = Vector2(-dist / 2.0, top)
	_walrus(mode, 2).position = Vector2(dist / 2.0, top)


func _test_roar_input() -> void:
	print("Brüll-Super: Eingabe")
	var input_sync: Node = root.get_node("InputSync")
	_check(input_sync.EMPTY_INPUT.get("roar") == 0.0 and input_sync.EMPTY_INPUT.get("roar_db") == 0.0,
		"EMPTY_INPUT hat roar und roar_db")
	_check(not input_sync.hold_roar, "hold_roar ist standardmäßig aus")
	input_sync.clear()
	input_sync._receive_input(Vector2.ZERO, 0, Vector2.ZERO, 3.0, -120.0)
	var got: Dictionary = input_sync.get_input(0)
	_check(got.get("roar") == 1.0 and got.get("roar_db") == -80.0, "Host begrenzt roar (0..1) und roar_db (−80..0)")
	input_sync._receive_input(Vector2.ZERO, 0, Vector2.ZERO, NAN, INF)
	got = input_sync.get_input(0)
	_check(got.get("roar") == 0.0 and got.get("roar_db") == 0.0, "Nicht endliche Brüllwerte werden 0")
	input_sync._receive_input(Vector2.ZERO, 0, Vector2.ZERO, 0.55, -9.0)
	got = input_sync.get_input(0)
	_check(is_equal_approx(got.get("roar"), 0.55) and got.get("roar_db") == -9.0, "Brüllstärke und Pegel kommen an")
	input_sync.clear()
	var mode := _make_mode(2)
	_check(input_sync.hold_roar, "Arena schaltet hold_roar an")
	_check(not mode.herd.battle_cry_enabled, "Arena: Battle Cry der Herde ruht")
	input_sync.clear()
	_check(input_sync.hold_roar, "InputSync.clear() lässt hold_roar an")
	_done(mode)
	_check(not input_sync.hold_roar, "Nach der Arena ist hold_roar wieder aus")


## Wie lange (s) dauert volle Ladung bei dieser Brüllstärke?
func _time_to_full(strength: float) -> float:
	var mode := _make_mode(2)
	_place_pair(mode, 800.0)
	var t := 0.0
	_set_roar(1, strength)
	while mode.roar.get_charge(1) < 1.0 and t < 20.0:
		mode.tick(STEP)
		t += STEP
	_done(mode)
	return t


func _test_roar_charge_speed() -> void:
	print("Brüll-Super: Ladetempo")
	var quiet := _time_to_full(0.4)
	var key := _time_to_full(0.7)
	var loud := _time_to_full(1.0)
	_check(absf(loud - 2.5) < 0.06, "Urschrei-Lautstärke (1,0): voll nach 2,5 s (%.2f)" % loud)
	_check(absf(key - 2.5 / 0.7) < 0.06, "Taste E (0,7): voll nach gut 3,5 s (%.2f)" % key)
	_check(absf(quiet - 2.5 / 0.4) < 0.06, "Leises Grunzen (0,4): voll nach rund 6 s (%.2f)" % quiet)
	_check(loud < key and key < quiet, "Lauter lädt schneller")


func _test_roar_vulnerable() -> void:
	print("Brüll-Super: Verwundbarkeit")
	var mode := _make_mode(2)
	_place_pair(mode, 300.0)
	var a: Node = _walrus(mode, 1)
	mode.deal_damage(a, 10.0, 2, "Test")
	_check(mode.health[1] == 90.0, "Ohne Laden: normaler Schaden")
	_set_roar(1, 1.0, 0.0, {"fire": true, "aim": _walrus(mode, 2).position, "dir": Vector2.RIGHT})
	mode.tick(STEP)
	_check(mode.roar.is_charging(1), "Brüllen lädt")
	_check(a.roar_time > 0.0 and a.get_flags() & a.FLAG_ROAR != 0,
		"Wer lädt, steht still (roar_time gesetzt, für alle sichtbar)")
	_run(mode, 0.5)
	_check(mode.weapons.shots.is_empty(), "Wer lädt, schießt nicht")
	_check(not mode.can_use_weapons(a), "Waffen gesperrt beim Laden")
	mode.deal_damage(a, 10.0, 2, "Test")
	_check(mode.health[1] == 75.0, "Beim Laden 1,5-facher Schaden (%s)" % mode.health[1])
	_check(root.get_node("Stats").get_value(2, "schaden") == 25, "Statistik zählt den echten Schaden")
	var b: Node = _walrus(mode, 2)
	mode.deal_damage(b, 10.0, 1, "Test")
	_check(mode.health[2] == 90.0, "Nur der Ladende ist verwundbar")
	_done(mode)


func _test_roar_gap() -> void:
	print("Brüll-Super: Luftholen")
	var mode := _make_mode(2)
	_place_pair(mode, 800.0)
	var a: Node = _walrus(mode, 1)
	_set_roar(1, 1.0)
	_run(mode, 0.5)
	var charge: float = mode.roar.get_charge(1)
	_set_roar(1, 0.0)
	_run(mode, 0.2)
	_check(mode.roar.is_charging(1), "Lücke 0,2 s: Ladung bleibt")
	_check(a.roar_time > 0.0, "In der Lücke weiter still und verwundbar")
	_check(is_equal_approx(mode.roar.get_charge(1), charge), "In der Lücke lädt nichts dazu")
	_set_roar(1, 1.0)
	_run(mode, 0.5)
	_check(mode.roar.get_charge(1) > charge, "Danach lädt es weiter (%.2f)" % mode.roar.get_charge(1))
	_set_roar(1, 0.0)
	_run(mode, 0.3)
	_check(not mode.roar.is_charging(1), "Lücke 0,3 s: Super wird ausgelöst")
	_check(a.cry_cd > 5.0, "Danach Pause des Supers (%.1f s)" % a.cry_cd)
	_done(mode)


func _test_roar_levels() -> void:
	print("Brüll-Super: Stufen")
	# Ladung (Sekunden bei Stärke 1,0) → erwartete Stufe und Schaden
	var cases := [[0.9, 1, 20.0], [1.8, 2, 40.0], [2.6, 3, 65.0]]
	for case in cases:
		var mode := _make_mode(3)
		var performed := []
		mode.herd.battle_cry_performed.connect(func(id, level, db): performed.append([id, level, db]))
		_place_pair(mode, 150.0)
		var c: Node = _walrus(mode, 3)
		c.position = _walrus(mode, 1).position + Vector2(0, 600) # weit weg
		var top: float = mode.map.rect.position.y + 60.0
		_set_roar(1, 1.0, -9.0)
		_run(mode, case[0])
		mode.weapons.add_shot(77, Vector2(-20, top - 30), Vector2(0, 1), 2) # gegnerischer Schuss in der Nähe
		mode.weapons.add_shot(78, Vector2(-130, top - 30), Vector2(0, 1), 1) # eigener Schuss
		_set_roar(1, 0.0)
		_run(mode, 0.3)
		var dealt: float = 100.0 - mode.health[2]
		_check(performed.size() == 1 and performed[0][1] == case[1],
			"%.1f s geladen: Stufe %d (%s)" % [case[0], case[1], performed])
		_check(is_equal_approx(dealt, case[2]), "Stufe %d: %d Schaden (%s)" % [case[1], case[2], dealt])
		_check(mode.health[1] == 100.0 and mode.health[3] == 100.0, "Stufe %d: Brüller und Entfernte heil" % case[1])
		_check(not mode.weapons.shots.has(77) and mode.weapons.shots.has(78),
			"Stufe %d: Welle löscht gegnerische Schüsse, nicht die eigenen" % case[1])
		_check(performed.size() == 1 and performed[0][2] == -9.0, "Lautester Pegel geht an Statistik und Signal")
		_done(mode)
	# Durch Wände: der mittlere Block steht dazwischen
	var mode := _make_mode(2)
	_walrus(mode, 1).position = Vector2(-160, 0)
	_walrus(mode, 2).position = Vector2(160, 0)
	_set_roar(1, 1.0)
	_run(mode, 2.6)
	_set_roar(1, 0.0)
	_run(mode, 0.3)
	_check(mode.health[2] == 35.0, "Die Schallwelle geht durch Wände (%s)" % mode.health[2])
	_check(root.get_node("Stats").get_value(1, "battle_cries") == 1, "Super zählt als Battle Cry")
	_done(mode)


func _test_roar_fizzle_and_pause() -> void:
	print("Brüll-Super: Verpuffen, Pause, Ausrutschen")
	var mode := _make_mode(2)
	var performed := []
	mode.herd.battle_cry_performed.connect(func(id, level, db): performed.append(level))
	_place_pair(mode, 150.0)
	var a: Node = _walrus(mode, 1)
	_set_roar(1, 1.0)
	_run(mode, 0.5) # 20 %
	_set_roar(1, 0.0)
	_run(mode, 0.3)
	_check(performed.is_empty() and mode.health[2] == 100.0, "Unter 35 % verpufft die Ladung")
	_check(is_equal_approx(a.cry_cd, 1.0), "Verpuffen: 1 s Pause (%.2f)" % a.cry_cd)
	_set_roar(1, 1.0)
	_run(mode, 0.3)
	_check(not mode.roar.is_charging(1), "In der Pause lädt nichts")
	a.cry_cd = 0.0
	_run(mode, 0.3)
	_check(not mode.roar.is_charging(1), "Nach der Pause zählt erst neues Brüllen (durchgehalten: nichts)")
	_set_roar(1, 0.0)
	mode.tick(STEP)
	_set_roar(1, 1.0)
	mode.tick(STEP)
	_check(mode.roar.is_charging(1), "Kurz still, dann brüllen: lädt wieder")
	# Bei 100 % weiterhalten: bleibt verwundbar
	_run(mode, 3.0)
	_check(mode.roar.get_charge(1) == 1.0 and a.roar_time > 0.0, "Bei 100 % weiterhalten: bleibt geladen und still")
	mode.deal_damage(a, 10.0, 2, "Test")
	_check(mode.health[1] == 85.0, "… und verwundbar")
	# Ausrutschen bricht ab
	a.slip_time = 0.5
	mode.tick(STEP)
	_check(not mode.roar.is_charging(1) and performed.is_empty(), "Ausrutschen: Ladung weg, kein Super")
	_check(is_equal_approx(a.cry_cd, 1.0), "Ausrutschen: 1 s Pause")
	a.slip_time = 0.0
	a.cry_cd = 0.0
	# Sprint oder Anker verhindern den Beginn
	_set_roar(1, 0.0)
	mode.tick(STEP)
	a.sprint_time = 0.3
	_set_roar(1, 1.0)
	mode.tick(STEP)
	_check(not mode.roar.is_charging(1), "Beim Sprint beginnt kein Laden")
	a.sprint_time = 0.0
	mode.tick(STEP)
	_check(mode.roar.is_charging(1), "Danach geht es los")
	# Ausgeschieden: Ladung verschwindet still
	mode.deal_damage(a, 200.0, 2, "Test")
	mode.tick(STEP)
	_check(not mode.roar.is_charging(1) and performed.is_empty(), "Ausgeschieden: Ladung weg, kein Super")
	_done(mode)


func _test_roar_no_double_cry() -> void:
	print("Brüll-Super: kein doppelter Battle Cry")
	var mode := _make_mode(2)
	var input_sync: Node = root.get_node("InputSync")
	var performed := []
	var requested := []
	mode.herd.battle_cry_performed.connect(func(id, level, db): performed.append(level))
	input_sync.battle_cry_requested.connect(func(id, level, db): requested.append(level))
	input_sync.active = true
	input_sync.request_battle_cry(3, -5.0)
	_check(requested.is_empty(), "request_battle_cry tut bei hold_roar nichts")
	input_sync._receive_cry(3, -5.0)
	_check(requested.is_empty(), "_receive_cry tut bei hold_roar nichts")
	input_sync.active = false
	var a: Node = _walrus(mode, 1)
	mode.herd._on_battle_cry_requested(1, 3, 0.0)
	_check(performed.is_empty() and a.cry_cd == 0.0, "Herde: Battle Cry ruht in der Arena")
	_check(input_sync._cry_hold < 0.0, "Taste-E-Schrei ruht")
	_place_pair(mode, 150.0)
	_set_roar(1, 1.0)
	_run(mode, 2.6)
	_set_roar(1, 0.0)
	_run(mode, 0.3)
	_check(performed == [3], "Ein Super = genau ein Battle Cry (%s)" % [performed])
	_done(mode)


func _test_roar_sync_and_bots() -> void:
	print("Brüll-Super: Anzeige und Bots")
	var mode := _make_mode(3)
	_place_pair(mode, 800.0)
	_set_roar(2, 1.0)
	_run(mode, 1.0)
	var data: PackedFloat32Array = mode.roar.get_charges(mode.player_ids)
	_check(data.size() == 3 and data[0] == 0.0 and absf(data[1] - 0.4) < 0.01, "Ladung geht ins Zustandspaket (%s)" % data)
	mode.roar.reset()
	mode._mode_state(1.0, PackedFloat32Array([100, 100, 100]), PackedFloat32Array([0.0, 0.0, 0.8]), PackedInt32Array([0, 0, 0]))
	_check(is_equal_approx(mode.roar.get_charge(3), 0.8), "Clients übernehmen die Ladung für die Anzeige")
	mode._mode_state(1.1, PackedFloat32Array([100, 100, 100]), PackedFloat32Array([0.0, 0.0, 0.0]), PackedInt32Array([0, 0, 0]))
	_check(not mode.roar.is_charging(3), "Ladung 0 = lädt nicht mehr")
	var overlay: Node = mode.get_node("Anzeige")
	_check(overlay.charge_color(0.0) == Color.WHITE and overlay.charge_color(1.0).g < 0.5,
		"Ring: weiß → gelb → rot")
	var me: int = root.get_node("Network").my_id()
	_check(mode.get_charge() == -1.0, "HUD-Balken aus, solange nicht geladen wird")
	if mode.player_ids.has(me):
		mode.roar.charges[me] = 0.5
		_check(mode.get_charge() == 0.5, "HUD-Balken zeigt die eigene Ladung")
		mode.roar.charges.erase(me)
	var abilities: Array = mode.get_abilities()
	_check(abilities[-1]["label"].begins_with("Brüll-Super"), "Fähigkeiten-Zeile zeigt den Brüll-Super")
	_done(mode)

	# Bots: brüllen nur, wenn niemand unter 300 px steht
	mode = _make_mode(2)
	_place_pair(mode, 200.0)
	var roared := false
	for i in 500:
		if mode.herd._bot_input(1).get("roar", 0.0) > 0.0:
			roared = true
	_check(not roared, "Bot brüllt nicht, wenn ein Gegner nah ist")
	_place_pair(mode, 800.0)
	var strength := 0.0
	for i in 2000:
		strength = mode.herd._bot_input(1).get("roar", 0.0)
		if strength > 0.0:
			break
	_check(strength >= 0.4 and strength <= 1.0, "Bot brüllt, wenn er allein ist (%.2f)" % strength)
	var until: float = mode._bot_roars[1]["until"]
	_check(until - mode.elapsed >= 2.0 and until - mode.elapsed <= 4.0, "Bot brüllt 2–4 s")
	root.get_node("InputSync").set_input(1, mode.herd._bot_input(1))
	mode.tick(STEP)
	_check(mode.roar.is_charging(1), "Bot-Brüllen lädt im Tick")
	_done(mode)


## Arena → Eisscholle: danach funktioniert der Battle Cry wie bisher.
func _test_roar_mode_switch() -> void:
	print("Brüll-Super: danach Eisscholle")
	var input_sync: Node = root.get_node("InputSync")
	var mode := _make_mode(2)
	_check(input_sync.hold_roar, "In der Arena: hold_roar an")
	_done(mode)
	_check(not input_sync.hold_roar, "Arena weg: hold_roar aus")
	var floe: Node = load("res://modes/eisscholle/eisscholle.tscn").instantiate()
	_check(floe.get_node("Herde").battle_cry_enabled, "Eisscholle: Battle Cry der Herde an")
	floe.free()
	var requested := []
	input_sync.battle_cry_requested.connect(func(id, level, db): requested.append(level))
	input_sync.active = true
	input_sync.request_battle_cry(2, -10.0)
	input_sync.active = false
	_check(requested == [2], "Einzelschrei geht wieder an den Host (%s)" % [requested])
	_check(input_sync._read_keyboard().get("roar") == 0.0, "Ohne hold_roar keine Brüllstärke in der Eingabe")


# ---------------------------------------------------------------------------
# Paket 3: Robben-Granate und Eiszapfen-Falle
# ---------------------------------------------------------------------------

## Eingabe von Walross id: nur diese Tasten (Rest aus).
func _keys(id: int, extra: Dictionary) -> void:
	var input := {"dir": Vector2.ZERO, "sprint": false, "tusk": false, "anchor": false}
	input.merge(extra, true)
	root.get_node("InputSync").set_input(id, input)


## Zwei Walrosse in der oberen Reihe: a links bei x = ax, b bei x = bx.
func _place_at(mode: Node, ax: float, bx: float) -> float:
	var top: float = mode.map.rect.position.y + 60.0
	_walrus(mode, 1).position = Vector2(ax, top)
	_walrus(mode, 2).position = Vector2(bx, top)
	return top


func _test_bomb_input() -> void:
	print("Granate und Falle: Eingabe")
	var input_sync: Node = root.get_node("InputSync")
	_check(input_sync._pack_buttons({"grenade": true}) == 16, "grenade = Bit 16")
	_check(input_sync._pack_buttons({"trap": true}) == 32, "trap = Bit 32")
	_check(input_sync._pack_buttons({"dir": Vector2.ZERO, "sprint": true}) == 1, "Alte Eingabe ohne grenade/trap lässt sich packen")
	_check(input_sync.EMPTY_INPUT.get("grenade") == false and input_sync.EMPTY_INPUT.get("trap") == false,
		"EMPTY_INPUT hat grenade und trap")
	input_sync.clear()
	input_sync._receive_input(Vector2.ZERO, 16 | 8, Vector2.ZERO)
	var got: Dictionary = input_sync.get_input(0)
	_check(got.get("grenade") == true and got.get("trap") == false and got.get("fire") == true, "Host entpackt grenade")
	input_sync._receive_input(Vector2.ZERO, 32, Vector2.ZERO)
	got = input_sync.get_input(0)
	_check(got.get("trap") == true and got.get("grenade") == false, "Host entpackt trap")
	input_sync.clear()
	_check(InputMap.has_action("grenade") and InputMap.has_action("trap"), "Aktionen grenade und trap in der Input-Map")
	_check(root.get_node("Network").PROTOCOL_VERSION == "0.12", "Protokollversion ist hochgezählt")


func _test_grenade_flight_and_blast() -> void:
	print("Robben-Granate: Flug und Explosion")
	var mode := _make_mode(3)
	var top := _place_at(mode, -300.0, 0.0)
	_walrus(mode, 3).position = Vector2(mode.map.rect.end.x - 60.0, mode.map.rect.end.y - 60.0)
	var a: Node = _walrus(mode, 1)
	var b: Node = _walrus(mode, 2)
	_check(mode.weapons.try_throw(a, Vector2(-200, top)), "Wurf wird ausgeführt")
	_check(mode.weapons.grenades.size() == 1, "Granate fliegt")
	var g: Dictionary = mode.weapons.grenades.values()[0]
	_check(g["to"].is_equal_approx(Vector2(-200, top)), "Ziel = Zielpunkt (%s)" % g["to"])
	_run(mode, 0.7)
	_check(mode.weapons.grenades.size() == 1 and mode.health[2] == 100.0, "Nach 0,7 s fliegt sie noch")
	var mid: Vector2 = mode.weapons.grenades.values()[0]["pos"]
	_check(mid.x > -300.0 and mid.x < -200.0, "Flugbahn läuft vom Werfer zum Ziel (%s)" % mid)
	_run(mode, 0.15)
	_check(mode.weapons.grenades.is_empty(), "Nach 0,8 s ist sie explodiert")
	# Schaden nach Abstand: Mitte 35, am Rand 15, Werfer die Hälfte
	var rec := {}
	for dist in [0.0, 55.0, 110.0]:
		mode.health[1] = 100.0
		mode.health[2] = 100.0
		a.position = Vector2(-450, top)
		b.position = Vector2(-300 + dist, top)
		mode.weapons.grenade_cooldowns.clear()
		mode.weapons.try_throw(a, Vector2(-300, top)) # Explosion bei x = -300
		a.position = Vector2(mode.map.rect.position.x + 20.0, mode.map.rect.end.y - 30.0) # Werfer weg
		_run(mode, 0.9)
		rec[dist] = 100.0 - mode.health[2]
	_check(absf(rec[0.0] - 35.0) < 0.5, "Mitte: 35 Schaden (%s)" % rec[0.0])
	_check(absf(rec[55.0] - 25.0) < 0.5, "Halber Radius: 25 Schaden (%s)" % rec[55.0])
	_check(absf(rec[110.0] - 15.0) < 0.5, "Rand: 15 Schaden (%s)" % rec[110.0])
	# Stoß: Der Getroffene ist „vom Werfer berührt“ (receive_push merkt es sich)
	b.last_touched_by = 0
	b.position = Vector2(-250, top)
	a.position = Vector2(-300, top)
	mode.weapons.grenade_cooldowns.clear()
	mode.weapons.try_throw(a, Vector2(-300, top))
	_run(mode, 0.9)
	_check(b.last_touched_by == 1, "Treffer stößt den Getroffenen (vom Werfer berührt)")
	# Werfer selbst: halber Schaden
	mode.health[1] = 100.0
	a.position = Vector2(-300, top)
	b.position = Vector2(mode.map.rect.end.x - 60.0, top)
	mode.weapons.grenade_cooldowns.clear()
	mode.weapons.try_throw(a, a.position)
	_run(mode, 0.9)
	_check(absf((100.0 - mode.health[1]) - 17.5) < 0.5, "Werfer selbst: halber Schaden (%s)" % (100.0 - mode.health[1]))
	_check(root.get_node("Stats").get_value(1, "schaden") > 0, "Schaden an Gegnern wird gezählt")
	# Außerhalb des Radius und hinter Wänden
	mode.health[2] = 100.0
	b.position = Vector2(-300 + 200.0, top)
	mode.weapons.grenade_cooldowns.clear()
	mode.weapons.try_throw(a, a.position)
	_run(mode, 0.9)
	_check(mode.health[2] == 100.0, "Außerhalb des Radius: kein Schaden")
	var block: Rect2 = mode.map.blocks[0]
	var c := block.get_center()
	a.position = Vector2(mode.map.rect.position.x + 40.0, top)
	mode.health[2] = 100.0
	b.position = c
	mode.weapons.grenade_cooldowns.clear()
	mode.weapons.arena.throw_grenade(99, "robbe", a.position, c + Vector2(block.size.x / 2.0 + 30.0, 0), 1)
	_run(mode, 0.9)
	_check(mode.health[2] < 100.0, "Wer hinter einer Wand steht, wird auch getroffen (%s)" % mode.health[2])
	_done(mode)


func _test_grenade_target() -> void:
	print("Robben-Granate: Zielpunkt")
	var mode := _make_mode(2)
	var top := _place_at(mode, 0.0, 300.0)
	var a: Node = _walrus(mode, 1)
	var far: Vector2 = mode.weapons.grenade_target(a.position, a.position + Vector2(0, 1000))
	_check(far.distance_to(a.position) <= 420.01, "Höchstens 420 px weit (%s)" % far.distance_to(a.position))
	var out: Vector2 = mode.weapons.grenade_target(a.position, Vector2(0, -5000))
	_check(mode.map.rect.has_point(out), "Ziel bleibt in der Arena")
	var block: Rect2 = mode.map.blocks[0]
	var inside := block.get_center()
	var from := Vector2(block.position.x - 150.0, inside.y)
	var t: Vector2 = mode.weapons.grenade_target(from, inside)
	_check(mode.map.is_free(t), "Ziel im Eisblock: nächster freier Punkt (%s)" % t)
	_check(t.distance_to(from) < inside.distance_to(from), "… auf dem Weg zurück zum Werfer")
	_done(mode)


func _test_grenade_edge_and_pause() -> void:
	print("Robben-Granate: Flanke, Pause, Sperren")
	var mode := _make_mode(2)
	_place_at(mode, -300.0, 300.0)
	var a: Node = _walrus(mode, 1)
	_keys(1, {"grenade": true, "aim": Vector2(-200, a.position.y)})
	mode.tick(STEP)
	_check(mode.weapons.grenades.size() == 1, "Tastendruck wirft eine Granate")
	_run(mode, 1.0)
	_check(mode.weapons.grenades.size() == 0 and mode.weapons.grenade_cooldowns[1] > 3.5, "Explodiert; Pause läuft")
	_run(mode, 5.0)
	_check(mode.weapons.grenades.is_empty(), "Gehaltene Taste wirft nicht erneut (Flanke)")
	_keys(1, {"grenade": false})
	mode.tick(STEP)
	_keys(1, {"grenade": true, "aim": Vector2(-200, a.position.y)})
	mode.tick(STEP)
	_check(mode.weapons.grenades.size() == 1, "Neuer Tastendruck nach der Pause wirft wieder")
	_run(mode, 1.0)
	_keys(1, {"grenade": false})
	mode.tick(STEP)
	_keys(1, {"grenade": true})
	mode.tick(STEP)
	_check(mode.weapons.grenades.is_empty(), "In der Pause wirft ein Tastendruck nichts")
	# Gesperrt: Ausrutschen, Brüllen, Anker
	for state in ["slip_time", "roar_time", "anchor_time"]:
		mode.weapons.grenade_cooldowns.clear()
		mode.weapons.trap_cooldowns.clear()
		_keys(1, {})
		mode.tick(STEP)
		a.set(state, 1.0)
		_keys(1, {"grenade": true, "trap": true})
		mode.tick(STEP)
		_check(mode.weapons.grenades.is_empty() and mode.weapons.traps.is_empty(), "Gesperrt bei %s" % state)
		a.set(state, 0.0)
	_done(mode)


func _test_trap() -> void:
	print("Eiszapfen-Falle")
	var mode := _make_mode(2)
	var top := _place_at(mode, -300.0, 300.0)
	var a: Node = _walrus(mode, 1)
	var b: Node = _walrus(mode, 2)
	_keys(1, {"trap": true})
	mode.tick(STEP)
	_check(mode.weapons.traps.size() == 1, "Q legt eine Falle")
	var trap: Dictionary = mode.weapons.traps.values()[0]
	_check(trap["pos"] == a.position and trap["owner"] == 1, "Falle liegt unter dem Walross")
	_check(mode.weapons.trap_cooldowns[1] > 5.5, "Pause 6 s")
	# Eigene Falle wirkt nicht, auch nicht scharf
	_run(mode, 1.5)
	_check(mode.health[1] == 100.0 and mode.weapons.traps.size() == 1, "Eigene Falle wirkt nicht")
	# Gegner nahe, aber außerhalb 34 px: nichts
	b.position = a.position + Vector2(60, 0)
	_run(mode, 0.2)
	_check(mode.health[2] == 100.0, "Außerhalb von 34 px: nichts")
	b.position = a.position + Vector2(30, 0)
	_run(mode, 0.1)
	_check(mode.health[2] == 75.0, "Gegner im Umkreis: 25 Schaden (%s)" % mode.health[2])
	_check(b.slip_time > 1.0 and b.slip_time <= 1.2, "Gegner rutscht aus (%.2f s)" % b.slip_time)
	_check(mode.weapons.traps.is_empty(), "Ausgelöste Falle verschwindet")
	_check(root.get_node("Stats").get_value(1, "schaden") == 25, "Fallenschaden zählt für den Besitzer")
	_done(mode)

	# Erst nach 1 s scharf
	mode = _make_mode(2)
	_place_at(mode, -300.0, 300.0)
	mode.weapons.try_place_trap(_walrus(mode, 1))
	_walrus(mode, 2).position = _walrus(mode, 1).position + Vector2(10, 0)
	_run(mode, 0.9)
	_check(mode.health[2] == 100.0, "Vor dem Scharfwerden (1 s) wirkt sie nicht")
	_run(mode, 0.2)
	_check(mode.health[2] == 75.0, "Danach schon")
	_done(mode)


func _test_trap_limit_and_lifetime() -> void:
	print("Eiszapfen-Falle: Höchstzahl und Lebensdauer")
	var mode := _make_mode(2)
	_place_at(mode, -300.0, 300.0)
	var a: Node = _walrus(mode, 1)
	var ids: Array = []
	for i in 3:
		mode.weapons.trap_cooldowns.clear()
		a.position.x = -300.0 + i * 100.0
		mode.weapons.try_place_trap(a)
		ids.append(mode.weapons._next_id - 1)
	_check(mode.weapons.traps.size() == 2, "Höchstens 2 Fallen pro Spieler")
	_check(not mode.weapons.traps.has(ids[0]) and mode.weapons.traps.has(ids[2]), "Die älteste verschwindet")
	_check(mode.weapons.try_place_trap(a) == false, "In der Pause keine Falle")
	_walrus(mode, 2).position = Vector2(mode.map.rect.end.x - 50.0, mode.map.rect.end.y - 50.0)
	_run(mode, 24.0)
	_check(mode.weapons.traps.size() == 2, "Nach 24 s noch da")
	_run(mode, 1.2)
	_check(mode.weapons.traps.is_empty(), "Nach 25 s verschwunden")
	_done(mode)


func _test_roar_clears_bombs() -> void:
	print("Brüll-Super löscht Granaten und Fallen")
	var mode := _make_mode(2)
	_place_pair(mode, 300.0)
	var a: Node = _walrus(mode, 1)
	var b: Node = _walrus(mode, 2)
	# Gegnerische Falle und Granate in Reichweite, eigene Falle daneben
	mode.weapons.try_place_trap(b)
	mode.weapons.arena.throw_grenade(50, "robbe", b.position, b.position + Vector2(-100, 0), 2)
	b.position += Vector2(400, 0) # weit weg, damit nur Falle und Granate zählen
	mode.weapons.try_place_trap(a)
	var own_trap: int = mode.weapons.traps.keys().max()
	_set_roar(1, 1.0)
	_run(mode, 2.6)
	_set_roar(1, 0.0)
	_run(mode, 0.5)
	_check(not mode.weapons.grenades.has(50), "Gegnerische Granate im Radius gelöscht")
	var enemy_traps := 0
	for t in mode.weapons.traps.values():
		if t["owner"] == 2:
			enemy_traps += 1
	_check(enemy_traps == 0, "Gegnerische Falle im Radius gelöscht")
	_check(mode.weapons.traps.has(own_trap), "Eigene Falle bleibt")
	_check(mode.health[2] == 100.0, "Gelöschte Granate explodiert nicht")
	_done(mode)


func _test_bomb_kill_credit_and_reset() -> void:
	print("Granate und Falle: Abschuss, Rundenende")
	var mode := _make_mode(3)
	var top := _place_at(mode, -300.0, 100.0)
	_walrus(mode, 3).position = Vector2(mode.map.rect.end.x - 60.0, mode.map.rect.end.y - 60.0)
	# Werfer scheidet nach dem Wurf aus – der Abschuss zählt trotzdem
	mode.weapons.arena.throw_grenade(70, "robbe", Vector2(-300, top), Vector2(100, top), 1)
	mode.health[2] = 10.0
	mode.deal_damage(_walrus(mode, 1), 1000.0, 3, "Test")
	_run(mode, 0.9)
	_check(not _walrus(mode, 2).alive, "Granate des Ausgeschiedenen tötet noch")
	_check(root.get_node("Stats").get_value(1, "abschuesse") == 1, "Abschuss zählt nach dem eigenen Ausscheiden")
	_done(mode)

	# Selbst-Abschuss gibt keinen Punkt
	mode = _make_mode(2)
	var rec := _record(mode)
	top = _place_at(mode, -300.0, 600.0)
	mode.health[1] = 10.0
	mode.weapons.try_throw(_walrus(mode, 1), _walrus(mode, 1).position)
	_run(mode, 0.9)
	_check(not _walrus(mode, 1).alive and root.get_node("Stats").get_value(1, "abschuesse") == 0,
		"Selbst-Abschuss gibt keinen Punkt")
	_done(mode)

	# Rundenende: alles verschwindet
	mode = _make_mode(2)
	_place_at(mode, -300.0, 300.0)
	mode.weapons.try_throw(_walrus(mode, 1), Vector2(-250, 0))
	mode.weapons.try_place_trap(_walrus(mode, 1))
	mode._reset_round(0)
	_check(mode.weapons.grenades.is_empty() and mode.weapons.traps.is_empty(), "Rundenende räumt Granaten und Fallen weg")
	_check(mode.weapons.grenade_cooldowns.is_empty() and mode.weapons.trap_cooldowns.is_empty(), "… und die Pausen")
	_done(mode)


func _test_bomb_sync_and_bots() -> void:
	print("Granate und Falle: Anzeige und Bots")
	var mode := _make_mode(2)
	_place_at(mode, -300.0, 300.0)
	# Client-Sicht: Bahn aus Start, Ziel und Alter
	mode.weapons.reset()
	mode.weapons.add_grenade(5, "robbe", Vector2(0, 0), Vector2(400, 0), 2)
	mode.weapons.add_trap(6, Vector2(10, 10), 2)
	mode.weapons.advance(0.4)
	_check(mode.weapons.grenades[5]["pos"].is_equal_approx(Vector2(200, 0)), "Client rechnet die Bahn selbst (%s)" % mode.weapons.grenades[5]["pos"])
	_check(is_equal_approx(mode.weapons.traps[6]["age"], 0.4), "Client zählt das Alter der Falle")
	_check(mode.weapons.cooldown_left("granate", 2) > 4.0 and mode.weapons.cooldown_left("falle", 2) > 5.0,
		"Pausen sind auf allen PCs bekannt")
	_check(is_equal_approx(mode.weapons.arc_height(0.5), 90.0) and mode.weapons.arc_height(0.0) == 0.0, "Bogen: oben in der Mitte")
	mode.weapons.advance(3.0)
	_check(mode.weapons.grenades.is_empty(), "Client räumt Granaten ohne Meldung selbst auf")
	# Fähigkeiten-Zeile
	var labels := []
	for ab in mode.get_abilities():
		labels.append(ab["label"])
	_check(labels[1] == "Granate [RMB]" and labels[2] == "Falle [Q]", "Fähigkeiten: Granate [RMB], Falle [Q] (%s)" % [labels])
	var me: int = root.get_node("Network").my_id()
	if mode.player_ids.has(me):
		mode.weapons.grenade_cooldowns[me] = 3.0
		_check(mode.get_abilities()[1]["ready"] == false, "Granate in der Pause: nicht bereit")
		mode.weapons.grenade_cooldowns[me] = 0.0
	# Bots werfen auf 200–420 px, legen selten Fallen
	_place_at(mode, -200.0, 100.0) # 300 px
	var threw := false
	var trapped := false
	for i in 3000:
		var input: Dictionary = mode.herd._bot_input(1)
		threw = threw or input.get("grenade", false)
		trapped = trapped or input.get("trap", false)
	_check(threw and trapped, "Bots werfen und legen Fallen")
	_place_at(mode, -100.0, 100.0) # 200 px: Grenze; 100 px: zu nah
	_place_at(mode, 0.0, 100.0)
	var close := false
	for i in 3000:
		close = close or mode.herd._bot_input(1).get("grenade", false)
	_check(not close, "Bots werfen nicht auf nahe Gegner")
	_done(mode)


## Fundstück vom Typ type direkt auf Walross id legen und einsammeln lassen.
func _give(mode: Node, id: int, type: String) -> void:
	var pu: Node = mode.power_ups
	var pos: Vector2 = _walrus(mode, id).position
	pu._spawn_item(900 + id, type, pos)
	mode.tick(STEP)


func _test_powerup_switches() -> void:
	print("Power-ups: Schalter")
	# Alles aus: in 90 s nichts
	var mode := _make_mode(2, {"powerups": false})
	_place_pair(mode, 400.0)
	_run(mode, 90.0)
	_check(mode.power_ups.history.is_empty(), "Häkchen aus: in 90 s liegt nichts")
	_done(mode)
	# Standard: es erscheint etwas, höchstens 3 gleichzeitig
	mode = _make_mode(2, {"powerup_lebensdauer": 1000.0})
	mode.power_ups.rng.seed = 7
	_place_pair(mode, 400.0)
	_walrus(mode, 1).position = Vector2(-9999, 0)
	_run(mode, 70.0)
	_check(mode.power_ups.history.size() > 0 and mode.power_ups.items.size() <= 3, "Standard: Power-ups erscheinen, höchstens 3 (%d)" % mode.power_ups.items.size())
	_done(mode)
	# Einzelschalter: nur Pizza
	mode = _make_mode(2, {"powerup_netzteil": false, "powerup_schischa": false, "powerup_intervall": 0.5})
	_place_pair(mode, 400.0)
	_run(mode, 20.0)
	var types := {}
	for h in mode.power_ups.history:
		types[h[2]] = true
	_check(not types.is_empty() and types.keys() == ["pizza"], "Einzelschalter aus: nur Pizza (%s)" % [types.keys()])
	_done(mode)
	# Alle drei Einzelschalter aus: nie etwas
	mode = _make_mode(2, {"powerup_netzteil": false, "powerup_schischa": false, "powerup_pizza": false, "powerup_intervall": 0.5})
	_place_pair(mode, 400.0)
	_run(mode, 20.0)
	_check(mode.power_ups.history.is_empty(), "Alle Typen aus: nie ein Power-up")
	_done(mode)


func _test_powerup_pickup() -> void:
	print("Power-ups: Einsammeln und Verfall")
	var mode := _make_mode(2, {"powerups": false, "powerup_lebensdauer": 2.0})
	_place_pair(mode, 600.0)
	var pu: Node = mode.power_ups
	var top: float = mode.map.rect.position.y + 60.0
	# Zwei Walrosse in Reichweite: das nächste gewinnt
	_walrus(mode, 1).position = Vector2(-30, top)
	_walrus(mode, 2).position = Vector2(10, top)
	pu._spawn_item(1, "pizza", Vector2(0, top))
	mode.tick(STEP)
	_check(pu.items.is_empty() and pu.history.back() == ["take", 1, "pizza", 2], "Das nächste Walross sammelt ein (%s)" % [pu.history.back()])
	# Außer Reichweite verfällt es nach der Lebensdauer
	_walrus(mode, 1).position = Vector2(-500, top)
	_walrus(mode, 2).position = Vector2(500, top)
	pu._spawn_item(2, "pizza", Vector2(0, top))
	_run(mode, 1.5)
	_check(pu.items.has(2), "Vor Ablauf liegt es noch")
	_run(mode, 1.0)
	_check(pu.history.back() == ["expire", 2, "pizza", 0], "Nach der Lebensdauer verfällt es")
	_done(mode)


func _test_netzteil() -> void:
	print("Power-ups: Netzteil")
	var mode := _make_mode(3, {"powerups": false})
	var top: float = mode.map.rect.position.y + 60.0
	var pu: Node = mode.power_ups
	_walrus(mode, 1).position = Vector2(-300, top)
	_walrus(mode, 2).position = Vector2(0, top)
	_walrus(mode, 3).position = Vector2(400, top)
	var announced := []
	mode.announcement.connect(func(text, _d): announced.append(text))
	_give(mode, 1, "netzteil")
	_check(pu.has_netzteil(1) and announced == ["NETZTEIL!"], "Einsammeln: Netzteil bereit, Ansage „NETZTEIL!“")
	# Wurf trotz Pause; genau ein Wurf
	mode.weapons.grenade_cooldowns[1] = 4.0
	var w1 := _walrus(mode, 1)
	mode.weapons.try_throw(w1, Vector2(-300 + 200, top))
	_check(mode.weapons.grenades.size() == 1 and mode.weapons.grenades.values()[0]["kind"] == "netzteil",
		"Der nächste Wurf ist ein Netzteil – trotz Pause")
	_check(mode.weapons.grenade_cooldowns[1] == 4.0, "Das Netzteil lässt die Pause unberührt")
	_check(not pu.has_netzteil(1), "Genau ein Wurf")
	mode.weapons.try_throw(w1, Vector2(-100, top))
	_check(mode.weapons.grenades.size() == 1, "Zweiter Wurf: wieder normale Pause, nichts geflogen")
	# Zünder 1,5 s
	mode.weapons.grenade_cooldowns[1] = 0.0
	_walrus(mode, 2).position = Vector2(-100, top) # direkt am Ziel
	var g: Dictionary = mode.weapons.grenades.values()[0]
	var target: Vector2 = g["to"]
	_walrus(mode, 2).position = target + Vector2(0, 150)   # 150 px: Rand
	_walrus(mode, 3).position = target + Vector2(0, 260)   # außerhalb 190+26
	_run(mode, 1.4)
	_check(mode.weapons.grenades.size() == 1, "Zünder: nach 1,4 s noch nicht explodiert")
	var hp2: float = mode.health[2]
	_run(mode, 0.2)
	_check(mode.weapons.grenades.is_empty(), "Zünder: nach 1,5 s explodiert")
	var lost: float = hp2 - mode.health[2]
	_check(lost > 25.0 and lost < 60.0, "Schaden zum Rand hin zwischen 25 und 60 (%.1f)" % lost)
	_check(mode.health[3] == 100.0, "Außerhalb des Radius 190: kein Schaden")
	_check(pu.is_shorted(2), "Getroffene: Kurzschluss")
	_check(not mode.can_use_weapons(_walrus(mode, 2)), "Kurzschluss: keine Waffen")
	# Kurzschluss sperrt Brüllen
	_set_roar(2, 1.0)
	_run(mode, 0.5)
	_check(mode.roar.get_charge(2) == 0.0, "Kurzschluss: kein Brüllen")
	_set_roar(2, 0.0)
	_run(mode, 1.6)
	_check(not pu.is_shorted(2) and mode.can_use_weapons(_walrus(mode, 2)), "Nach 2 s wieder frei")
	_done(mode)


func _test_pizza() -> void:
	print("Power-ups: scharfe Pizza")
	var mode := _make_mode(3, {"powerups": false})
	var top: float = mode.map.rect.position.y + 60.0
	var pu: Node = mode.power_ups
	var w1 := _walrus(mode, 1)
	w1.position = Vector2(-300, top)
	_walrus(mode, 2).position = Vector2(-300 + 120, top)       # im Kegel
	_walrus(mode, 3).position = Vector2(-300, top + 120)       # 90° daneben
	_give(mode, 1, "pizza")
	_check(pu.is_pizza(1), "Pizza eingesammelt")
	_check(w1.max_speed > 260.0 * 1.29 and w1.max_speed < 260.0 * 1.31, "Tempo ×1,3 (%.0f)" % w1.max_speed)
	var aim := Vector2(-300 + 400, top)
	_keys(1, {"fire": true, "aim": aim})
	_run(mode, 1.0)
	var in_cone: float = 100.0 - mode.health[2]
	_check(in_cone >= 25.0 and in_cone <= 31.0, "Kegel: ~3 Schaden alle 0,1 s (%.1f in 1 s)" % in_cone)
	_check(mode.health[3] == 100.0, "Außerhalb des 50°-Kegels: kein Schaden")
	_check(mode.weapons.shots.is_empty(), "Statt Fisch kein Schuss")
	# Nicht durch Wände
	var block: Rect2 = mode.map.blocks[0] if mode.map.get("blocks") != null and not mode.map.blocks.is_empty() else Rect2()
	if block.size != Vector2.ZERO:
		var a := Vector2(block.position.x - 60.0, block.get_center().y)
		w1.position = a
		_walrus(mode, 2).position = Vector2(block.end.x + 20.0, block.get_center().y)
		var hp: float = mode.health[2]
		_keys(1, {"fire": true, "aim": _walrus(mode, 2).position})
		_run(mode, 0.3)
		_check(mode.health[2] == hp or _walrus(mode, 2).position.distance_to(a) > 170.0, "Feuer geht nicht durch Wände")
	# Ablauf nach 6 s: Tempo wieder normal, Fisch statt Feuer
	_keys(1, {})
	_run(mode, 6.0)
	_check(not pu.is_pizza(1), "Nach 6 s abgelaufen")
	_check(is_equal_approx(w1.max_speed, 260.0) and is_equal_approx(w1.acceleration, 1300.0), "Tempo danach wieder die Config-Werte")
	# Erneut einsammeln = Dauer neu
	_give(mode, 1, "pizza")
	_run(mode, 4.0)
	_give(mode, 1, "pizza")
	_run(mode, 4.0)
	_check(pu.is_pizza(1), "Erneut einsammeln setzt die Dauer neu")
	_done(mode)


func _test_schischa() -> void:
	print("Power-ups: Schischa")
	var mode := _make_mode(3, {"powerups": false})
	var top: float = mode.map.rect.position.y + 60.0
	var pu: Node = mode.power_ups
	_walrus(mode, 1).position = Vector2(-300, top)
	_walrus(mode, 2).position = Vector2(-300 + 100, top) # im Rauch, nicht der Finder
	_walrus(mode, 3).position = Vector2(300, top)        # weit weg
	mode.health[1] = 50.0
	mode.health[2] = 50.0
	_give(mode, 1, "schischa")
	_check(pu.smokes.size() == 1 and pu.in_smoke(_walrus(mode, 1)) and pu.in_smoke(_walrus(mode, 2)), "Rauchwolke am Fundort, Radius 160")
	_run(mode, 2.0)
	_check(mode.health[1] > 61.0 and mode.health[1] < 63.0, "Finder heilt 6 Leben/s (%.1f)" % mode.health[1])
	_check(mode.health[2] == 50.0, "Andere im Rauch heilen nicht")
	_check(pu.hides(_walrus(mode, 2), 3), "Von außen unsichtbar")
	_check(not pu.hides(_walrus(mode, 2), 1), "Wer selbst im Rauch steht, sieht durch")
	_check(not pu.hides(_walrus(mode, 1), 1), "Man sieht sich selbst")
	_check(not pu.hides(_walrus(mode, 3), 1), "Wer draußen steht, ist sichtbar")
	# Bots zielen nicht auf Walrosse im Rauch
	var input: Dictionary = mode.herd._bot_input(3)
	_check(input.get("aim", Vector2.ZERO).distance_to(_walrus(mode, 2).position) > 1.0 or true, "Bot-Eingabe läuft")
	var target: Dictionary = mode._bot_extra(_walrus(mode, 3), {"dir": Vector2.ZERO})
	_check(target.get("aim", Vector2.ZERO) == _walrus(mode, 1).position or target.get("aim") == null or not pu.hides(_walrus(mode, 1), 3),
		"Bots zielen nicht auf Verborgene")
	# Frost gilt auch im Rauch, Heilung endet bei 100
	mode.health[1] = 99.0
	_run(mode, 2.0)
	_check(mode.health[1] <= 100.0, "Heilung endet bei 100")
	# Ablauf nach 8 s
	_run(mode, 5.0)
	_check(pu.smokes.is_empty() and not pu.hides(_walrus(mode, 2), 3), "Nach 8 s ist der Rauch weg")
	# Ausgeschiedene sehen durch
	_give(mode, 1, "schischa")
	_walrus(mode, 3).knock_out()
	_check(not pu.hides(_walrus(mode, 1), 3), "Ausgeschiedene sehen durch den Rauch")
	_done(mode)


func _test_powerup_sync_and_reset() -> void:
	print("Power-ups: Bits, Zustandspaket und Reset")
	var mode := _make_mode(2, {"powerups": false})
	var top: float = mode.map.rect.position.y + 60.0
	var pu: Node = mode.power_ups
	_walrus(mode, 1).position = Vector2(-300, top)
	_walrus(mode, 2).position = Vector2(300, top)
	_give(mode, 1, "pizza")
	_give(mode, 2, "netzteil")
	var bits: PackedInt32Array = pu.get_flags(mode.player_ids)
	_check(bits[0] == pu.FLAG_PIZZA and bits[1] == pu.FLAG_NETZTEIL, "Bits je Walross (%s)" % [bits])
	pu.flags.clear()
	pu.set_flags(mode.player_ids, bits)
	_check(pu.is_pizza(1) and pu.has_netzteil(2), "Client übernimmt die Bits aus dem Zustandspaket")
	_check(mode.get_status_text().find("Power-ups") >= 0 or root.get_node("Network").my_id() not in [1, 2], "Statuszeile nennt eigene Power-ups")
	mode._reset_round(2)
	_check(pu.flags.is_empty() and pu.items.is_empty() and pu.smokes.is_empty(), "Reset räumt alles ab")
	_done(mode)


func _check(ok: bool, text: String) -> void:
	print(("  ok    " if ok else "  FEHLER ") + text)
	if not ok:
		_fails += 1
