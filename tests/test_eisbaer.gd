extends SceneTree
## Automatischer Test des Spielmodus „Herde gegen Eisbär“ (Jagd, gemeinsames Brüllen)
## und der modusneutralen Kern-Haken (Team-Sieg, Masse, Zeichnung, Bot-Fahrer).
## Start: Godot_console.exe --headless --path . -s res://tests/test_eisbaer.gd
## (vorher einmal --headless --import)
##
## Der Modus läuft ohne Netzwerk (Host = dieser PC). Die Uhr wird von Hand
## weitergestellt: mode.tick() – genau wie im Physik-Tick des Modus.

const STEP := 0.05
const EMPTY: Array[int] = []

var _fails := 0


func _initialize() -> void:
	await process_frame
	_test_registry()
	_test_hook_defaults()
	await _test_team_win_in_match()
	_test_field()
	_test_roles()
	_test_rotation_and_match_end()
	_test_no_catch_at_start()
	_test_catching()
	_test_fish()
	_test_herd_wins()
	_test_bear_wins()
	_test_same_tick()
	_test_leaving()
	_test_status_text()
	_test_roar_pact()
	await _test_cry_pushes()
	_test_roar_in_mode()
	_test_flight()
	_test_flight_reset()
	await _test_flight_moves()
	await _test_wall_holds()
	await _test_bots_play_match()

	root.get_node("Network").players = {}
	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------------------
# Hilfen
# ---------------------------------------------------------------------------

func _set_players(count: int) -> Array[int]:
	var network: Node = root.get_node("Network")
	var players := {}
	var ids: Array[int] = []
	for i in count:
		players[i + 1] = {"name": "Walross %d" % (i + 1), "color": i}
		ids.append(i + 1)
	network.players = players
	root.get_node("Stats").reset(ids)
	root.get_node("InputSync").clear()
	return ids


## Modus mit `count` Spielern, Runde 1 vorbereitet (Countdown) – ohne
## Physik-Bilder: Positionen setzen die Tests selbst.
func _make_mode(count: int = 4, extra: Dictionary = {}, start := true, physics := false) -> Node:
	var ids := _set_players(count)
	var mode: Node = load("res://modes/eisbaer/eisbaer.tscn").instantiate()
	mode.settings = root.get_node("ModeRegistry").get_settings("eisbaer")
	mode.settings.merge(extra, true)
	mode.player_ids = ids
	root.add_child(mode)
	mode.setup_mode()
	mode.prepare_round(1)
	if not physics:
		mode.set_physics_process(false)
		for w in mode.herd.walruses.values():
			w.set_physics_process(false)
		mode.herd.set_physics_process(false)
	if start:
		mode.begin_round()
	return mode


func _done(mode: Node) -> void:
	mode.end_round()
	mode.free()


func _record(mode: Node) -> Dictionary:
	var rec := {"points": [], "teams": [], "callouts": []}
	mode.points_awarded.connect(func(id, points, reason): rec["points"].append([id, points, reason]))
	mode.team_round_finished.connect(func(ids, text): rec["teams"].append([ids.duplicate(), text]))
	mode.callout.connect(func(key): rec["callouts"].append(key))
	return rec


func _points_of(rec: Dictionary, id: int) -> int:
	var sum := 0
	for p in rec["points"]:
		if p[0] == id:
			sum += p[1]
	return sum


func _walrus(mode: Node, id: int) -> Node:
	return mode.herd.get_walrus(id)


## Alle freien Walrosse weit weg vom Bären parken (Fische liegen weit entfernt).
func _park(mode: Node) -> void:
	# Die Fische liegen zufällig – sonst sammelt ein geparktes Walross nebenbei
	for id: int in mode.fish.keys():
		mode.fish[id] = Vector2(5000 + id * 500, 5000)
	var angle := 0.0
	for w: Node in mode.herd.get_alive_walruses():
		if w.peer_id != mode.bear_id:
			w.position = Vector2.from_angle(angle) * mode.field.radius * 0.8
			angle += 0.5
	_walrus(mode, mode.bear_id).position = Vector2.ZERO


## Zeit weiterstellen.
func _run(mode: Node, seconds: float) -> void:
	for i in roundi(seconds / STEP):
		mode.tick(STEP)


## Bär freigeben (nach den ersten Sekunden).
func _release_bear(mode: Node) -> void:
	_run(mode, float(mode.get_setting("baer_start", 3.0)) + STEP)


func _free_ids(mode: Node) -> Array[int]:
	var result: Array[int] = []
	for w in mode._free_walruses():
		result.append(w.peer_id)
	return result


# ---------------------------------------------------------------------------
# Kern
# ---------------------------------------------------------------------------

func _test_registry() -> void:
	print("Modus-Liste")
	var registry: Node = root.get_node("ModeRegistry")
	_check(registry.has_mode("eisbaer"), "Herde gegen Eisbär steht in config/spielmodi.cfg")
	_check(registry.get_mode_ids()[0] == "eisscholle", "Eisscholle bleibt der erste Modus (Standard)")
	_check(ResourceLoader.exists(registry.get_scene_path("eisbaer")), "Szene existiert")
	var options: Array = registry.get_lobby_options("eisbaer")
	_check(options.size() == 1 and options[0]["key"] == "runden", "Lobby-Option „Runden“")
	_check(registry.default_options("eisbaer") == {"runden": "alle"}, "Standard: jeder einmal Bär")
	_check(registry.is_valid_option("eisbaer", "runden", "3") and registry.is_valid_option("eisbaer", "runden", "6")
		and not registry.is_valid_option("eisbaer", "runden", "7"), "Runden: alle, 3 oder 6")
	var settings: Dictionary = registry.effective_settings("eisbaer", {"runden": "6"}, "")
	_check(settings["runden"] == "6" and not settings.has("lobby_optionen"), "Gewählte Rundenzahl kommt an")


func _test_hook_defaults() -> void:
	print("Haken (Standard = bisheriges Verhalten)")
	var w: Node = load("res://core/walrus/walrus.tscn").instantiate()
	_check(w.mass_factor == 1.0, "Walross: Massefaktor 1")
	_check(not w.painter.is_valid(), "Walross: ohne eigene Zeichnung")
	w.free()
	var herd: Node = load("res://modes/eisbaer/eisbaer.tscn").instantiate().get_node("Herde")
	_check(not herd.bot_driver.is_valid(), "Herde: ohne Bot-Fahrer")
	herd.get_parent().free()
	var plain: Node = load("res://core/match/game_mode.gd").new()
	_check(plain.has_signal("team_round_finished"), "GameMode: Signal team_round_finished")
	plain.free()
	var herd_node: Node = load("res://core/walrus/walrus_herd.gd").new()
	_check(herd_node.splash_on_death and herd_node.battle_cry_enabled, "Herde: Platscher und Battle Cry sind Standard")
	herd_node.free()


func _test_team_win_in_match() -> void:
	print("Team-Sieg im Match")
	var network: Node = root.get_node("Network")
	var stats: Node = root.get_node("Stats")
	var ids := _set_players(3)
	network.lobby_mode_id = "eisbaer"
	var match_node: Node = load("res://core/match/match.tscn").instantiate()
	root.add_child(match_node)
	for id in ids:
		match_node._ready_peers[id] = true
	await process_frame
	match_node._round_running = true
	var teams: Array[int] = [1, 3]
	match_node.mode.team_round_finished.emit(teams, "Team gewinnt")
	_check(match_node.scores[1]["siege"] == 1 and match_node.scores[3]["siege"] == 1
		and match_node.scores[2]["siege"] == 0, "Genannte Spieler bekommen je einen Sieg")
	_check(not match_node._round_running, "Runde ist beendet")
	match_node._round_running = true
	match_node.mode.team_round_finished.emit(EMPTY, "Niemand")
	_check(match_node.scores[1]["siege"] == 1 and match_node.scores[2]["siege"] == 0
		and match_node.scores[3]["siege"] == 1, "Leere Liste: niemand bekommt einen Sieg")
	match_node.mode.team_round_finished.emit(teams, "Doppelt")
	_check(match_node.scores[1]["siege"] == 1, "Nach dem Rundenende zählt nichts mehr")
	match_node._round_running = true
	match_node.mode.round_finished.emit(2)
	_check(match_node.scores[2]["siege"] == 1 and match_node.scores[1]["siege"] == 1,
		"round_finished vergibt weiter genau einen Sieg")
	match_node._round_running = true
	match_node.mode.round_finished.emit(0)
	_check(match_node.scores[2]["siege"] == 1, "round_finished(0): niemand")
	match_node.free()
	network.lobby_mode_id = ""
	stats.reset([])


# ---------------------------------------------------------------------------
# Feld
# ---------------------------------------------------------------------------

func _test_field() -> void:
	print("Eisfeld")
	for count in range(2, 13):
		var field: Node = load("res://modes/eisbaer/snow_field.gd").new()
		field.build(count, 340.0, 30.0)
		_check(is_equal_approx(field.radius, 340.0 + 30.0 * count), "%d Spieler: Radius %d" % [count, field.radius])
		var points: Array = field.spawn_points(count - 1)
		var ok: bool = points.size() == count - 1
		for i in points.size():
			if not field.is_clear(points[i], 26.0, 26.0):
				ok = false
			if points[i].length() < 200.0: # der Bär steht in der Mitte
				ok = false
			for j in i:
				if points[i].distance_to(points[j]) < 52.0:
					ok = false
		_check(ok, "%d Spieler: Startplätze im Feld, frei von Blöcken, überlappungsfrei" % count)
		_check(field.blocks.size() == 6, "%d Spieler: sechs Eisblöcke" % count)
		field.free()

	var field: Node = load("res://modes/eisbaer/snow_field.gd").new()
	field.build(4, 340.0, 30.0)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var good := true
	var far := true
	for i in 200:
		var p: Vector2 = field.random_free_point(rng, Vector2.ZERO, [Vector2(200, 0)])
		good = good and field.is_clear(p, 60.0, 70.0)
		far = far and p.length() >= 160.0 and p.distance_to(Vector2(200, 0)) >= 80.0
	_check(good, "Freie Punkte: 60 px vom Wall, 70 px von den Blöcken")
	_check(far, "Freie Punkte: möglichst weit weg von Bär und Walrossen")
	# Alles voller Walrosse: trotzdem ein gültiger Punkt
	var crowd: Array = []
	for x in range(-400, 401, 40):
		for y in range(-400, 401, 40):
			crowd.append(Vector2(x, y))
	var p: Vector2 = field.random_free_point(rng, Vector2.ZERO, crowd)
	_check(field.is_clear(p, 60.0, 70.0), "Voll besetzt: Wall und Blöcke werden trotzdem eingehalten")
	var same1 := RandomNumberGenerator.new()
	var same2 := RandomNumberGenerator.new()
	same1.seed = 3
	same2.seed = 3
	_check(field.random_free_point(same1, Vector2.ZERO, []) == field.random_free_point(same2, Vector2.ZERO, []),
		"Gleicher Zufall, gleicher Punkt")
	field.free()
	# Wall und Blöcke sind auf dem Host feste Körper (48 Stücke + 6 Blöcke)
	var host_field: Node = load("res://modes/eisbaer/snow_field.gd").new()
	root.add_child(host_field)
	host_field.build(4, 340.0, 30.0)
	var body: Node = host_field.get_node("Waende")
	_check(body.get_child_count() == 54, "Wall: 48 Stücke und 6 Blöcke (%d)" % body.get_child_count())
	host_field.free()


# ---------------------------------------------------------------------------
# Rollen
# ---------------------------------------------------------------------------

func _test_roles() -> void:
	print("Rollen")
	var mode := _make_mode(4, {}, false)
	var bear: Node = _walrus(mode, mode.bear_id)
	_check(bear != null and mode.herd.walruses.size() == 4, "Vier Walrosse, einer davon der Bär")
	_check(bear.position == Vector2.ZERO, "Der Bär startet in der Mitte")
	_check(bear.mass_factor == 3.0 and bear.acceleration == 420.0 and bear.max_speed == 290.0
		and bear.sprint_speed == 620.0 and bear.sprint_cooldown == 4.0, "Bärwerte: ×3 Masse, träge, schneller Sprint")
	_check(bear.painter.is_valid(), "Der Bär zeichnet sich selbst")
	var others_ok := true
	for w: Node in mode.herd.walruses.values():
		if w != bear:
			others_ok = others_ok and w.mass_factor == 1.0 and w.acceleration == 520.0 and w.max_speed == 300.0 \
				and w.sprint_speed == 520.0 and w.sprint_cooldown == 3.0 and not w.painter.is_valid() \
				and w.position.length() > 100.0
	_check(others_ok, "Bärwerte nur beim Bären")
	_check(mode.goal == 15 and mode.total == 3, "Ziel: 5 Fische je Walross (15), 3 Walrosse")
	_check(not bear.controls_enabled, "Vor dem Start darf niemand steuern")
	bear.mass_factor = 3.0
	bear._update_body_properties()
	_check(is_equal_approx(bear.mass, load("res://core/walrus/walrus.gd").BASE_MASS * 3.0), "Masse = Basis × Faktor")
	_done(mode)


func _test_rotation_and_match_end() -> void:
	print("Jeder einmal Bär, Matchende")
	var mode := _make_mode(5, {}, false)
	var bears: Array[int] = [mode.bear_id]
	var no_repeat := true
	var over_early: bool = mode.is_match_over({}, 1)
	for round_number in range(2, 6):
		mode.end_round()
		mode.prepare_round(round_number)
		no_repeat = no_repeat and mode.bear_id != bears[-1]
		bears.append(mode.bear_id)
		if round_number < 5:
			over_early = over_early or mode.is_match_over({}, round_number)
	var unique := {}
	for b in bears:
		unique[b] = true
	_check(unique.size() == 5, "Fünf Runden: jeder genau einmal Bär (%s)" % [bears])
	_check(no_repeat, "Nie derselbe Bär zweimal hintereinander")
	_check(not over_early, "Vorher läuft das Match weiter")
	_check(mode.is_match_over({}, 5), "Danach endet das Match")
	# Neu gemischt: wieder derselbe nicht direkt hintereinander
	mode.end_round()
	mode.prepare_round(6)
	_check(mode.bear_id != bears[-1], "Beim Neumischen kein doppelter Bär")
	_done(mode)

	mode = _make_mode(3, {"runden": "3"}, false)
	_check(not mode.is_match_over({}, 2) and mode.is_match_over({}, 3), "Feste Rundenzahl 3")
	_done(mode)
	mode = _make_mode(3, {"runden": "6"}, false)
	_check(not mode.is_match_over({}, 5) and mode.is_match_over({}, 6), "Feste Rundenzahl 6")
	_done(mode)

	mode = _make_mode(3, {}, false)
	var first: int = mode.bear_id
	mode.end_round()
	mode.prepare_round(2)
	var second: int = mode.bear_id
	var waiting := 6 - first - second
	_check(not mode.is_match_over({}, 2), "Einer wartet noch auf seine Runde")
	mode.on_player_left(waiting)
	root.get_node("Network").players.erase(waiting)
	_check(mode.is_match_over({}, 2), "Geht der Wartende, ist das Match vorbei")
	_done(mode)


# ---------------------------------------------------------------------------
# Fangen
# ---------------------------------------------------------------------------

func _test_no_catch_at_start() -> void:
	print("Kein Fangen in den ersten 3 Sekunden")
	var mode := _make_mode(3)
	var rec := _record(mode)
	_park(mode)
	var victim: int = mode._free_walruses()[0].peer_id
	_walrus(mode, victim).position = Vector2(30, 0)
	var bear: Node = _walrus(mode, mode.bear_id)
	_run(mode, 2.9)
	_check(not bear.controls_enabled and _free_ids(mode).has(victim), "Bär steht still, niemand gefangen (2,9 s)")
	_run(mode, 0.3)
	_check(bear.controls_enabled, "Nach 3 s darf der Bär steuern")
	_check(not _free_ids(mode).has(victim), "… und fängt sofort, wer neben ihm steht")
	_check(rec["points"].has([mode.bear_id, 2, "Fang"]), "Fang: 2 Punkte für den Bären")
	_done(mode)


func _test_catching() -> void:
	print("Fangen")
	var mode := _make_mode(4)
	var rec := _record(mode)
	_park(mode)
	_release_bear(mode)
	var bear: Node = _walrus(mode, mode.bear_id)
	var victims: Array = mode._free_walruses()
	var near: Node = victims[0]
	var far: Node = victims[1]
	near.position = Vector2(59, 0)
	far.position = Vector2(61, 0)
	mode.tick(STEP)
	_check(not near.alive and far.alive, "Bis 60 px wird gefangen, ab 61 nicht")
	_check(root.get_node("Stats").get_value(mode.bear_id, "faenge") == 1, "Statistik: ein Fang")
	# Ausrutschender Bär fängt nicht
	far.position = Vector2(30, 0)
	bear.slip_time = 1.0
	mode.tick(STEP)
	_check(far.alive, "Ein ausrutschender Bär fängt nicht")
	bear.slip_time = 0.0
	mode.tick(STEP)
	_check(not far.alive, "Danach wieder")
	_check(rec["callouts"].has("letztes_walross"), "Nur noch ein Walross frei: „Letztes Walross“")
	_check(rec["teams"].is_empty(), "Die Runde läuft weiter")
	_done(mode)


func _test_same_tick() -> void:
	print("Mehrere im selben Tick")
	var mode := _make_mode(5)
	_park(mode)
	_release_bear(mode)
	var free: Array = mode._free_walruses()
	free[0].position = Vector2(30, 0)
	free[1].position = Vector2(-30, 0)
	free[2].position = Vector2(0, 40)
	mode.tick(STEP)
	_check(_free_ids(mode).size() == 1, "Drei Walrosse im selben Tick gefangen")
	_done(mode)

	print("Letzter Fang und letzter Fisch im selben Tick")
	mode = _make_mode(2)
	var rec := _record(mode)
	_park(mode)
	_release_bear(mode)
	var only: Node = mode._free_walruses()[0]
	mode.collected = mode.goal - 1
	only.position = Vector2(30, 0)
	var spot := Vector2(35, 0)
	mode.fish.clear()
	mode.fish[99] = spot
	mode.tick(STEP)
	_check(rec["teams"].size() == 1 and rec["teams"][0][0] == [mode.bear_id], "Beides im selben Tick: der Bär gewinnt")
	_done(mode)


# ---------------------------------------------------------------------------
# Fische
# ---------------------------------------------------------------------------

func _test_fish() -> void:
	print("Fische")
	var mode := _make_mode(4)
	var rec := _record(mode)
	_check(mode.fish.size() == 3, "Bei 3 Walrossen liegen 3 Fische (ceil(0,75 × 3))")
	_park(mode)
	var bear: Node = _walrus(mode, mode.bear_id)
	var taker: Node = mode._free_walruses()[0]
	var id: int = mode.fish.keys()[0]
	# Der Bär sammelt nicht
	mode.fish[id] = Vector2(0, 200)
	bear.position = Vector2(0, 200)
	mode.tick(STEP)
	_check(mode.fish.has(id) and mode.collected == 0, "Der Bär sammelt keine Fische")
	bear.position = Vector2.ZERO
	# Zwei Walrosse, das nähere gewinnt
	var rival: Node = mode._free_walruses()[1]
	taker.position = Vector2(0, 200 + 30)
	rival.position = Vector2(0, 200 + 10)
	mode.tick(STEP)
	_check(not mode.fish.has(id) and mode.collected == 1, "Fisch eingesammelt, zählt einmal")
	_check(_points_of(rec, rival.peer_id) == 1 and _points_of(rec, taker.peer_id) == 0, "Das nähere Walross bekommt den Punkt")
	_check(root.get_node("Stats").get_value(rival.peer_id, "eisfische") == 1, "Statistik: ein Fisch")
	_check(mode.fish.size() == 2, "Auf dem Feld liegen jetzt 2")
	_run(mode, 1.4)
	_check(mode.fish.size() == 2, "Ersatz kommt nicht vor 1,5 s")
	_run(mode, 0.2)
	_check(mode.fish.size() == 3, "Nach 1,5 s liegt wieder der Ersatz da")
	_done(mode)
	_check(_fish_count(2) == 2 and _fish_count(12) == 9 and _fish_count(5) == 4, "Fische gleichzeitig: 2 / 9 / 4")


func _fish_count(walruses: int) -> int:
	var mode := _make_mode(walruses + 1, {}, false)
	var count: int = mode.fish.size()
	_done(mode)
	return count


# ---------------------------------------------------------------------------
# Rundenende
# ---------------------------------------------------------------------------

func _test_herd_wins() -> void:
	print("Die Herde gewinnt")
	var mode := _make_mode(4)
	var rec := _record(mode)
	_park(mode)
	_release_bear(mode)
	var victim: Node = mode._free_walruses()[0]
	victim.position = Vector2(30, 0)
	mode.tick(STEP)
	_check(not victim.alive, "Eines wurde gefangen")
	_park(mode)
	mode.collected = mode.goal - 1
	var finisher: Node = mode._free_walruses()[0]
	var spot: Vector2 = mode.fish.values()[0]
	finisher.position = spot
	mode.tick(STEP)
	_check(rec["teams"].size() == 1, "Genau ein Rundenende")
	var winners: Array = rec["teams"][0][0]
	var expected: Array = _free_ids(mode)
	winners.sort()
	expected.sort()
	_check(winners == expected and winners.size() == 2 and not winners.has(victim.peer_id) and not winners.has(mode.bear_id),
		"Nur die freien Walrosse gewinnen (%s)" % [winners])
	_check(rec["teams"][0][1] == "Die Herde gewinnt! 2 Walrosse überleben.", "Text: " + rec["teams"][0][1])
	_check(_points_of(rec, winners[0]) == 3, "Fisch 1 + Überleben 2 (%d)" % _points_of(rec, winners[0]))
	mode.tick(STEP)
	_check(rec["teams"].size() == 1, "Kein doppeltes Rundenende")
	_check(not _walrus(mode, winners[0]).controls_enabled, "Nach dem Ende steuert niemand mehr")
	_done(mode)


func _test_bear_wins() -> void:
	print("Der Bär gewinnt")
	var mode := _make_mode(3)
	var rec := _record(mode)
	_park(mode)
	_release_bear(mode)
	for w in mode._free_walruses():
		w.position = Vector2(30, 0)
		mode.tick(STEP)
		_park(mode)
	_check(rec["teams"].size() == 1 and rec["teams"][0][0] == [mode.bear_id], "Alle gefangen: der Bär gewinnt")
	_check(rec["teams"][0][1].ends_with("gewinnt als Eisbär!"), "Text: " + rec["teams"][0][1])
	_check(_points_of(rec, mode.bear_id) == 2 * 2 + 3, "Bär: 2 Fänge × 2 + Sieg 3 (%d)" % _points_of(rec, mode.bear_id))
	_done(mode)

	mode = _make_mode(3, {"rundenzeit": 10.0})
	rec = _record(mode)
	_park(mode)
	_run(mode, 9.9)
	_check(rec["teams"].is_empty(), "Vor Ablauf der Zeit läuft die Runde")
	_run(mode, 0.2)
	_check(rec["teams"].size() == 1 and rec["teams"][0][0] == [mode.bear_id], "Zeit um: der Bär gewinnt")
	_done(mode)


# ---------------------------------------------------------------------------
# Verlassen
# ---------------------------------------------------------------------------

func _test_leaving() -> void:
	print("Verlassen")
	# Bär geht im Countdown
	var mode := _make_mode(3, {}, false)
	var rec := _record(mode)
	var network: Node = root.get_node("Network")
	var bear_id: int = mode.bear_id
	network.players.erase(bear_id)
	mode.on_player_left(bear_id)
	mode.begin_round()
	_check(rec["teams"].size() == 1 and rec["teams"][0][0].is_empty(), "Bär geht im Countdown: Runde ohne Sieger")
	_check(rec["teams"][0][1] == "Der Eisbär ist geflohen!", "Text: " + rec["teams"][0][1])
	_done(mode)

	# Bär geht in der Runde
	mode = _make_mode(3)
	rec = _record(mode)
	_park(mode)
	_run(mode, 1.0)
	bear_id = mode.bear_id
	mode.on_player_left(bear_id)
	_check(rec["teams"].size() == 1 and rec["teams"][0][0].is_empty(), "Bär geht in der Runde: Runde ohne Sieger")
	_done(mode)

	# Ein freies Walross geht
	mode = _make_mode(4)
	rec = _record(mode)
	_park(mode)
	var leaver: Node = mode._free_walruses()[0]
	var goal_before: int = mode.goal
	mode.on_player_left(leaver.peer_id)
	_check(not leaver.alive and mode.goal == goal_before - 5, "Walross geht: ausgeschieden, Ziel sinkt um 5")
	_check(rec["points"].is_empty() and rec["teams"].is_empty(), "Kein Fang-Punkt, die Runde läuft weiter")
	# Das Ziel sinkt unter den Stand: die Herde gewinnt
	mode.collected = mode.goal
	mode.tick(STEP)
	_check(rec["teams"].size() == 1 and rec["teams"][0][0].size() == 2, "Ziel schon erreicht: die Herde gewinnt")
	_done(mode)

	# Das letzte freie Walross geht: der Bär gewinnt
	mode = _make_mode(2)
	rec = _record(mode)
	mode.on_player_left(mode._free_walruses()[0].peer_id)
	_check(rec["teams"].size() == 1 and rec["teams"][0][0] == [mode.bear_id], "Letztes Walross geht: der Bär gewinnt")
	_done(mode)

	# Wer gegangen ist, wird nicht mehr Bär
	mode = _make_mode(3, {}, false)
	var gone := 0
	for id in [1, 2, 3]:
		if id != mode.bear_id:
			gone = id
	mode.end_round()
	network.players.erase(gone)
	mode.on_player_left(gone)
	mode.prepare_round(2)
	_check(mode.bear_id != gone and mode.herd.walruses.size() == 2, "Gegangene kommen nicht mehr vor")
	_done(mode)
	_set_players(3)


func _test_status_text() -> void:
	print("Statuszeile")
	var mode := _make_mode(4)
	var me: int = root.get_node("Network").my_id()
	var text: String = mode.get_status_text()
	_check("Fische 0/15" in text and "Walrosse 3/3" in text and "1:15" in text, "Walross-Zeile: " + text.replace("\n", " | "))
	_check(not ("EISBÄR" in text) or me == mode.bear_id, "Nur der Bär liest „EISBÄR“")
	var as_bear: int = mode.bear_id
	root.get_node("Network").players = root.get_node("Network").players.duplicate()
	_check(mode.get_stat_columns() == [["Fänge", "faenge"], ["Fische", "eisfische"], ["Bär verjagt", "verjagt"]], "Statistik-Spalten")
	_check(as_bear > 0, "Es gibt einen Bären")
	_done(mode)


# ---------------------------------------------------------------------------
# Gemeinsam brüllen
# ---------------------------------------------------------------------------

func _test_roar_pact() -> void:
	print("RoarPact")
	var script: GDScript = load("res://modes/eisbaer/roar_pact.gd")
	var table := {1: 1, 2: 2, 6: 2, 7: 3, 9: 3, 10: 4, 11: 4}
	for free: int in table:
		_check(script.needed(free) == table[free], "%d freie Walrosse: %d Schreie" % [free, table[free]])
	var pact: RefCounted = script.new()
	pact.add(1, 2, 10.0)
	_check(pact.roarers(10.99, 1.0) == [1], "Fenster knapp innen")
	_check(pact.roarers(11.01, 1.0).is_empty(), "Fenster knapp außen")
	pact.add(1, 3, 10.5)
	_check(pact.roarers(10.6, 1.0) == [1], "Doppelter Schreier zählt einmal")
	pact.add(2, 1, 10.5)
	_check(pact.roarers(10.6, 1.0) == [1], "Stufe 1 zählt nicht")
	pact.add(2, 2, 10.5)
	_check(pact.roarers(10.6, 1.0, script.min_level(1)) == [1], "Letztes Walross: nur ein Urschrei zählt")
	pact.remove(1)
	_check(pact.roarers(10.6, 1.0) == [2], "remove: gefangen oder gegangen")
	pact.clear()
	_check(pact.roarers(10.6, 1.0).is_empty(), "clear: niemand mehr")


func _cry(mode: Node, id: int, level: int = 2) -> void:
	var w: Node = _walrus(mode, id)
	w.cry_cd = 0.0
	mode.herd._on_battle_cry_requested(id, level, 0.0)


## Bär frei in der Mitte, alle freien Walrosse in Brüll-Reichweite, aber nicht
## in Fangweite.
func _gather(mode: Node) -> Array[int]:
	_park(mode)
	_release_bear(mode)
	var ids := _free_ids(mode)
	for i in ids.size():
		_walrus(mode, ids[i]).position = Vector2.from_angle(i * 0.5) * 300.0
	mode.fish.clear()
	return ids


func _test_cry_pushes() -> void:
	print("Druckwelle: nur zwischen Walross und Bär")
	var mode := _make_mode(3)
	var herd: Node = mode.herd
	_check(herd.cry_effect.is_valid(), "Der Modus setzt cry_effect")
	var free := _free_ids(mode)
	var a: Node = _walrus(mode, free[0])
	var b: Node = _walrus(mode, free[1])
	var bear: Node = _walrus(mode, mode.bear_id)
	a.position = Vector2(100, 0)
	b.position = Vector2(150, 0)
	bear.position = Vector2(100, 80)
	for w: Node in [a, b, bear]:
		w.last_touched_by = 0
	mode._on_cry_effect(a, b, 2, 1.0)
	_check(b.last_touched_by == 0, "Walross → Walross: kein Stoß")
	mode._on_cry_effect(a, bear, 2, 1.0)
	_check(bear.last_touched_by == a.peer_id, "Walross → Bär: Stoß")
	mode._on_cry_effect(bear, b, 2, 1.0)
	_check(b.last_touched_by == bear.peer_id, "Bär → Walross: Stoß")
	_done(mode)

	# Die ausgelagerte Druckwelle rechnet wie bisher (Stärke, Reichweite, Gegenschrei)
	for case in [[2, 90.0, 1.0, 420.0 * 0.75], [2, 90.0, 0.35, 420.0 * 0.75 * 0.35],
			[3, 135.0, 1.0, 640.0 * 0.75], [1, 200.0, 1.0, 0.0]]:
		mode = _make_mode(3, {}, false, true)
		for w: Node in mode.herd.walruses.values():
			w.set_physics_process(false)
		mode.set_physics_process(false)
		mode.herd.set_physics_process(false)
		free = _free_ids(mode)
		a = _walrus(mode, free[0])
		b = _walrus(mode, free[1])
		a.place_at(Vector2.ZERO, 0.0)
		b.place_at(Vector2(case[1], 0), 0.0)
		_walrus(mode, mode.bear_id).place_at(Vector2(0, -400), 0.0)
		b.linear_damp = 0.0
		for i in 3:
			await physics_frame
		mode.herd.push_by_cry(a, b, case[0], case[2])
		for i in 2:
			await physics_frame
		_check(absf(b.linear_velocity.x - case[3]) < maxf(case[3] * 0.08, 1.0),
			"push_by_cry Stufe %d, %d px, Faktor %.2f: %d px/s" % [case[0], case[1], case[2], b.linear_velocity.x])
		_done(mode)


func _test_roar_in_mode() -> void:
	print("Schwelle im Modus")
	var mode := _make_mode(4)
	var rec := _record(mode)
	var texts := []
	mode.announcement.connect(func(text, _duration): texts.append(text))
	var ids := _gather(mode)
	var hunt: int = mode.BearState.HUNT
	mode.tick(STEP)
	_check(mode.roar_needed == 2 and mode.roar_ids.is_empty(), "Anzeige: 0 von 2")
	_check("Zusammen brüllen: 2" in mode.get_status_text(), "Statuszeile: Zusammen brüllen: 2")
	_cry(mode, ids[0], 1)
	_cry(mode, ids[1], 1)
	_check(mode.bear_state == hunt, "Grunzen zählt nicht")
	_cry(mode, ids[0])
	_check(mode.bear_state == hunt and mode.roar_ids == [ids[0]], "Einer reicht nicht, Anzeige: 1 von 2")
	_cry(mode, ids[0])
	_check(mode.bear_state == hunt, "Zweimal derselbe reicht nicht")
	_run(mode, 1.1)
	_check(mode.roar_ids.is_empty(), "Nach 1 s leert sich die Anzeige")
	_cry(mode, ids[1])
	_check(mode.bear_state == hunt, "Außerhalb des Fensters reicht es nicht")
	_run(mode, 1.1)
	_walrus(mode, ids[0]).position = Vector2(425, 0)
	_cry(mode, ids[0])
	_cry(mode, ids[1])
	_check(mode.bear_state == hunt, "Zu weit weg zählt nicht (425 px)")
	_walrus(mode, ids[0]).position = Vector2(415, 0)
	_cry(mode, ids[0])
	_check(mode.bear_state == mode.BearState.FLEE, "Zwei nah genug: der Bär flieht")
	_check(is_equal_approx(mode.bear_state_until - mode.elapsed, 4.0), "Flucht dauert 4 s")
	_check(texts == ["BÄR VERJAGT!"], "Ansage „BÄR VERJAGT!“")
	_check(_points_of(rec, ids[0]) == 1 and _points_of(rec, ids[1]) == 1 and _points_of(rec, ids[2]) == 0,
		"Jeder Schreier bekommt 1 Punkt")
	var stats: Node = root.get_node("Stats")
	_check(stats.get_value(ids[0], "verjagt") == 1 and stats.get_value(ids[2], "verjagt") == 0, "Statistik: verjagt")
	_check("Bär flieht!" in mode.get_status_text(), "Statuszeile: Bär flieht!")
	_done(mode)

	print("Ein Fang senkt die Schwelle")
	mode = _make_mode(8)
	ids = _gather(mode)
	_cry(mode, ids[0])
	_cry(mode, ids[1])
	_check(mode.bear_state == hunt and mode.roar_needed == 3, "7 frei: zwei reichen nicht")
	_walrus(mode, ids[6]).position = Vector2(30, 0)
	mode.tick(STEP)
	_check(mode.bear_state == mode.BearState.FLEE, "Nach dem Fang (6 frei) reichen zwei")
	_done(mode)

	print("Ein gefangener Schreier zählt nicht mehr")
	mode = _make_mode(5)
	ids = _gather(mode)
	_cry(mode, ids[0])
	_walrus(mode, ids[0]).position = Vector2(30, 0)
	mode.tick(STEP)
	_cry(mode, ids[1])
	_check(mode.bear_state == hunt and mode.roar_ids == [ids[1]], "Nur der freie Schreier zählt")
	_done(mode)

	print("Letztes Walross")
	mode = _make_mode(2)
	ids = _gather(mode)
	_cry(mode, ids[0], 2)
	_check(mode.bear_state == hunt, "Brüllen reicht allein nicht")
	_walrus(mode, ids[0]).megaphone = true
	_cry(mode, ids[0], 1)
	_check(mode.bear_state == mode.BearState.FLEE, "Ein Urschrei (hier per Megafon) reicht")
	_check(is_equal_approx(mode.bear_state_until - mode.elapsed, 2.0), "Flucht allein nur 2 s")
	_done(mode)


func _test_flight() -> void:
	print("Flucht und Pause")
	var mode := _make_mode(4)
	var ids := _gather(mode)
	var bear: Node = _walrus(mode, mode.bear_id)
	_cry(mode, ids[0])
	_cry(mode, ids[1])
	_check(not bear.controls_enabled, "Der fliehende Bär steuert nicht")
	_check(is_equal_approx(bear.wind.length(), 380.0), "Er läuft mit 380 px/s")
	var nearest := INF
	for id in ids:
		nearest = minf(nearest, mode._flee_target.distance_to(_walrus(mode, id).position))
	_check(is_equal_approx(mode._flee_target.length(), mode.field.radius * 0.85) and nearest > mode.field.radius * 0.85,
		"Fluchtpunkt liegt am Rand, weg von der Herde")
	_walrus(mode, ids[2]).position = Vector2(30, 0)
	_run(mode, 3.8)
	_check(mode.bear_state == mode.BearState.FLEE and _free_ids(mode).has(ids[2]), "Er fängt niemanden (3,8 s)")
	_walrus(mode, ids[2]).position = Vector2(0, -300)
	_run(mode, 0.3)
	_check(mode.bear_state == mode.BearState.IMMUNE, "Nach 4 s ist er unbeeindruckt")
	_check(bear.controls_enabled and bear.wind == Vector2.ZERO, "… und wieder steuerbar, ohne Wind")
	_check("Bär unbeeindruckt (6 s)" in mode.get_status_text(), "Statuszeile: " + mode.get_status_text().replace("\n", " | "))
	_cry(mode, ids[0])
	_cry(mode, ids[1])
	_check(mode.bear_state == mode.BearState.IMMUNE and mode.roar_ids.is_empty(), "In der Pause zählen Schreie nicht")
	_run(mode, 5.6)
	_check(mode.bear_state == mode.BearState.IMMUNE, "Kurz vor Ablauf noch immun")
	_run(mode, 0.5)
	_check(mode.bear_state == mode.BearState.HUNT, "Nach 6 s wieder zu verjagen")
	_cry(mode, ids[0])
	_cry(mode, ids[1])
	_check(mode.bear_state == mode.BearState.FLEE, "… und er flieht erneut")
	_done(mode)


func _test_flight_reset() -> void:
	print("Rundenende während der Flucht")
	var mode := _make_mode(4)
	var ids := _gather(mode)
	var bear: Node = _walrus(mode, mode.bear_id)
	_cry(mode, ids[0])
	_cry(mode, ids[1])
	mode.collected = mode.goal
	mode.tick(STEP)
	_check(mode.finished and bear.wind == Vector2.ZERO, "Rundenende: kein Wind mehr")
	_check(not bear.controls_enabled, "Rundenende: Steuerung bleibt aus")
	bear.wind = Vector2(380, 0)
	mode.end_round()
	_check(bear.wind == Vector2.ZERO and mode.bear_state == mode.BearState.HUNT, "end_round: Wind und Zustand zurück")
	mode.prepare_round(2)
	var next: Node = _walrus(mode, mode.bear_id)
	_check(next.wind == Vector2.ZERO and mode.roar_ids.is_empty(), "Neue Runde: kein Wind, keine alten Schreie")
	for w: Node in mode.herd.walruses.values():
		w.set_physics_process(false)
	mode.begin_round()
	_release_bear(mode)
	_check(next.controls_enabled, "Neue Runde: der Bär ist wieder steuerbar")
	_done(mode)


func _test_flight_moves() -> void:
	print("Flucht mit Physik")
	var mode := _make_mode(3, {}, false, true)
	mode.set_physics_process(false)
	mode.begin_round()
	for i in 3:
		await physics_frame
	var bear: Node = _walrus(mode, mode.bear_id)
	var free := _free_ids(mode)
	_walrus(mode, free[0]).place_at(Vector2(230, 40), 0.0)
	_walrus(mode, free[1]).place_at(Vector2(230, -40), 0.0)
	for i in 3:
		await physics_frame
	_cry(mode, free[0])
	_cry(mode, free[1])
	_check(mode.bear_state == mode.BearState.FLEE, "Flucht läuft")
	var target: Vector2 = mode._flee_target
	var before: float = bear.position.distance_to(target)
	for i in 90:
		mode._update_bear_state(bear)
		await physics_frame
	_check(bear.position.distance_to(target) < before - 100.0,
		"Der Bär läuft von selbst zum Fluchtpunkt (%d → %d px)" % [before, bear.position.distance_to(target)])
	_done(mode)


# ---------------------------------------------------------------------------
# Physik und Bots
# ---------------------------------------------------------------------------

func _test_wall_holds() -> void:
	print("Wall hält")
	var mode := _make_mode(3, {}, false, true)
	var field: Node = mode.field
	var w: Node = mode._free_walruses()[0]
	var worst := 0.0
	for angle in [0.0, 1.0, 2.5, 4.0]:
		var dir := Vector2.from_angle(angle)
		w.position = dir * (field.radius - 120.0)
		w.linear_velocity = dir * 2000.0
		for i in 90:
			await physics_frame
			worst = maxf(worst, w.position.length())
	_check(worst < field.radius + 20.0, "Mit 2000 px/s bleibt das Walross im Feld (%d von %d px)" % [worst, field.radius])
	_done(mode)


func _test_bots_play_match() -> void:
	print("Bots spielen ein Match")
	var mode := _make_mode(5, {"runden": "3", "rundenzeit": 12.0}, false, true)
	var rec := _record(mode)
	var rounds := 0
	var round_number := 1
	var driven := true
	while not mode.is_match_over({}, rounds) and rounds < 3:
		if rounds > 0:
			round_number += 1
			mode.prepare_round(round_number)
		for id in mode.player_ids:
			mode.herd.add_bot(id)
		mode.begin_round()
		var frames := 0
		while not mode.finished and frames < 1500:
			await physics_frame
			frames += 1
		driven = driven and mode.finished
		mode.end_round()
		rounds += 1
	_check(driven, "Jede Runde endet von selbst")
	_check(rounds == 3 and mode.is_match_over({}, rounds), "Match mit 3 Runden ist nach 3 Runden vorbei")
	_check(rec["teams"].size() == 3, "Drei Rundenenden gemeldet (%d)" % rec["teams"].size())
	mode.free()


func _check(ok: bool, text: String) -> void:
	print(("  ok    " if ok else "  FEHLER ") + text)
	if not ok:
		_fails += 1
