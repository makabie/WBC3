extends SceneTree
## Automatischer Test der Power-ups (Hering, Blubber-Schicht, Spikes, Megafon).
## Start: Godot_console.exe --headless --path . -s res://tests/test_powerups.gd
##
## Der Modus „Eisscholle“ läuft ohne Netzwerk (Host = dieser PC). Die Zeit
## wird von Hand weitergestellt: elapsed setzen, dann power_ups.tick() – genau
## wie im Physik-Tick des Modus. Die Wirkungen prüfen echte Walrosse mit
## echter Physik.

const TYPES := ["hering", "blubber", "spikes", "megafon"]
const FLOES := ["klassisch", "donut", "treibeis"]
const STEP := 0.05
## Ein Physik-Tick (60 Hz)
const TICK := 1.0 / 60.0

var _fails := 0


func _initialize() -> void:
	await process_frame
	_test_switches()
	for floe_id in FLOES:
		_test_spawning(floe_id)
	_test_floe_breaks()
	_test_pickup()
	_test_hering()
	await _test_blubber()
	await _test_spikes()
	_test_megaphone()
	_test_expiry()
	_test_flags()
	_test_reset()

	root.get_node("InputSync").clear()
	root.get_node("Network").players = {}
	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------------------
# Hilfen
# ---------------------------------------------------------------------------

## Modus mit `count` Walrossen und der Scholle floe_id, Runde vorbereitet,
## Zufallsevents aus. Die Uhr steht – die Tests stellen sie selbst.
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
	mode.settings["zufallsevents"] = false
	mode.settings.merge(extra, true)
	mode.player_ids = ids
	root.add_child(mode)
	mode.setup_mode()
	mode.power_ups.rng.seed = seed_value
	mode.prepare_round(1)
	return mode


## Uhr bis `until` (elapsed) weiterstellen, wie der Host im Physik-Tick.
## check(mode) läuft nach jedem Schritt.
func _run(mode: Node, until: float, check: Callable = Callable()) -> void:
	while mode.elapsed < until - 0.0001:
		mode.elapsed += STEP
		mode.floe.set_time(mode.elapsed)
		mode.power_ups.tick(STEP)
		if check.is_valid():
			check.call(mode)


## Walrosse weit weg vom Eis parken (damit sie nichts einsammeln).
func _park(mode: Node) -> void:
	for w in mode.herd.walruses.values():
		w.position = Vector2(5000 + w.peer_id * 200, 5000)


func _done(mode: Node) -> void:
	mode.end_round()
	mode.free()


func _spawned_types(mode: Node) -> Dictionary:
	var seen := {}
	for entry in mode.power_ups.history:
		if entry[0] == "spawn":
			seen[entry[2]] = true
	return seen


## Alleinstehendes Walross (Host-Physik), weit weg von allem anderen.
func _spawn_walrus(pos: Vector2, peer_id: int = 900) -> Node:
	var w: Node = load("res://core/walrus/walrus.tscn").instantiate()
	w.position = pos
	w.setup(peer_id, 0, 0.0, true)
	root.add_child(w)
	return w


func _physics_frames(count: int) -> void:
	for i in count:
		await physics_frame


# ---------------------------------------------------------------------------
# Schalter und Auslegen
# ---------------------------------------------------------------------------

func _test_switches() -> void:
	print("Schalter")
	var mode := _make_mode("klassisch", {"powerups": false})
	_park(mode)
	_run(mode, 90.0)
	_check(mode.power_ups.history.is_empty(), "Power-ups aus: in 90 s kein Fisch (%d)" % mode.power_ups.history.size())
	_done(mode)
	# Alles an: alle vier Typen kommen vor
	var all_seen := {}
	for round_seed in 3:
		mode = _make_mode("klassisch", {}, 3, round_seed + 1)
		_park(mode)
		_run(mode, 90.0)
		all_seen.merge(_spawned_types(mode))
		_done(mode)
	_check(all_seen.size() == 4, "Alles an: alle vier Typen erscheinen (%s)" % [all_seen.keys()])
	for type in TYPES:
		var seen := {}
		for round_seed in 3:
			mode = _make_mode("klassisch", {"powerup_" + type: false}, 3, round_seed + 10)
			_park(mode)
			_run(mode, 90.0)
			seen.merge(_spawned_types(mode))
			_done(mode)
		_check(not seen.has(type), "%s aus: erscheint nie (gesehen: %s)" % [type, seen.keys()])
		_check(seen.size() == 3, "Die anderen drei kommen weiter (%s)" % [seen.keys()])


func _test_spawning(floe_id: String) -> void:
	print("Auslegen auf %s" % floe_id)
	var mode := _make_mode(floe_id, {}, 4, 7)
	_park(mode)
	var max_count := [0]
	var on_solid := [true]
	_run(mode, 90.0, func(m: Node):
		max_count[0] = maxi(max_count[0], m.power_ups.items.size())
		for item in m.power_ups.items.values():
			if item["age"] <= STEP + 0.001:
				var p: Vector2 = item["pos"]
				for i in 8:
					if not m.floe.is_solid_ice(p + Vector2.from_angle(TAU * i / 8.0) * (m.power_ups.EDGE_MARGIN - 1.0)):
						on_solid[0] = false)
	var history: Array = mode.power_ups.history
	var spawns := history.filter(func(e): return e[0] == "spawn")
	var expired := history.filter(func(e): return e[0] == "expire")
	_check(spawns.size() >= 8, "Etwa alle 8 s ein Fisch (%d in 90 s)" % spawns.size())
	_check(max_count[0] <= 3, "Höchstens drei gleichzeitig (%d)" % max_count[0])
	_check(on_solid[0], "Jeder Fisch liegt auf festem Eis, 40 px vom Rand")
	_check(not expired.is_empty(), "Liegengelassene Fische verfallen")
	# Lebensdauer: kein Fisch älter als powerup_lebensdauer
	_check(mode.power_ups.items.values().all(func(i): return i["age"] <= 15.0 + STEP),
		"Kein Fisch liegt länger als 15 s")
	_done(mode)
	if floe_id == "treibeis":
		mode = _make_mode(floe_id, {"powerup_intervall": 1000.0, "powerup_lebensdauer": 1000.0})
		_park(mode)
		mode.power_ups._spawn_powerup(60, "spikes", 1, Vector2(10, 0))
		var item: Dictionary = mode.power_ups.items[60]
		var before: Vector2 = item["pos"]
		_run(mode, 30.0)
		_check(mode.power_ups.items.has(60) and item["pos"].distance_to(before) > 50.0
			and item["pos"].is_equal_approx(mode.floe.islands[1]["center"] + Vector2(10, 0)),
			"Treibeis: Fisch treibt mit seiner Insel (%.0f px)" % item["pos"].distance_to(before))
		_done(mode)
	# Liegen bleiben lassen: nie mehr als powerup_max
	mode = _make_mode(floe_id, {"powerup_lebensdauer": 1000.0}, 4, 9)
	_park(mode)
	_run(mode, 60.0)
	_check(mode.power_ups.items.size() == 3, "Bleiben sie liegen, kommen nicht mehr als drei (%d)"
		% mode.power_ups.items.size())
	_done(mode)
	# Bevorzugt mit Abstand zu den Walrossen
	mode = _make_mode(floe_id, {}, 4, 8)
	var far := true
	_run(mode, 20.0, func(m: Node):
		for item in m.power_ups.items.values():
			if item["age"] <= STEP + 0.001:
				for w in m.herd.get_alive_walruses():
					if w.position.distance_to(item["pos"]) < m.power_ups.WALRUS_DISTANCE:
						far = false)
	_check(far, "Fische erscheinen mit 120 px Abstand zu den Walrossen")
	_done(mode)


## Bricht das Eis unter einem Fisch weg, verschwindet er.
func _test_floe_breaks() -> void:
	print("Fisch verschwindet mit dem Eis")
	var mode := _make_mode("klassisch")
	_park(mode)
	var pu: Node = mode.power_ups
	var segment := mode.floe.outermost_intact_segments()[0] as int
	var s: Dictionary = mode.floe.segments[segment]
	var a: float = (s["start"] + s["end"]) / 2.0
	var local: Vector2 = Vector2.from_angle(a) * (s["inner"] + s["outer"]) / 2.0
	pu._spawn_powerup(50, "hering", 0, local)
	mode.floe.set_segment_state(segment, 1)
	_check(mode.floe.is_on_ice(local) and not mode.floe.is_solid_ice(local), "Rissiges Eis gilt nicht als fest")
	_run(mode, 0.1)
	_check(pu.items.has(50), "Auf rissigem Eis bleibt der Fisch noch liegen")
	mode.floe.set_segment_state(segment, 2)
	_run(mode, 0.2)
	_check(not pu.items.has(50) and pu.history[-1] == ["expire", 50, "hering", 0], "Eis bricht → Fisch ist weg")
	_done(mode)


# ---------------------------------------------------------------------------
# Einsammeln
# ---------------------------------------------------------------------------

func _test_pickup() -> void:
	print("Einsammeln")
	var mode := _make_mode("klassisch", {"powerup_intervall": 1000.0})
	_park(mode)
	var pu: Node = mode.power_ups
	var w1: Node = mode.herd.get_walrus(1)
	var w2: Node = mode.herd.get_walrus(2)
	pu._spawn_powerup(1, "blubber", 0, Vector2(100, 0))
	w1.position = Vector2(100 + 45, 0)
	_run(mode, 0.1)
	_check(pu.items.has(1), "Außer Reichweite (45 px): bleibt liegen")
	# Zwei Walrosse in Reichweite: das nähere gewinnt
	w1.position = Vector2(100 + 30, 0)
	w2.position = Vector2(100 - 20, 0)
	_run(mode, 0.2)
	_check(not pu.items.has(1), "In Reichweite: eingesammelt")
	_check(pu.history[-1] == ["take", 1, "blubber", 2], "Das nähere Walross bekommt es (%s)" % [pu.history[-1]])
	_check(w2.blubber_time > 7.9 and w1.blubber_time == 0.0, "Nur der Sammler hat die Blubber-Schicht")
	# Nach dem Rundenende (Sieger steht fest) wird nichts mehr eingesammelt
	pu._spawn_powerup(2, "spikes", 0, Vector2(-100, 0))
	w1.position = Vector2(-100, 0)
	mode._finishing = true
	_run(mode, 0.4)
	_check(pu.items.has(2) and w1.spikes_time == 0.0, "Nach dem Rundenende: kein Einsammeln mehr")
	mode._finishing = false
	_done(mode)


# ---------------------------------------------------------------------------
# Wirkungen (echte Walrosse)
# ---------------------------------------------------------------------------

func _test_hering() -> void:
	print("Hering")
	var w := _spawn_walrus(Vector2(5000, 5000))
	w.cry_cd = w.cry_cooldown
	w.apply_powerup("hering", 8.0)
	_check(w.cry_cd == 0.0, "Battle Cry sofort wieder bereit")
	_check(w.get_flags() & w.FLAG_CRY_READY, "Bereit-Bit ist gesetzt")
	w.free()


func _test_blubber() -> void:
	print("Blubber-Schicht")
	var normal := _spawn_walrus(Vector2(5000, 5000), 901)
	var fat := _spawn_walrus(Vector2(5000, 6000), 902)
	fat.apply_powerup("blubber", 8.0)
	await _physics_frames(2)
	_check(is_equal_approx(fat.mass, normal.mass * 2.0), "Doppelt so schwer (%.0f statt %.0f)" % [fat.mass, normal.mass])
	normal.receive_push(Vector2(400, 0), 0)
	fat.receive_push(Vector2(400, 0), 0)
	await physics_frame
	var v_normal: float = normal.linear_velocity.x
	var v_fat: float = fat.linear_velocity.x
	_check(v_normal > 300.0 and absf(v_fat - v_normal / 2.0) < 5.0, "Stoß wirkt halb (%.0f statt %.0f px/s)" % [v_fat, v_normal])
	normal.free()
	fat.free()


func _test_spikes() -> void:
	print("Spikes")
	var input_sync: Node = root.get_node("InputSync")
	var w := _spawn_walrus(Vector2(5000, 5000), 903)
	w.controls_enabled = true
	w.friction_factor = 0.4 # Sudden-Death-Glätte
	w.apply_powerup("spikes", 8.0)
	input_sync.set_input(w.peer_id, {"dir": Vector2.RIGHT, "sprint": false, "tusk": false, "anchor": false})
	await _physics_frames(30)
	_check(absf(w.linear_velocity.x - w.max_speed) < 3.0,
		"Nach 0,5 s volle Fahrt (%.0f px/s)" % w.linear_velocity.x)
	input_sync.set_input(w.peer_id, {"dir": Vector2.ZERO, "sprint": false, "tusk": false, "anchor": false})
	await _physics_frames(15)
	_check(w.linear_velocity.length() < 1.0, "Loslassen: steht nach 0,25 s – kein Rutschen, trotz Glätte (%.1f px/s)"
		% w.linear_velocity.length())
	w.wind = Vector2(90, 0)
	await _physics_frames(30)
	_check(w.linear_velocity.length() < 1.0, "Wind schiebt nicht (%.1f px/s)" % w.linear_velocity.length())
	w.wind = Vector2.ZERO
	w.slip(1.3, 0)
	_check(w.slip_time == 0.0, "Fisch: kein Ausrutschen")
	# Stoß im selben Tick geht nicht verloren
	w.receive_push(Vector2(600, 0), 0)
	await physics_frame
	_check(w.linear_velocity.x > 500.0, "Stoß im selben Tick bleibt erhalten (%.0f px/s)" % w.linear_velocity.x)
	await _physics_frames(60)
	_check(w.linear_velocity.length() < 1.0, "… und wird danach von den Spikes abgebremst")
	# Ohne Spikes rutscht das Walross auf glattem Eis weiter
	w.spikes_time = 0.0
	w.receive_push(Vector2(300, 0), 0)
	await _physics_frames(15)
	_check(w.linear_velocity.x > 200.0, "Ohne Spikes: rutscht weiter (%.0f px/s)" % w.linear_velocity.x)
	input_sync.clear()
	w.free()


func _test_megaphone() -> void:
	print("Megafon")
	var mode := _make_mode("klassisch")
	var herd: Node = mode.herd
	herd.set_controls_enabled(true)
	var w: Node = herd.get_walrus(1)
	var cries := []
	herd.battle_cry_performed.connect(func(id, level, loudness): cries.append([id, level, loudness]))
	w.apply_powerup("megafon", 8.0)
	_check(w.megaphone and w.get_flags() & w.FLAG_MEGAPHONE, "Megafon ist aktiv")
	herd._on_battle_cry_requested(1, 1, -30.0)
	_check(cries.size() == 1 and cries[0] == [1, 3, -30.0], "Grunzen wird zum Urschrei, Lautstärke bleibt (%s)" % [cries])
	_check(herd._pending_cries[-1]["level"] == 3, "Druckwelle in Urschrei-Stärke")
	_check(not w.megaphone, "Megafon ist verbraucht")
	w.cry_cd = 0.0
	w.roar_time = 0.0
	herd._on_battle_cry_requested(1, 1, -30.0)
	_check(cries.size() == 2 and cries[1][1] == 1, "Nächster Schrei wieder normal – genau einmal")
	# Bis zum Rundenende
	w.apply_powerup("megafon", 8.0)
	mode._reset_round("")
	_check(not w.megaphone, "Rundenende: Megafon weg")
	_done(mode)


## Blubber und Spikes laufen nach powerup_dauer ab; erneutes Einsammeln
## setzt die Dauer neu; verschiedene wirken gleichzeitig.
func _test_expiry() -> void:
	print("Ablauf nach 8 s")
	var w := _spawn_walrus(Vector2(5000, 5000), 904)
	w.apply_powerup("blubber", 8.0)
	w.apply_powerup("spikes", 8.0)
	w.apply_powerup("megafon", 8.0)
	for i in 470: # 7,83 s
		w._tick_timers(TICK)
	var flags: int = w.get_flags()
	_check(flags & w.FLAG_BLUBBER and flags & w.FLAG_SPIKES and flags & w.FLAG_MEGAPHONE,
		"Nach 7,8 s wirken alle drei gleichzeitig")
	w.apply_powerup("spikes", 8.0) # Spikes neu eingesammelt
	for i in 15: # 8,08 s
		w._tick_timers(TICK)
	flags = w.get_flags()
	_check(not flags & w.FLAG_BLUBBER and w.blubber_time == 0.0, "Blubber-Schicht nach 8 s abgelaufen")
	_check(flags & w.FLAG_SPIKES, "Erneut eingesammelte Spikes wirken weiter")
	_check(flags & w.FLAG_MEGAPHONE, "Megafon läuft nicht ab (bis zum nächsten Schrei)")
	for i in 480:
		w._tick_timers(TICK)
	_check(not w.get_flags() & w.FLAG_SPIKES, "Spikes 8 s nach dem neuen Einsammeln abgelaufen")
	w.free()


## Die Boni gehen über die Zustands-Bits an die Clients.
func _test_flags() -> void:
	print("Zustands-Bits")
	var host := _spawn_walrus(Vector2(5000, 5000), 905)
	var client: Node = load("res://core/walrus/walrus.tscn").instantiate()
	client.setup(905, 0, 0.0, false)
	root.add_child(client)
	host.apply_powerup("blubber", 8.0)
	host.apply_powerup("megafon", 8.0)
	# Wie im Paket der Herde: als float32
	var packed := PackedFloat32Array([host.get_flags()])
	client.apply_snapshot(Vector2.ZERO, 0.0, int(packed[0]))
	_check(client.flags & client.FLAG_BLUBBER and client.flags & client.FLAG_MEGAPHONE
		and not client.flags & client.FLAG_SPIKES, "Client sieht Blubber und Megafon, keine Spikes")
	_check(host.FLAG_BLUBBER == 1024 and host.FLAG_SPIKES == 2048 and host.FLAG_MEGAPHONE == 4096,
		"Bits 1024, 2048, 4096")
	host.free()
	client.free()


func _test_reset() -> void:
	print("Rundenwechsel")
	var mode := _make_mode("donut")
	_park(mode)
	_run(mode, 20.0)
	_check(not mode.power_ups.items.is_empty(), "Fische liegen")
	var w: Node = mode.herd.get_walrus(1)
	w.apply_powerup("spikes", 8.0)
	mode._reset_round("")
	_check(mode.power_ups.items.is_empty(), "Reset: alle Fische weg")
	_check(w.spikes_time == 0.0, "Reset: Boni weg")
	_done(mode)


func _check(condition: bool, text: String) -> void:
	print(("  ✓ " if condition else "  ✗ ") + text)
	if not condition:
		_fails += 1
