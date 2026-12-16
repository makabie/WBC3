extends SceneTree
## Automatischer Test des Bauchrutsch-Rennens (Paket 1: Strecke, Startplätze,
## Umläufe, Plätze, Ziel, Nachlauf, Zeitlimit, Wände, Bots) und der
## Kern-Haken place_at() und bot_driver. Paket 2: Schrei-Bremse (Haken
## cry_effect / cry_radius, Walrus.brake(), roar_slows). Paket 3: Hindernisse
## (Eisberge, Löcher, offene Kanten, Blankeis, Fischschwärme), Walrus.revive(),
## drei Strecken mit Bauregeln, Zufall, Bot-Rennen je Strecke.
## Start: Godot_console.exe --headless --path . -s res://tests/test_rennen.gd
##
## Der Modus läuft ohne Netzwerk (Host = dieser PC). Die Uhr wird von Hand
## weitergestellt: mode.tick() – genau wie im Physik-Tick des Modus.

const STEP := 0.05

var _fails := 0


func _initialize() -> void:
	await process_frame
	_test_registry()
	_test_track()
	_test_projection()
	_test_grid()
	_test_parking()
	_test_progress()
	_test_progress_ties()
	await _test_place_at()
	_test_setup_values()
	_test_full_race()
	_test_no_progress_by_zigzag()
	_test_nachlauf()
	_test_zeitlimit()
	_test_zeitlimit_leader()
	_test_player_left()
	_test_start_order()
	_test_status_and_state()
	_test_bot_driver_hook()
	_test_bot_negative_id()
	await _test_walls()
	await _test_bot_race()
	_test_cry_hooks_default()
	_test_walrus_brake()
	_test_cry_brake()
	_test_cry_strongest_and_counter()
	_test_cry_lapped_and_finished()
	await _test_brake_physics()
	_test_resolve()
	_test_build_rules()
	_test_hazard_data()
	await _test_revive()
	await _test_hole_fall_and_return()
	await _test_edge_fall()
	_test_fish_slip()
	_test_ice_friction()
	_test_hazards_off()
	await _test_iceberg_bounce()
	_test_zufall_rounds()
	await _test_bot_race_track("robbenbucht")
	await _test_bot_race_track("eisbergpass")
	await _test_bot_race_track("gletscherring")

	root.get_node("Network").players = {}
	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------------------
# Hilfen
# ---------------------------------------------------------------------------

## Rennen mit `count` Walrossen, Runde 1 vorbereitet und gestartet. Ohne
## Physik-Bilder läuft nur, was die Tests selbst anstoßen (physics = false).
func _make_mode(count: int = 3, extra: Dictionary = {}, physics: bool = false) -> Node:
	var network: Node = root.get_node("Network")
	var players := {}
	var ids: Array[int] = []
	for i in count:
		players[i + 1] = {"name": "Walross %d" % (i + 1), "color": i}
		ids.append(i + 1)
	network.players = players
	root.get_node("Stats").reset(ids)
	root.get_node("InputSync").clear()
	var mode: Node = load("res://modes/rennen/rennen.tscn").instantiate()
	mode.settings = root.get_node("ModeRegistry").get_settings("rennen")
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
	mode.begin_round()
	return mode


func _done(mode: Node) -> void:
	mode.end_round()
	mode.free()


func _record(mode: Node) -> Dictionary:
	var rec := {"points": [], "finished": [], "texts": []}
	mode.points_awarded.connect(func(id, points, reason): rec["points"].append([id, points, reason]))
	mode.round_finished.connect(func(winner): rec["finished"].append(winner))
	mode.announcement.connect(func(text, _d): rec["texts"].append(text))
	return rec


func _walrus(mode: Node, id: int) -> Node:
	return mode.herd.get_walrus(id)


## Walross auf den Weg `dist` der Strecke setzen (Mittellinie) und einen Tick
## laufen lassen. In Schritten von 200 px (project() sucht nur ±240 px).
func _drive_to(mode: Node, id: int, dist: float) -> void:
	var w: Node = _walrus(mode, id)
	var current: float = mode.progress.dist(id)
	while current < dist:
		current = minf(current + 200.0, dist)
		w.position = mode.track.point_at(current)
		mode.tick(STEP)


## Walross auf die Mittellinie bei s setzen, ohne unterwegs durch Löcher zu
## fahren (nur für Sprünge unter einer halben Streckenlänge).
func _jump_to(mode: Node, id: int, s: float) -> void:
	_walrus(mode, id).position = mode.track.point_at(s)
	mode.progress.update(id, s)


func _new_track() -> Node:
	var track: Node = load("res://modes/rennen/race_track.gd").new()
	track.build(load("res://modes/rennen/race_tracks.gd").get_def("gletscherring"))
	return track


# ---------------------------------------------------------------------------
# Modusliste, Strecke
# ---------------------------------------------------------------------------

func _test_registry() -> void:
	print("Modus-Liste")
	var registry: Node = root.get_node("ModeRegistry")
	_check(registry.has_mode("rennen"), "Rennen steht in config/spielmodi.cfg")
	_check(registry.get_mode_ids()[0] == "eisscholle", "Eisscholle bleibt der erste Modus (Standard)")
	_check(ResourceLoader.exists(registry.get_scene_path("rennen")), "Szene des Rennens existiert")
	var options: Array = registry.get_lobby_options("rennen")
	_check(options.size() == 3 and options[0]["key"] == "umlaeufe"
		and options[0]["werte"].keys() == ["2", "3", "5"], "Lobby-Option „Umläufe“: 2, 3, 5")
	_check(options[1]["key"] == "strecke" and options[1]["werte"].keys() == ["gletscherring", "robbenbucht", "eisbergpass", "zufall"],
		"Lobby-Option „Strecke“: drei Strecken und Zufall")
	_check(options[2]["key"] == "hindernisse" and not options[2].has("werte"), "Lobby-Häkchen „Hindernisse“")
	_check(registry.default_options("rennen") == {"umlaeufe": "3", "strecke": "gletscherring", "hindernisse": true},
		"Standard: 3 Umläufe, Gletscherring, Hindernisse an")
	_check(registry.get_settings("rennen").get("punkte_plaetze") == [5, 3, 2, 1], "Punkte 5/3/2/1")


func _test_track() -> void:
	print("Strecke")
	var a := _new_track()
	var b := _new_track()
	_check(a.length >= 5000.0 and a.length <= 8000.0, "Länge 5000–8000 px (%.0f)" % a.length)
	_check(a.length == b.length and a.line_points() == b.line_points(), "Zweimal gebaut = identisch")
	_check(a.point_at(0.0).distance_to(Vector2(300, 650)) < 1.0, "Startlinie bei (300, 650)")
	_check(a.tangent_at(0.0).dot(Vector2.RIGHT) > 0.99, "Fahrtrichtung an der Startlinie: nach rechts")
	_check(a.point_at(a.length + 100.0).distance_to(a.point_at(100.0)) < 0.01, "s läuft im Kreis")
	var ok := true
	var last: Vector2 = a.point_at(0.0)
	for i in range(1, 400):
		var p: Vector2 = a.point_at(a.length * i / 400.0)
		ok = ok and p.distance_to(last) < 40.0
		last = p
	_check(ok, "Linie ist lückenlos")
	# Getrennte Streckenteile weit genug auseinander (Breite + 140 px)
	var far_enough := true
	var pts: PackedVector2Array = a.line_points()
	for i in range(0, pts.size(), 4):
		for j in range(0, pts.size(), 4):
			var along: float = absf(float(i - j)) * a.length / pts.size()
			along = minf(along, a.length - along)
			if along > 900.0 and pts[i].distance_to(pts[j]) < a.width + 140.0:
				far_enough = false
	_check(far_enough, "Getrennte Streckenteile mindestens Breite + 140 px auseinander")
	_check(a.get_node_or_null("Waende") == null, "Ohne build_walls() keine Physik")
	a.build_walls()
	_check(a.get_node("Waende").get_shape_owners().size() > 100, "Wände aus vielen kurzen Stücken")
	a.free()
	b.free()


func _test_projection() -> void:
	print("Abfragen auf der Strecke")
	var track := _new_track()
	var hit: Dictionary = track.project(track.point_at(1000.0), -1.0)
	_check(absf(hit["s"] - 1000.0) < 25.0 and absf(hit["lateral"]) < 2.0, "Punkt auf der Linie: s und lateral stimmen")
	var side: Vector2 = track.point_at(1000.0) + track.tangent_at(1000.0).orthogonal() * 100.0
	var left: Dictionary = track.project(side, 1000.0)
	var right: Dictionary = track.project(track.point_at(1000.0) - track.tangent_at(1000.0).orthogonal() * 100.0, 1000.0)
	_check(left["lateral"] < 0.0 and right["lateral"] > 0.0 and absf(absf(left["lateral"]) - 100.0) < 3.0,
		"lateral: links negativ (innen), rechts positiv (außen), Betrag 100")
	# Ein Punkt neben dem Streckenteil gegenüber: mit Hinweis kein Sprung
	var other: Vector2 = track.point_at(track.length / 2.0)
	var near_hint: Dictionary = track.project(other, 100.0)
	_check(absf(near_hint["s"] - track.length / 2.0) > 1000.0, "Mit Hinweis springt project nicht zum anderen Streckenteil")
	var anywhere: Dictionary = track.project(other, -1.0)
	_check(absf(anywhere["s"] - track.length / 2.0) < 25.0, "hint < 0: überall suchen")
	track.free()


func _test_grid() -> void:
	print("Startaufstellung")
	var track := _new_track()
	for count in range(2, 13):
		var spots: Array = track.grid_positions(count)
		var ok := spots.size() == count
		for i in spots.size():
			var hit: Dictionary = track.project(spots[i], -1.0)
			var behind: bool = hit["s"] > track.length / 2.0 # vor der Linie auf der Zielgeraden
			if not behind or absf(hit["lateral"]) > track.width / 2.0 - 26.0 - 5.0:
				ok = false
			for j in i:
				if spots[i].distance_to(spots[j]) < 2.0 * 26.0 + 4.0:
					ok = false
		_check(ok, "%d Spieler: Startplätze auf der Strecke, hinter der Linie, ohne Überlappung" % count)
	var order_ok := true
	var spots: Array = track.grid_positions(12)
	for i in range(2, 12):
		order_ok = order_ok and track.project(spots[i], -1.0)["s"] < track.project(spots[i - 2], -1.0)["s"]
	_check(order_ok, "Platz 0 steht vorn, jede Reihe weiter hinten")
	var straight: bool = track.tangent_at(track.length - 520.0).dot(track.tangent_at(0.0)) > 0.999
	_check(straight, "520 px vor der Startlinie ist die Strecke gerade")
	track.free()


func _test_parking() -> void:
	print("Zielscholle")
	var track := _new_track()
	var spots: Array = track.parking_positions(12)
	var ok := spots.size() == 12
	for i in spots.size():
		if track.distance_to_line(spots[i]) < track.width / 2.0 + track.WALL_THICKNESS + 26.0:
			ok = false
		for j in i:
			if spots[i].distance_to(spots[j]) < 2.0 * 26.0 + 4.0:
				ok = false
	_check(ok, "12 Plätze außerhalb der Wand, ohne Überlappung")
	var rect: Rect2 = track.parking_rect()
	var clear := true
	for i in 200:
		var p: Vector2 = track.point_at(track.length * i / 200.0)
		if rect.grow(track.width / 2.0 + track.WALL_THICKNESS).has_point(p):
			clear = false
	_check(clear, "Zielscholle liegt auf keinem Streckenteil")
	track.free()


# ---------------------------------------------------------------------------
# Rennlogik
# ---------------------------------------------------------------------------

func _test_progress() -> void:
	print("Umläufe und Plätze (RaceProgress)")
	var p := RaceProgress.new()
	var length := 6000.0
	p.setup(length, 3, {1: length - 100.0, 2: length - 200.0})
	_check(p.dist(1) == -100.0 and p.dist(2) == -200.0, "Start hinter der Linie: negativer Weg")
	_check(p.lap(1) == 1, "Umlauf 1 vor dem Start")
	# Über die Linie
	for s in [0.0, 500.0]:
		p.update(1, s)
	_check(is_equal_approx(p.dist(1), 500.0), "Linie überfahren: Weg 500")
	_check(p.rank_of(1) == 1 and p.rank_of(2) == 2, "Platz nach Weg")
	# Ein voller Umlauf
	var s := 500.0
	for i in 12:
		s = fposmod(s + 500.0, length)
		p.update(1, s)
	_check(is_equal_approx(p.dist(1), 6500.0) and p.lap(1) == 2, "Voller Umlauf zählt: Weg 6500, Umlauf 2")
	# Zurück über die Linie zieht ab
	p.setup(length, 3, {1: 300.0})
	p.update(1, 100.0)
	p.update(1, length - 100.0)
	_check(is_equal_approx(p.dist(1), -100.0), "Rückwärts über die Linie: Weg wird negativ")
	_check(p.lap(1) == 1, "Umlauf nie unter 1")
	# Ziel
	p.setup(length, 2, {1: 0.0, 2: 0.0})
	var dist := 0.0
	while dist < 2.0 * length - 600.0:
		dist += 600.0
		p.update(1, fposmod(dist, length))
	_check(p.end_tick(10.0).is_empty() and not p.is_finished(1), "Kurz vor dem Ziel: noch nicht im Ziel")
	p.update(1, fposmod(dist + 600.0, length))
	var done := p.end_tick(42.0)
	_check(done == [1] and p.finish_place(1) == 1 and p.finish_time(1) == 42.0, "Ziel bei Umläufe · Länge: Platz 1")
	_check(p.lap(1) == 2, "Umlauf bleibt bei der Höchstzahl")
	p.update(1, 100.0)
	_check(p.dist(1) >= 2.0 * length, "Im Ziel zählt der Weg nicht mehr")


func _test_progress_ties() -> void:
	print("Gleichstand im Ziel (RaceProgress)")
	var p := RaceProgress.new()
	# Länge 1000, ein Umlauf, Schritte unter der halben Länge
	var steps := {7: [400.0, 800.0, 200.0], 3: [400.0, 800.0, 100.0], 5: [400.0, 800.0, 100.0]}
	p.setup(1000.0, 1, {7: 0.0, 3: 0.0, 5: 0.0})
	for k in 3:
		for id in steps:
			p.update(id, steps[id][k])
	_check(p.end_tick(2.0) == [7, 3, 5], "Größerer Überschuss zuerst, dann kleinere Peer-ID")
	_check(p.ranking() == [7, 3, 5] and p.finish_place(5) == 3, "Plätze 1, 2, 3 vergeben")
	p.setup(1000.0, 1, {7: 0.0, 3: 0.0})
	for k in 3:
		p.update(3, steps[3][k])
		p.update(7, [400.0, 800.0, 100.0][k])
	_check(p.end_tick(2.0) == [3, 7], "Gleicher Überschuss: kleinere Peer-ID zuerst")
	p.setup(1000.0, 2, {4: 0.0, 2: 0.0})
	_check(p.ranking() == [2, 4], "Gleicher Weg: kleinere Peer-ID zuerst")
	# Wer früher im Ziel ist, bleibt vor dem, der später mit mehr Überschuss kommt
	p.setup(1000.0, 1, {1: 0.0, 2: 0.0})
	for s in [400.0, 800.0, 200.0]:
		p.update(1, s)
	p.end_tick(5.0)
	for s in [400.0, 800.0, 100.0 + 300.0, 700.0, 100.0]:
		p.update(2, s)
	p.end_tick(6.0)
	_check(p.ranking() == [1, 2], "Früher im Ziel zählt vor dem Überschuss")


func _test_full_race() -> void:
	print("Rennablauf")
	var mode := _make_mode(3, {"umlaeufe": "2"})
	var rec := _record(mode)
	_check(mode.laps() == 2 and mode.progress.laps == 2, "Umläufe aus der Lobby-Option (Text „2“)")
	var length: float = mode.track.length
	_check(mode.progress.dist(1) < 0.0 and mode.progress.dist(2) < 0.0, "Alle starten hinter der Linie")
	_check(_walrus(mode, 1).controls_enabled, "Steuerung an nach begin_round")
	# 2 fährt vor, 1 folgt, 3 bleibt stehen
	_drive_to(mode, 2, length * 0.8)
	_check(mode.progress.rank_of(2) == 1, "Wer vorn fährt, ist Erster")
	_check(rec["texts"].is_empty(), "Noch kein „Letzter Umlauf!“ im ersten Umlauf")
	_drive_to(mode, 2, length * 1.3)
	_check(rec["texts"] == ["Letzter Umlauf!"], "„Letzter Umlauf!“ einmal, wenn der Erste ihn beginnt")
	_drive_to(mode, 2, length * 1.5)
	_check(rec["texts"].size() == 1, "… und nicht noch einmal")
	_drive_to(mode, 2, length * 2.0 + 10.0)
	_check(mode.progress.finish_place(2) == 1, "Zieleinlauf: Platz 1")
	_check(rec["points"] == [[2, 5, "Platz 1"]], "5 Punkte für Platz 1 (%s)" % [rec["points"]])
	var parked: Node = _walrus(mode, 2)
	_check(not parked.controls_enabled, "Im Ziel: Steuerung aus")
	_check(mode.track.parking_rect().has_point(parked.position), "Im Ziel: auf der Zielscholle")
	_check(rec["finished"].is_empty(), "Rennen läuft weiter, solange andere fahren")
	_drive_to(mode, 1, length * 2.0 + 10.0)
	_check(rec["points"].back() == [1, 3, "Platz 2"], "3 Punkte für Platz 2")
	_drive_to(mode, 3, length * 2.0 + 10.0)
	_check(rec["points"].back() == [3, 2, "Platz 3"], "2 Punkte für Platz 3")
	_check(rec["finished"] == [2], "Alle im Ziel: Rennen vorbei, Sieger = Platz 1")
	_check(root.get_node("Stats").get_value(2, "rennsiege") == 1, "Statistik: Rennsieg")
	mode.tick(STEP)
	_check(rec["finished"].size() == 1, "round_finished nur einmal")
	_done(mode)

	# Fünf Plätze: Platz 5 geht leer aus
	mode = _make_mode(5, {"umlaeufe": "1"})
	rec = _record(mode)
	for id in [1, 2, 3, 4, 5]:
		_drive_to(mode, id, mode.track.length + 10.0 + id)
	_check(rec["points"].map(func(p): return p[1]) == [5, 3, 2, 1] and rec["points"].size() == 4,
		"Punkte nur für die ersten vier Plätze (%s)" % [rec["points"]])
	_check(rec["finished"].size() == 1, "Fünfter im Ziel beendet das Rennen")
	_done(mode)


func _test_no_progress_by_zigzag() -> void:
	print("Hin und Her bringt nichts")
	var mode := _make_mode(2, {"umlaeufe": "2"})
	var w: Node = _walrus(mode, 1)
	var before: float = mode.progress.dist(1)
	for i in 60:
		w.position = mode.track.point_at(40.0 if i % 2 == 0 else -40.0)
		mode.tick(STEP)
	var after: float = mode.progress.dist(1)
	_check(absf(after - before) < 120.0, "Hin und Her über die Linie: Weg bleibt (%.0f → %.0f)" % [before, after])
	w.position = mode.track.point_at(mode.track.length - 300.0)
	mode.tick(STEP)
	_check(mode.progress.dist(1) < 0.0 and mode.progress.lap(1) == 1, "Rückwärts über die Linie: kein Umlauf gewonnen")
	_done(mode)


func _test_nachlauf() -> void:
	print("Nachlauf")
	var mode := _make_mode(3, {"umlaeufe": "1", "nachlauf": 25.0})
	var rec := _record(mode)
	_drive_to(mode, 3, mode.track.length + 20.0)
	_drive_to(mode, 1, 3000.0)
	mode.elapsed += 24.0
	mode.tick(STEP)
	_check(rec["finished"].is_empty(), "24 s nach dem ersten Zieleinlauf läuft das Rennen noch")
	mode.elapsed += 2.0
	mode.tick(STEP)
	_check(rec["finished"] == [3], "Nach 25 s Nachlauf endet es, Sieger = Platz 1")
	_check(rec["points"] == [[3, 5, "Platz 1"]], "Wer nicht im Ziel ist, geht leer aus")
	_check(not _walrus(mode, 1).controls_enabled, "Steuerung aus am Ende")
	_done(mode)


func _test_zeitlimit() -> void:
	print("Zeitlimit")
	var mode := _make_mode(3, {"umlaeufe": "5", "zeitlimit": 60.0})
	var rec := _record(mode)
	_drive_to(mode, 2, 3000.0)
	_drive_to(mode, 1, 1000.0)
	mode.elapsed = 59.0
	mode.tick(STEP)
	_check(rec["finished"].is_empty(), "Vor dem Zeitlimit läuft es")
	mode.elapsed = 61.0
	mode.tick(STEP)
	_check(rec["finished"] == [2], "Zeitlimit ohne Zieleinlauf: der Führende gewinnt")
	_check(rec["points"] == [[2, 5, "Führender"]], "… und bekommt die Punkte für Platz 1 (%s)" % [rec["points"]])
	_done(mode)


func _test_zeitlimit_leader() -> void:
	print("Zeitlimit mit Zieleinlauf")
	var mode := _make_mode(3, {"umlaeufe": "1", "zeitlimit": 30.0, "nachlauf": 100.0})
	var rec := _record(mode)
	_drive_to(mode, 1, mode.track.length + 30.0)
	_drive_to(mode, 2, 4000.0)
	mode.elapsed = 31.0
	mode.tick(STEP)
	_check(rec["finished"] == [1], "Zeitlimit: Platz 1 gewinnt")
	_check(rec["points"] == [[1, 5, "Platz 1"]], "Keine Zusatzpunkte für Fahrer ohne Zieleinlauf")
	_done(mode)


func _test_player_left() -> void:
	print("Spieler verlässt das Rennen")
	var mode := _make_mode(3, {"umlaeufe": "1"})
	var rec := _record(mode)
	_drive_to(mode, 1, mode.track.length + 20.0)
	_drive_to(mode, 2, mode.track.length + 20.0)
	_check(rec["finished"].is_empty(), "Nummer 3 fährt noch")
	mode.on_player_left(3)
	_check(not mode.progress.has_racer(3), "Wer geht, ist aus der Wertung")
	_check(not _walrus(mode, 3).alive, "Das Walross fällt ins Wasser")
	_check(rec["finished"] == [1], "Alle übrigen im Ziel: Rennen endet")
	_done(mode)
	# Alle gehen
	mode = _make_mode(2, {"umlaeufe": "1"})
	rec = _record(mode)
	mode.on_player_left(1)
	mode.on_player_left(2)
	_check(rec["finished"] == [0], "Niemand mehr da: kein Sieger")
	_done(mode)


func _test_start_order() -> void:
	print("Startreihenfolge")
	var mode := _make_mode(4, {"umlaeufe": "1"})
	var first: Array = mode.progress.ranking()
	_check(first.size() == 4, "Vier Fahrer in der Wertung")
	var finish_order := [3, 1, 4, 2]
	for id in finish_order:
		_drive_to(mode, id, mode.track.length + 10.0)
	mode.end_round()
	mode.prepare_round(2)
	# Letzter des ersten Rennens steht vorn: größtes s (am nächsten an der Linie) = vorn
	var gaps := {}
	for id in [1, 2, 3, 4]:
		gaps[id] = -mode.progress.dist(id)
	var by_front: Array = gaps.keys()
	by_front.sort_custom(func(a, b): return gaps[a] < gaps[b])
	_check(by_front == [2, 4, 1, 3], "Zweites Rennen: umgekehrte Reihenfolge (%s)" % [by_front])
	_done(mode)


func _test_status_and_state() -> void:
	print("Anzeige und Rennstand")
	var mode := _make_mode(3, {"umlaeufe": "3"})
	var text: String = mode.get_status_text()
	_check(text.begins_with("Platz ") or text.begins_with("Zuschauer"), "Statustext zeigt Platz oder Zuschauer (%s)" % text)
	_check(not text.contains("Runde"), "Das Wort „Runde“ bleibt der Match-Runde vorbehalten")
	_check(mode.get_stat_columns() == [["Rennsiege", "rennsiege"], ["Zieleinläufe", "zieleinlaeufe"]], "Statistik-Spalten")
	# Ein „Client“ (zweite Instanz) übernimmt Weg und Ziel vom Host
	var client: Node = load("res://modes/rennen/rennen.tscn").instantiate()
	client.settings = mode.settings.duplicate()
	client.player_ids = mode.player_ids.duplicate()
	root.add_child(client)
	client.setup_mode()
	client.set_physics_process(false)
	client.progress.setup(mode.track.length, 3, {1: 0.0, 2: 0.0, 3: 0.0})
	_drive_to(mode, 2, 2500.0)
	_drive_to(mode, 1, 900.0)
	var data := PackedFloat32Array()
	for id in mode.progress.ids():
		data.append(mode.player_ids.find(id))
		data.append(mode.progress.dist(id))
	client._race_state(12.5, data)
	_check(absf(client.progress.dist(2) - mode.progress.dist(2)) < 0.1 and absf(client.progress.dist(1) - mode.progress.dist(1)) < 0.1
		and mode.progress.dist(2) > 2000.0, "Client übernimmt die Wege")
	_check(client.progress.ranking() == mode.progress.ranking(), "Host und Client zeigen dieselbe Reihenfolge")
	_check(is_equal_approx(client.elapsed, 12.5), "Client übernimmt die Zeit")
	client.progress.apply_finish(2, 1, 40.0)
	_check(client.progress.finish_place(2) == 1 and client.progress.ranking()[0] == 2, "Client übernimmt den Zieleinlauf")
	client._stop_clock(50.0)
	client._race_state(99.0, data)
	_check(is_equal_approx(client.elapsed, 50.0), "Nach dem Rennende werden späte Pakete verworfen")
	client.free()
	_done(mode)


# ---------------------------------------------------------------------------
# Kern-Haken
# ---------------------------------------------------------------------------

func _test_place_at() -> void:
	print("Walross.place_at()")
	var mode := _make_mode(2, {}, true)
	mode.set_physics_process(false) # kein Renn-Tick, nur die Physik
	var w: Node = _walrus(mode, 1)
	w.linear_velocity = Vector2(400, 0)
	w.place_at(Vector2(0, 2000), 1.5)
	_check(w.position == Vector2(0, 2000) and w.linear_velocity == Vector2.ZERO and is_equal_approx(w.facing, 1.5),
		"Ort, Blick gesetzt, Tempo null")
	for i in 5:
		await physics_frame
	_check(w.position.distance_to(Vector2(0, 2000)) < 0.5, "Position hält über 5 Physik-Ticks (%s)" % w.position)
	_check(w.linear_velocity.length() < 1.0, "… und bleibt ohne Tempo")
	_done(mode)


func _test_setup_values() -> void:
	print("Fahrwerte und Aufstellung")
	var mode := _make_mode(4)
	var w: Node = _walrus(mode, 1)
	_check(w.acceleration == 640.0 and w.max_speed == 320.0 and w.friction_factor == 0.6 and w.sprint_hit_push == 300.0,
		"Fahrwerte aus der Config")
	_check(is_equal_approx(w.facing, 0.0) or absf(w.facing) < 0.01, "Alle schauen in Fahrtrichtung (parallel)")
	var other_values := _make_mode(2, {"beschleunigung": 800.0, "reibung": 1.0})
	_check(_walrus(other_values, 1).acceleration == 800.0 and _walrus(other_values, 1).friction_factor == 1.0,
		"Fahrwerte lassen sich überschreiben")
	_done(other_values)
	_done(mode)


func _test_bot_negative_id() -> void:
	print("Bot mit negativer ID bleibt auf der Spur")
	var mode := _make_mode(2)
	var w: Node = _walrus(mode, 1)
	for id in range(-11, 0):
		w.peer_id = posmod(id, 5) + 5
		mode._bot_hint.clear()
		var expected: Vector2 = mode._bot_drive(w)["dir"]
		w.peer_id = id
		mode._bot_hint.clear()
		var actual: Vector2 = mode._bot_drive(w)["dir"]
		_check(actual.is_equal_approx(expected), "ID %d fährt mit Versatz %d px" % [id, (posmod(id, 5) - 2) * 25])
	w.peer_id = 1
	_done(mode)


func _test_bot_driver_hook() -> void:
	print("Haken bot_driver")
	var herd: Node = load("res://core/walrus/walrus_herd.gd").new()
	_check(not herd.bot_driver.is_valid(), "Standard: kein bot_driver (Jagd-Logik wie bisher)")
	herd.free()
	var mode := _make_mode(2)
	var input: Dictionary = mode.herd._bot_input(1)
	_check(input["dir"].length() > 0.9 and input.has("sprint"), "Mit bot_driver steuert der Modus (dir %s)" % input["dir"])
	var ahead: Vector2 = mode.track.point_at(mode.track.project(_walrus(mode, 1).position, -1.0)["s"] + 220.0)
	_check((ahead - _walrus(mode, 1).position).normalized().dot(input["dir"]) > 0.8, "Bot steuert auf die Linie voraus")
	mode.herd.bot_extra = func(_w, i): return i.merged({"extra": true})
	_check(mode.herd._bot_input(1).get("extra", false), "bot_extra bearbeitet das Ergebnis weiter")
	_walrus(mode, 1).alive = false
	_check(not mode.herd._bot_input(1).has("extra"), "Ausgeschiedene fahren nicht (kein bot_driver, kein bot_extra)")
	_walrus(mode, 1).alive = true
	_done(mode)


# ---------------------------------------------------------------------------
# Physik: Wände und Bots
# ---------------------------------------------------------------------------

func _test_walls() -> void:
	print("Wände")
	var input_sync: Node = root.get_node("InputSync")
	var mode := _make_mode(2, {}, true)
	mode.set_physics_process(false) # kein Sicherheitsnetz: nur die Wände halten
	var w: Node = _walrus(mode, 1)
	var track: Node = mode.track
	# Auf die Gerade stellen und im Sprint nach außen (unten) fahren
	w.place_at(track.point_at(300.0), 0.0)
	w.controls_enabled = true
	var outward: Vector2 = -track.tangent_at(300.0).orthogonal()
	var worst := 0.0
	for i in 240:
		input_sync.set_input(1, {"dir": outward, "sprint": i % 30 == 0, "tusk": false, "anchor": false})
		await physics_frame
		worst = maxf(worst, track.project(w.position, 300.0)["lateral"])
	_check(worst > track.width / 2.0 - 40.0, "Das Walross erreicht die Wand (%.0f px)" % worst)
	_check(worst <= track.width / 2.0 + 15.0, "Sprint gegen die Wand: bleibt auf der Strecke (%.0f ≤ %.0f)" % [worst, track.width / 2.0 + 15.0])
	# Nach innen
	w.place_at(track.point_at(300.0), 0.0)
	var inward := -outward
	worst = 0.0
	for i in 240:
		input_sync.set_input(1, {"dir": inward, "sprint": i % 30 == 0, "tusk": false, "anchor": false})
		await physics_frame
		worst = minf(worst, track.project(w.position, 300.0)["lateral"])
	_check(worst >= -track.width / 2.0 - 15.0, "Auch die Innenwand hält (%.0f)" % worst)
	input_sync.clear()
	_done(mode)


func _test_bot_race() -> void:
	print("Bot-Rennen")
	var mode := _make_mode(4, {"umlaeufe": "2"}, true)
	var rec := _record(mode)
	for id in [1, 2, 3, 4]:
		mode.herd.add_bot(id)
	var started := Time.get_ticks_msec()
	var frames := 0
	while rec["finished"].is_empty() and mode.elapsed < 130.0 and frames < 9000:
		await physics_frame
		frames += 1
	print("  (%d Physik-Ticks, %.1f s Spielzeit, %.1f s echte Zeit)" % [frames, mode.elapsed, (Time.get_ticks_msec() - started) / 1000.0])
	_check(not rec["finished"].is_empty(), "4 Bots beenden ein Rennen mit 2 Umläufen")
	_check(mode.elapsed < 120.0, "… innerhalb von 120 s Spielzeit (%.1f s)" % mode.elapsed)
	_check(mode.progress.any_finished(), "Mindestens ein Bot ist im Ziel")
	_check(rec["points"].size() >= 1 and rec["points"][0][1] == 5, "Der Erste bekommt 5 Punkte")
	_done(mode)


# ---------------------------------------------------------------------------
# Paket 2: Schrei-Bremse
# ---------------------------------------------------------------------------

## Rennen mit 4 Walrossen: 1 = Schreier bei Weg 1000, 2 = 150 davor,
## 3 = 300 davor, 4 = 100 dahinter.
func _cry_mode() -> Node:
	var mode := _make_mode(4)
	_drive_to(mode, 1, 1000.0)
	_drive_to(mode, 2, 1150.0)
	_drive_to(mode, 3, 1300.0)
	_drive_to(mode, 4, 900.0)
	return mode


## Schrei von `id` auslösen und auswerten (ohne die 0,15 s Wartezeit), dann
## einen Tick, damit der Modus die Treffer anwendet.
func _cry(mode: Node, id: int, level: int) -> void:
	_walrus(mode, id).cry_cd = 0.0
	mode.herd._on_battle_cry_requested(id, level, 0.0)
	mode.herd._pending_since = -10.0
	mode.herd._resolve_cries()
	mode.tick(STEP)


func _test_cry_hooks_default() -> void:
	print("Haken cry_effect / cry_radius")
	var herd: Node = load("res://core/walrus/walrus_herd.gd").new()
	_check(not herd.cry_effect.is_valid(), "Standard: kein cry_effect (Druckwelle wie bisher)")
	_check(herd.cry_radius == herd.CRY_RADIUS, "Standard: cry_radius = CRY_RADIUS")
	herd.free()
	var mode := _make_mode(2)
	_check(mode.herd.cry_effect.is_valid() and mode.herd.cry_radius[0] == 220.0 and mode.herd.cry_radius[2] == 450.0,
		"Rennen setzt Haken und Reichweiten aus der Config")
	var w: Node = _walrus(mode, 1)
	_check(not w.roar_slows and w.cry_cooldown == 6.0, "Rennen: Brüllen kostet kein Tempo, Abklingzeit 6 s")
	_done(mode)


func _test_walrus_brake() -> void:
	print("Walrus.brake()")
	var mode := _make_mode(2)
	var w: Node = _walrus(mode, 1)
	w.linear_velocity = Vector2(300, 0)
	w.brake(1.0, 0.5)
	_check(is_equal_approx(w.linear_velocity.x, 150.0), "Tempo sinkt einmal um den Faktor")
	_check(w.slow_time == 1.0 and w.slow_factor == 0.5, "Zeit und Faktor gesetzt")
	_check(w.get_flags() & w.FLAG_BRAKED != 0, "FLAG_BRAKED geht im Schnappschuss mit")
	_check(w.FLAG_BRAKED == 8192, "FLAG_BRAKED ist 8192 (Power-ups belegen 1024–4096)")
	w.brake(0.5, 0.8)
	_check(w.slow_factor == 0.5 and w.slow_time == 1.0, "Laufende, stärkere Bremsung bleibt")
	w.slow_time = 0.0
	_check(w.get_flags() & w.FLAG_BRAKED == 0, "Ohne Restzeit kein Flag")
	w.linear_velocity = Vector2(300, 0)
	w.start_roar()
	_check(w.linear_velocity.x == 300.0, "roar_slows aus: Brüllen kostet kein Tempo")
	w.roar_slows = true
	w.start_roar()
	_check(is_equal_approx(w.linear_velocity.x, 60.0), "roar_slows an: Tempo ×0,2 wie bisher")
	w.alive = false
	w.slow_time = 0.0
	w.brake(1.0, 0.5)
	_check(w.slow_time == 0.0, "Wer ausgeschieden ist, wird nicht gebremst")
	_done(mode)


func _test_cry_brake() -> void:
	print("Schrei bremst die Vorderen")
	var mode := _cry_mode()
	var w1: Node = _walrus(mode, 1)
	w1.linear_velocity = Vector2(100, 0)
	_cry(mode, 1, 1)
	var w2: Node = _walrus(mode, 2)
	_check(is_equal_approx(w2.slow_time, 0.8) and is_equal_approx(w2.slow_factor, 0.7), "Grunzen: 150 davor, 0,8 s, ×0,7")
	_check(_walrus(mode, 3).slow_time == 0.0, "300 davor: außer Reichweite (220)")
	_check(_walrus(mode, 4).slow_time == 0.0, "Dahinter: nichts")
	_check(w1.slow_time == 0.0 and w1.linear_velocity.x == 100.0, "Der Schreier verliert kein Tempo und wird nicht gebremst")
	_check(w1.cry_cd == 6.0, "Abklingzeit 6 s")
	_cry(mode, 1, 3)
	_check(is_equal_approx(w2.slow_time, 0.8), "Immun nach der Bremsung: der Urschrei wirkt nicht erneut")
	var w3: Node = _walrus(mode, 3)
	_check(is_equal_approx(w3.slow_time, 2.0) and is_equal_approx(w3.slow_factor, 0.4), "Urschrei: 300 davor, 2,0 s, ×0,4")
	mode.tick(1.0)
	w2.slow_time = 0.0
	_cry(mode, 1, 2)
	_check(w2.slow_time == 0.0, "Immunität hält über die Bremsdauer hinaus (2,5 s)")
	mode.tick(3.0)
	_cry(mode, 1, 2)
	_check(is_equal_approx(w2.slow_time, 1.4) and is_equal_approx(w2.slow_factor, 0.55), "Danach wirkt der Schrei wieder")
	_done(mode)


func _test_cry_strongest_and_counter() -> void:
	print("Stärkster Schrei und Gegenschrei")
	var mode := _cry_mode()
	var w2: Node = _walrus(mode, 2)
	var w1: Node = _walrus(mode, 1)
	mode._on_cry_effect(w1, w2, 1, 1.0)
	mode._on_cry_effect(w1, w2, 3, 1.0)
	mode._on_cry_effect(w1, w2, 2, 1.0)
	mode.tick(STEP)
	_check(is_equal_approx(w2.slow_factor, 0.4) and is_equal_approx(w2.slow_time, 2.0), "Gleichzeitig: der stärkste zählt")
	var mode2 := _cry_mode()
	mode2._on_cry_effect(_walrus(mode2, 1), _walrus(mode2, 2), 1, mode2.herd.CRY_COUNTER_FACTOR)
	mode2.tick(STEP)
	_check(is_equal_approx(_walrus(mode2, 2).slow_time, 0.8 * 0.35), "Wer selbst brüllt: nur 0,35-fache Dauer")
	_done(mode2)
	_done(mode)


func _test_cry_lapped_and_finished() -> void:
	print("Überrundete und Fertige")
	var mode := _make_mode(3)
	_drive_to(mode, 1, 1000.0)
	_drive_to(mode, 2, mode.track.length + 1100.0)
	_cry(mode, 1, 1)
	_check(is_equal_approx(_walrus(mode, 2).slow_time, 0.8), "Überrundeter, der in Reichweite vor dem Schreier liegt, wird gebremst")
	_drive_to(mode, 3, mode.track.length * 3.0 + 10.0)
	_check(mode.progress.is_finished(3), "Walross 3 ist im Ziel")
	_walrus(mode, 3).position = mode.track.point_at(1100.0)
	_cry(mode, 1, 3)
	_check(_walrus(mode, 3).slow_time == 0.0, "Wer im Ziel ist, wird nicht gebremst")
	_done(mode)


func _test_brake_physics() -> void:
	print("Bremse in der Physik")
	var mode := _make_mode(2, {}, true)
	mode.set_physics_process(false)
	var free: Node = _walrus(mode, 1)
	var slowed: Node = _walrus(mode, 2)
	var input := {"dir": Vector2.RIGHT, "sprint": false, "tusk": false, "anchor": false}
	for id in [1, 2]:
		root.get_node("InputSync").set_input(id, input.merged({}))
	# Beide auf eine freie Gerade, weit auseinander
	var s0: float = mode.track.project(free.position, -1.0)["s"]
	free.place_at(mode.track.point_at(s0 - 100.0), 0.0)
	slowed.place_at(mode.track.point_at(s0 - 100.0) + Vector2(0, 90), 0.0)
	slowed.brake(10.0, 0.4)
	for i in 40:
		await physics_frame
	var v_free: float = free.linear_velocity.length()
	var v_slow: float = slowed.linear_velocity.length()
	_check(v_slow < v_free * 0.7, "Gebremstes Walross bleibt deutlich langsamer (%.0f gegen %.0f)" % [v_slow, v_free])
	_check(v_slow <= 320.0 * 0.4 + 15.0, "… und über dem gebremsten Höchsttempo (%.0f)" % v_slow)
	_done(mode)


# ---------------------------------------------------------------------------
# Paket 3: Hindernisse und Strecken
# ---------------------------------------------------------------------------

func _track_of(id: String, with_hazards: bool = true) -> Node:
	var track: Node = load("res://modes/rennen/race_track.gd").new()
	track.build(load("res://modes/rennen/race_tracks.gd").get_def(id), with_hazards)
	return track


func _all_ids() -> Array[String]:
	return load("res://modes/rennen/race_tracks.gd").ids()


func _test_resolve() -> void:
	print("Streckenwahl und Zufall")
	var tracks = load("res://modes/rennen/race_tracks.gd")
	_check(_all_ids() == ["gletscherring", "robbenbucht", "eisbergpass"], "Drei Strecken")
	_check(tracks.resolve("eisbergpass", 0) == "eisbergpass", "Feste Wahl bleibt")
	var valid := true
	var seen := {}
	for roll in 30:
		var id: String = tracks.resolve("zufall", roll)
		valid = valid and tracks.has_track(id)
		seen[id] = true
	_check(valid and seen.size() == 3, "Zufall liefert nur gültige Strecken, und alle drei kommen vor")
	_check(tracks.resolve("quatsch", -4) != "" and tracks.has_track(tracks.resolve("quatsch", -4)), "Unbekannt wird ausgelost")
	_check(tracks.get_def("quatsch")["id"] == "gletscherring", "Unbekannte ID: Gletscherring")


## Bauregeln für jede Strecke.
func _test_build_rules() -> void:
	print("Bauregeln")
	for id in _all_ids():
		var track := _track_of(id)
		var again := _track_of(id)
		var label := " (%s)" % id
		_check(track.length >= 5000.0 and track.length <= 8000.0, "Länge 5000–8000 px (%.0f)%s" % [track.length, label])
		_check(track.line_points() == again.line_points() and track.hazards.icebergs == again.hazards.icebergs,
			"Zweimal gebaut = identisch" + label)
		var pts: PackedVector2Array = track.line_points()
		var n := pts.size()
		# Kurvenradius (Umkreis dreier Punkte im Abstand von zwei Schritten)
		var min_radius := INF
		for i in n:
			var a := pts[(i - 2 + n) % n]
			var b := pts[i]
			var c := pts[(i + 2) % n]
			var area := absf((b - a).cross(c - a)) / 2.0
			min_radius = minf(min_radius, a.distance_to(b) * b.distance_to(c) * a.distance_to(c) / (4.0 * maxf(area, 0.0001)))
		_check(min_radius >= 260.0, "Kurvenradius mindestens 260 px (%.0f)%s" % [min_radius, label])
		var far_enough := true
		for i in range(0, n, 3):
			for j in range(0, n, 3):
				var along: float = absf(float(i - j)) * track.length / n
				along = minf(along, track.length - along)
				if along > 900.0 and pts[i].distance_to(pts[j]) < track.width + 140.0:
					far_enough = false
		_check(far_enough, "Getrennte Streckenteile mindestens Breite + 140 px auseinander" + label)
		# 520 px gerade vor der Startlinie
		var a0: Vector2 = track.point_at(track.length - 520.0)
		var dir: Vector2 = (track.point_at(0.0) - a0).normalized()
		var deviation := 0.0
		for k in 27:
			deviation = maxf(deviation, absf((track.point_at(track.length - 520.0 + k * 20.0) - a0).cross(dir)))
		_check(deviation < 1.0, "520 px gerade vor der Startlinie" + label)
		# Platz neben Eisbergen und Löchern: auf einer Seite mindestens 130 px
		var side_room := true
		for o: Dictionary in track.hazards.icebergs + track.hazards.holes:
			var left: float = float(o["lat"]) - float(o["r"]) + track.width / 2.0
			var right: float = track.width / 2.0 - (float(o["lat"]) + float(o["r"]))
			side_room = side_room and maxf(left, right) >= 130.0
		_check(side_room, "Neben jedem Eisberg und Loch mindestens 130 px frei" + label)
		_check(_hazard_free_start(track), "Start: 520 px davor und 200 px danach frei von Hindernissen" + label)
		var parking: Rect2 = track.parking_rect().grow(track.width / 2.0 + track.WALL_THICKNESS)
		var on_track := false
		for p in pts:
			on_track = on_track or parking.has_point(p)
		_check(not on_track, "Zielscholle liegt auf keinem Streckenteil" + label)
		track.free()
		again.free()


## Liegt kein Hindernis in den 520 px vor der Linie und 200 px danach?
func _hazard_free_start(track: Node) -> bool:
	var h = track.hazards
	var spans: Array = []
	for o: Dictionary in h.icebergs + h.holes:
		spans.append([float(o["s"]) - float(o["r"]), float(o["s"]) + float(o["r"])])
	for e: Dictionary in h.edges + h.ice:
		spans.append([float(e["from"]), float(e["to"])])
	for sc: Dictionary in h.schools:
		var half: float = h.FISH_SPACING * h.FISH_COUNT / 2.0
		spans.append([float(sc["s"]) - half, float(sc["s"]) + half])
	for span in spans:
		if span[1] > track.length - 520.0 or span[0] < 200.0:
			return false
	return true


func _test_hazard_data() -> void:
	print("Hindernisse je Strecke")
	var ring := _track_of("gletscherring")
	_check(ring.hazards.icebergs.size() == 2 and ring.hazards.schools.size() == 1 and ring.hazards.holes.is_empty()
		and ring.hazards.edges.is_empty() and ring.hazards.ice.is_empty() and ring.width == 320.0,
		"Gletscherring: 2 Eisberge, 1 Schwarm, kein Wasser")
	var bay := _track_of("robbenbucht")
	_check(bay.width == 380.0 and bay.hazards.edges.size() == 2 and bay.hazards.holes.size() == 2
		and bay.hazards.schools.size() == 3, "Robbenbucht: 380 px, 2 offene Kanten, 2 Löcher, 3 Schwärme")
	var pass_track := _track_of("eisbergpass")
	_check(pass_track.width == 280.0 and pass_track.hazards.icebergs.size() == 5 and pass_track.hazards.ice.size() == 2
		and pass_track.hazards.schools.size() == 1, "Eisbergpass: 280 px, 5 Eisberge, 2 Blankeis-Stücke, 1 Schwarm")
	var sizes_ok := true
	for track in [ring, bay, pass_track]:
		for o: Dictionary in track.hazards.icebergs:
			sizes_ok = sizes_ok and o["r"] >= 40.0 and o["r"] <= 80.0
		for o: Dictionary in track.hazards.holes:
			sizes_ok = sizes_ok and o["r"] >= 50.0 and o["r"] <= 90.0
	_check(sizes_ok, "Eisberge 40–80 px, Löcher 50–90 px Radius")
	var h = bay.hazards
	var edge: Dictionary = h.edges[0]
	var mid: float = (edge["from"] + edge["to"]) / 2.0
	_check(h.edge_open(mid, edge["side"]) and not h.edge_open(mid, -edge["side"]) and not h.edge_open(100.0, edge["side"]),
		"Offene Kante nur dort und nur auf der einen Seite")
	_check(h.drops_off(mid, edge["side"] * (bay.width / 2.0 + 20.0)) and not h.drops_off(mid, edge["side"] * (bay.width / 2.0)),
		"Abfall ab halber Breite + 10 px")
	_check(h.in_hole(h.holes[0]["pos"]) and not h.in_hole(h.holes[0]["pos"] + Vector2(h.holes[0]["r"] + 5.0, 0.0)),
		"Loch: Mitte darin = Sturz")
	var empty := _track_of("robbenbucht", false)
	_check(empty.hazards.is_empty() and not empty.hazards.enabled, "Ohne Hindernisse bleibt die Strecke leer")
	for track in [ring, bay, pass_track, empty]:
		track.free()


## Walrus.revive(): Gegenstück zu fall_into_water().
func _test_revive() -> void:
	print("Walrus.revive()")
	var mode := _make_mode(2)
	var w: Node = _walrus(mode, 1)
	w.slip_time = 1.0
	w.sprint_time = 0.3
	w.brake(2.0, 0.5)
	w.last_touched_by = 2
	w.fall_into_water()
	await process_frame
	_check(not w.alive and w.freeze and w.collision_layer == 0, "Im Wasser: tot, eingefroren, keine Kollision")
	var spot: Vector2 = mode.track.point_at(2000.0)
	w.revive(spot, 1.0)
	await process_frame
	_check(w.alive and not w.freeze and w.collision_layer != 0 and w.collision_mask != 0, "Zurück: lebt, Physik und Kollision an")
	_check(w.position.distance_to(spot) < 0.01 and is_equal_approx(w.facing, 1.0) and w.linear_velocity == Vector2.ZERO,
		"Am neuen Ort, Tempo null")
	_check(w.slip_time == 0.0 and w.sprint_time == 0.0 and w.slow_time == 0.0 and w.slow_factor == 1.0 and w.last_touched_by == 0,
		"Zustandszeiten und letzter Schubser zurückgesetzt")
	_check(w.get_flags() & w.FLAG_ALIVE != 0 and w.get_node("NameLabel").visible, "Name wieder sichtbar")
	for i in 5:
		await physics_frame
	_check(w.position.distance_to(spot) < 5.0, "Die Physik überschreibt den Ort nicht")
	# Lebende bleiben unberührt
	w.revive(Vector2.ZERO, 0.0)
	_check(w.position.distance_to(spot) < 5.0, "revive() auf ein lebendes Walross tut nichts")
	# Client: springt beim Wiederkommen direkt an den neuen Ort
	var client: Node = load("res://core/walrus/walrus.tscn").instantiate()
	client.setup(1, 0, 0.0, false)
	root.add_child(client)
	client.apply_snapshot(Vector2(10, 10), 0.0, 0)
	client.apply_snapshot(Vector2(500, 500), 0.0, w.FLAG_ALIVE)
	_check(client.alive and client.position == Vector2(500, 500), "Client springt beim Wiederkommen direkt hin")
	client.free()
	_done(mode)


func _hazard_mode(id: String, count: int = 2, extra: Dictionary = {}, physics: bool = false) -> Node:
	var settings := {"strecke": id}
	settings.merge(extra, true)
	return _make_mode(count, settings, physics)


## Sturz in ein Loch, Rückkehr nach 1,5 s auf der Mittellinie.
func _test_hole_fall_and_return() -> void:
	print("Wasserloch: Sturz und Rückkehr")
	var mode := _hazard_mode("robbenbucht", 3)
	var rec := _record(mode)
	var stats: Node = root.get_node("Stats")
	var hole: Dictionary = mode.track.hazards.holes[0]
	_drive_to(mode, 1, hole["s"] - 300.0)
	var w: Node = _walrus(mode, 1)
	var other: Node = _walrus(mode, 2)
	w.last_touched_by = 2
	w.last_touched_time = Time.get_ticks_msec() / 1000.0
	w.position = hole["pos"]
	mode.tick(STEP)
	_check(not w.alive, "Mit der Mitte im Loch: ins Wasser gefallen")
	_check(stats.get_value(1, "platscher") == 1 and stats.get_value(2, "rausschubser") == 1, "Statistik: Platscher und Rausschubser")
	_check(rec["points"].is_empty(), "Der Sturz im Rennen gibt keine Punkte")
	await process_frame
	var fall_dist: float = mode.progress.dist(1)
	for i in 10:
		mode.tick(STEP)
	_check(not w.alive, "Nach 0,5 s noch im Wasser")
	_check(is_equal_approx(mode.progress.dist(1), fall_dist), "Im Wasser friert der Weg ein")
	for i in 30:
		mode.tick(STEP)
	await process_frame
	_check(w.alive and w.controls_enabled, "Nach 1,5 s zurück, mit Steuerung")
	_check(mode.track.distance_to_line(w.position) < 1.0, "… auf der Mittellinie")
	var s: float = mode.track.project(w.position, -1.0)["s"]
	_check(mode.track.hazards.is_safe(s), "… an einem sicheren Ort (60 px um den Platz keine Gefahr)")
	_check(w.position.distance_to(hole["pos"]) >= hole["r"] + 60.0, "… nicht am Loch")
	_check(mode.progress.dist(1) < fall_dist and mode.progress.dist(1) > fall_dist - 400.0,
		"Der Weg passt zur neuen Stelle (%.0f statt %.0f)" % [mode.progress.dist(1), fall_dist])
	_check(is_equal_approx(mode.progress.last_s(1), s), "Weg und Ort stimmen überein")
	# Bei einem Gestürzten ist der Schrei wirkungslos, und wer fällt, kommt nur einmal zurück
	_check(other.alive, "Die anderen sind nicht betroffen")
	_done(mode)
	# Kein Wiederkommen nach Rundenende
	mode = _hazard_mode("robbenbucht", 2)
	hole = mode.track.hazards.holes[0]
	_drive_to(mode, 1, hole["s"] - 300.0)
	_walrus(mode, 1).position = hole["pos"]
	mode.tick(STEP)
	await process_frame
	mode._end_race()
	for i in 40:
		mode.tick(STEP)
	_check(not _walrus(mode, 1).alive and mode._revive_at.is_empty(), "Nach dem Rennende kommt niemand mehr zurück")
	_done(mode)
	# Wer das Spiel verlässt, kommt nicht zurück
	mode = _hazard_mode("robbenbucht", 2)
	hole = mode.track.hazards.holes[0]
	_drive_to(mode, 1, hole["s"] - 300.0)
	_walrus(mode, 1).position = hole["pos"]
	mode.tick(STEP)
	await process_frame
	mode.on_player_left(1)
	for i in 40:
		mode.tick(STEP)
	_check(not _walrus(mode, 1).alive and not mode.progress.has_racer(1), "Wer geht, kommt nicht zurück")
	_done(mode)
	# Zieleinlauf entwertet den Timer
	mode = _hazard_mode("robbenbucht", 2)
	hole = mode.track.hazards.holes[0]
	_drive_to(mode, 1, hole["s"] - 300.0)
	_walrus(mode, 1).position = hole["pos"]
	mode.tick(STEP)
	await process_frame
	mode._revive_at[1] = mode.elapsed + 0.1
	mode._on_finished(1)
	_check(mode._revive_at.is_empty(), "Zieleinlauf entwertet offene Wiederkehr-Timer")
	_done(mode)


## Offene Kante: über die Kante hinaus fällt man, an der Wand nicht.
func _test_edge_fall() -> void:
	print("Offene Kante")
	var mode := _hazard_mode("robbenbucht", 2)
	var track: Node = mode.track
	var edge: Dictionary = track.hazards.edges[0]
	var mid: float = (edge["from"] + edge["to"]) / 2.0
	var side: float = edge["side"]
	_jump_to(mode, 1, mid - 200.0)
	var w: Node = _walrus(mode, 1)
	w.position = track.pos_at(mid, side * (track.width / 2.0 + 5.0))
	mode.tick(STEP)
	_check(w.alive, "Knapp am Rand der offenen Kante: noch auf dem Eis")
	w.position = track.pos_at(mid, side * (track.width / 2.0 + 15.0))
	mode.tick(STEP)
	_check(not w.alive, "Ab halber Breite + 10 px: ins Wasser")
	# Gegenüber liegt eine Wand: dort fällt man nicht
	await process_frame
	var v: Node = _walrus(mode, 2)
	_jump_to(mode, 2, mid - 200.0)
	v.position = track.pos_at(mid, -side * (track.width / 2.0 + 15.0))
	mode.tick(STEP)
	_check(v.alive, "Auf der geschlossenen Seite bleibt man oben (innerhalb der Wandstärke)")
	# Wände fehlen an der Kante, sonst sind sie da
	var count: int = track.get_node("Waende").get_shape_owners().size()
	var closed := _hazard_mode("robbenbucht", 2, {"hindernisse": false})
	var closed_count: int = closed.track.get_node("Waende").get_shape_owners().size()
	_check(count < closed_count, "Die Wand fehlt an offenen Kanten (%d < %d Stücke)" % [count, closed_count])
	_done(closed)
	_done(mode)
	# Mit Physik: wer nach außen rutscht, fällt wirklich
	var input_sync: Node = root.get_node("InputSync")
	mode = _hazard_mode("robbenbucht", 2, {}, true)
	track = mode.track
	w = _walrus(mode, 1)
	w.place_at(track.point_at(mid), track.tangent_at(mid).angle())
	mode.progress.update(1, mid)
	w.controls_enabled = true
	var outward: Vector2 = -track.tangent_at(mid).orthogonal() * side
	for i in 300:
		input_sync.set_input(1, {"dir": outward, "sprint": i % 40 == 0, "tusk": false, "anchor": false})
		await physics_frame
		if not w.alive:
			break
	_check(not w.alive, "Auf die offene Kante gesteuert: Sturz ins Wasser")
	input_sync.clear()
	_done(mode)


func _test_fish_slip() -> void:
	print("Fischschwarm")
	var mode := _hazard_mode("gletscherring", 2)
	var other := _hazard_mode("gletscherring", 2)
	var school: Dictionary = mode.track.hazards.schools[0]
	_check(mode.track.hazards.fish_positions(0, 1.7) == other.track.hazards.fish_positions(0, 1.7),
		"Schwarm auf zwei Modus-Instanzen gleich")
	_check(mode.track.hazards.fish_positions(0, 0.0) != mode.track.hazards.fish_positions(0, 0.8),
		"Die Fische pendeln mit der Zeit")
	_check(mode.track.hazards.fish_positions(0, 0.0) == mode.track.hazards.fish_positions(0, school["period"]),
		"… und kehren nach einer Periode zurück")
	_done(other)
	_drive_to(mode, 1, school["s"] - 300.0)
	var w: Node = _walrus(mode, 1)
	w.slip_time = 0.0
	w.position = mode.track.hazards.fish_positions(0, mode.elapsed + STEP)[4] + Vector2(10, 0)
	mode.tick(STEP)
	_check(w.slip_time > 0.7 and w.slip_time <= 0.8, "Auf einem Fisch: ausgerutscht (0,8 s, %.2f)" % w.slip_time)
	w.slip_time = 0.0
	w.position = mode.track.hazards.fish_positions(0, mode.elapsed + STEP)[4]
	mode.tick(STEP)
	_check(w.slip_time == 0.0, "Pause: 2,5 s lang nicht noch einmal")
	for i in 55:
		mode.tick(STEP)
	w.position = mode.track.hazards.fish_positions(0, mode.elapsed + STEP)[4]
	mode.tick(STEP)
	_check(w.slip_time > 0.0, "Nach der Pause rutscht man wieder aus")
	var far: Node = _walrus(mode, 2)
	far.position = mode.track.point_at(school["s"] + 400.0)
	mode.tick(STEP)
	_check(far.slip_time == 0.0, "Weit weg vom Schwarm: nichts")
	_done(mode)


func _test_ice_friction() -> void:
	print("Blankeis")
	var mode := _hazard_mode("eisbergpass", 2)
	var patch: Dictionary = mode.track.hazards.ice[0]
	_drive_to(mode, 1, patch["from"] + 100.0)
	_check(_walrus(mode, 1).friction_factor == 0.25, "Auf Blankeis: Reibung 0,25")
	_drive_to(mode, 1, patch["to"] + 200.0)
	_check(_walrus(mode, 1).friction_factor == 0.6, "Danach wieder der Fahrwert „reibung“")
	_done(mode)


func _test_hazards_off() -> void:
	print("Häkchen „Hindernisse“ aus")
	var mode := _hazard_mode("robbenbucht", 2, {"hindernisse": false})
	_check(mode.track.hazards.is_empty() and not mode.hazards_on(), "Aus: keine Hindernisse")
	var pieces := ceili(mode.track.length / mode.track.WALL_PIECE) * 2
	_check(mode.track.get_node("Waende").get_shape_owners().size() == pieces, "Aus: alle Wände zu (%d Stücke)" % pieces)
	var track: Node = mode.track
	var w: Node = _walrus(mode, 1)
	var bay := _track_of("robbenbucht")
	_drive_to(mode, 1, bay.hazards.holes[0]["s"] - 300.0)
	w.position = bay.hazards.holes[0]["pos"]
	mode.tick(STEP)
	_check(w.alive, "Aus: ein Loch gibt es nicht")
	var edge: Dictionary = bay.hazards.edges[0]
	var mid: float = (edge["from"] + edge["to"]) / 2.0
	_drive_to(mode, 1, mid)
	w.position = track.pos_at(mid, edge["side"] * (track.width / 2.0 + 15.0))
	mode.tick(STEP)
	_check(w.alive, "Aus: keine offene Kante")
	w.position = track.pos_at(mid, edge["side"] * (track.width / 2.0 + 90.0))
	mode.tick(STEP)
	_check(w.alive and track.distance_to_line(w.position) < 1.0, "Aus: das Sicherheitsnetz setzt auf die Linie zurück")
	_check(_walrus(mode, 1).friction_factor == 0.6, "Aus: kein Blankeis")
	bay.free()
	_done(mode)
	var ring := _hazard_mode("gletscherring", 2, {"hindernisse": false})
	_check(ring.track.hazards.icebergs.is_empty() and ring.track.hazards.schools.is_empty(), "Aus: keine Eisberge, keine Schwärme")
	_done(ring)


## Eisberg: fester Kreis, man prallt ab.
func _test_iceberg_bounce() -> void:
	print("Eisberg")
	var input_sync: Node = root.get_node("InputSync")
	var mode := _hazard_mode("gletscherring", 2, {}, true)
	mode.set_physics_process(false)
	var track: Node = mode.track
	var berg: Dictionary = track.hazards.icebergs[0]
	var w: Node = _walrus(mode, 1)
	w.place_at(track.pos_at(berg["s"] - 260.0, berg["lat"]), track.tangent_at(berg["s"]).angle())
	w.controls_enabled = true
	var toward: Vector2 = (berg["pos"] - w.position).normalized()
	var closest := INF
	for i in 240:
		input_sync.set_input(1, {"dir": toward, "sprint": i % 30 == 0, "tusk": false, "anchor": false})
		await physics_frame
		closest = minf(closest, w.position.distance_to(berg["pos"]))
	_check(closest < berg["r"] + 45.0, "Das Walross erreicht den Eisberg (%.0f px)" % closest)
	_check(closest >= berg["r"], "Es prallt ab und kommt nicht hinein (%.0f ≥ %.0f px)" % [closest, berg["r"]])
	input_sync.clear()
	_done(mode)


func _test_zufall_rounds() -> void:
	print("Zufall je Rennen")
	var mode := _hazard_mode("zufall", 2)
	var seen := {}
	var ok := true
	for round in 40:
		mode.prepare_round(round + 2)
		seen[mode.track.track_id] = true
		ok = ok and _all_ids().has(mode.track.track_id) and mode.track.length > 0.0
	_check(ok and seen.size() >= 2, "Zufall lost je Rennen eine gültige Strecke aus (%s)" % [seen.keys()])
	var fixed := _hazard_mode("eisbergpass", 2)
	fixed.prepare_round(2)
	_check(fixed.track.track_id == "eisbergpass" and fixed.track.hazards.enabled, "Feste Wahl bleibt bei jedem Rennen")
	_done(fixed)
	_done(mode)


## 4 Bots fahren ein Rennen mit 2 Umläufen zu Ende.
func _test_bot_race_track(id: String) -> void:
	print("Bot-Rennen: " + id)
	var mode := _hazard_mode(id, 4, {"umlaeufe": "2"}, true)
	var rec := _record(mode)
	for pid in [1, 2, 3, 4]:
		mode.herd.add_bot(pid)
	var frames := 0
	while rec["finished"].is_empty() and mode.elapsed < 170.0 and frames < 11000:
		await physics_frame
		frames += 1
	print("  (%.1f s Spielzeit)" % mode.elapsed)
	_check(not rec["finished"].is_empty() and mode.progress.any_finished(), "Bots beenden das Rennen (%s)" % id)
	_check(mode.elapsed < 150.0, "… innerhalb von 150 s Spielzeit (%.1f s)" % mode.elapsed)
	var arrived := 0
	for pid in [1, 2, 3, 4]:
		if mode.progress.is_finished(pid):
			arrived += 1
	_check(arrived >= 2, "Mindestens zwei Bots im Ziel (%d)" % arrived)
	_done(mode)


func _check(ok: bool, text: String) -> void:
	print(("  ok    " if ok else "  FEHLER ") + text)
	if not ok:
		_fails += 1
