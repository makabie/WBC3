extends SceneTree
## Automatischer Test des Bauchrutsch-Rennens (Paket 1: Strecke, Startplätze,
## Umläufe, Plätze, Ziel, Nachlauf, Zeitlimit, Wände, Bots) und der
## Kern-Haken place_at() und bot_driver. Paket 2: Schrei-Bremse (Haken
## cry_effect / cry_radius, Walrus.brake(), roar_slows).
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
	await _test_walls()
	await _test_bot_race()
	_test_cry_hooks_default()
	_test_walrus_brake()
	_test_cry_brake()
	_test_cry_strongest_and_counter()
	_test_cry_lapped_and_finished()
	await _test_brake_physics()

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
	_check(options.size() == 1 and options[0]["key"] == "umlaeufe"
		and options[0]["werte"].keys() == ["2", "3", "5"], "Lobby-Option „Umläufe“: 2, 3, 5")
	_check(registry.default_options("rennen") == {"umlaeufe": "3"}, "Standard: 3 Umläufe")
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


func _check(ok: bool, text: String) -> void:
	print(("  ok    " if ok else "  FEHLER ") + text)
	if not ok:
		_fails += 1
