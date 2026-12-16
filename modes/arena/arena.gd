extends GameMode
## Spielmodus „Battle-Cry-Arena“ – ein Top-down-Shooter für 2–12 Walrosse.
##
## Wer als Letzter steht, gewinnt die Runde. Jedes Walross hat 100 Lebens-
## punkte, in der Runde gibt es keine Wiederbelebung. Gezielt wird mit der
## Maus, die Fisch-Kanone feuert, solange die linke Maustaste gehalten wird.
##
##   0 s   Walrosse stehen auf einer Ellipse um die Mitte, Countdown, los
##  60 s   Frostring: ein Kreis schrumpft in 45 s auf null, außerhalb kostet
##         es Leben – so endet jede Runde
##
## Robben-Granate (rechte Maustaste) und Eiszapfen-Falle (Q) leben in
## arena_weapons.gd; beide wirken einmal pro Tastendruck (Flanke).
##
## Brüll-Super (arena_roar.gd): E halten oder ins Mikro brüllen lädt, wer
## lädt, steht still und nimmt mehr Schaden; Loslassen löst eine Schallwelle
## aus. Der normale Battle Cry (Druckwelle der Herde) ruht hier.
##
## Power-ups (arena_power_ups.gd): Netzteil, scharfe Pizza und Schischa
## liegen als Fundstücke in der Arena; der Zustand gehört der Arena.
##
## Punkte: Rundensieg + je ein Punkt pro Abschuss.
## Aller Schaden läuft durch deal_damage(). Das Rundenende prüft
## _check_round_over() einmal am Ende des Ticks – fallen zwei im selben Tick,
## ist es ein Unentschieden.
## Wie immer rechnet nur der Host; Clients zeigen an (Leben und Zeit kommen
## 20× pro Sekunde, Schüsse und Abschüsse zuverlässig als Ereignis).
## Alle Zahlen stehen in config/spielmodi.cfg im Abschnitt [arena].

## So oft pro Sekunde gehen Zeit und Leben an die Clients
const STATE_SEND_INTERVAL := 0.05
## Kamera: so viel Rand um das Spielfeld (Pixel)
const CAMERA_MARGIN := 70.0
## Bots brüllen nur, wenn kein Gegner näher steht (Pixel) …
const BOT_ROAR_DISTANCE := 300.0
## … und dann mit dieser Wahrscheinlichkeit pro Tick
const BOT_ROAR_CHANCE := 0.01
## Bots werfen auf Gegner in diesem Abstand (Pixel) …
const BOT_GRENADE_MIN := 200.0
const BOT_GRENADE_MAX := 420.0
## … und tun das mit dieser Wahrscheinlichkeit pro Tick; Fallen noch seltener
const BOT_GRENADE_CHANCE := 0.01
const BOT_TRAP_CHANCE := 0.002

## Sekunden seit Rundenbeginn
var elapsed := 0.0
## Peer-ID → Lebenspunkte (auf allen PCs, Clients bekommen sie vom Host)
var health: Dictionary = {}
## Radius des sicheren Kreises um die Mitte (INF = noch kein Frost)
var frost_radius := INF
## Nummer der laufenden Runde (auf allen PCs)
var round_number := 0

var _running := false
var _finishing := false
var _frost_called := false
var _send_timer := 0.0
## Zählt Runden mit, damit alte Timer keine neue Runde stören
var _round_token := 0
## Peer-IDs, die das Spiel verlassen haben
var _gone: Dictionary = {}
## Client: Uhr am Rundenende angehalten – späte Zeit-Pakete verwerfen
var _clock_stopped := false
## Bots: Peer-ID → { "until": Rundenzeit, "strength": Brüllstärke }
var _bot_roars: Dictionary = {}
## Host: Peer-ID → Tasten (grenade/trap) im letzten Tick, für die Flanke
var _prev_keys: Dictionary = {}

@onready var map: ArenaMap = $Karte
@onready var weapons: ArenaWeapons = $Waffen
@onready var roar: ArenaRoar = $Bruellen
@onready var power_ups: ArenaPowerUps = $PowerUps
@onready var camera: Camera2D = $Kamera


func setup_mode() -> void:
	herd = $Herde
	herd.splash_on_death = false # kein Wasser in der Arena
	herd.bot_home = _bot_home
	herd.bot_extra = _bot_extra
	# Gehaltenes Brüllen statt Einzelschrei: der Brüll-Super ersetzt den
	# Battle Cry der Herde (in _exit_tree wieder aus)
	herd.battle_cry_enabled = false
	InputSync.hold_roar = true
	weapons.arena = self
	roar.arena = self
	map.build(player_ids.size(), float(get_setting("breite_basis", 1100.0)),
		float(get_setting("breite_pro_spieler", 60.0)))
	_reset_health()
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()


func _exit_tree() -> void:
	# Der nächste Modus (z. B. die Eisscholle) bekommt wieder Einzelschreie
	InputSync.hold_roar = false


## Kamera steht fest und zeigt die ganze Arena.
func _fit_camera() -> void:
	var view := get_viewport_rect().size
	var needed := map.rect.size + Vector2(CAMERA_MARGIN, CAMERA_MARGIN) * 2.0
	var z := minf(view.x / needed.x, view.y / needed.y)
	camera.position = map.rect.get_center()
	camera.zoom = Vector2(z, z)


func max_health() -> float:
	return float(get_setting("leben", 100.0))


func _reset_health() -> void:
	health.clear()
	for id in player_ids:
		health[id] = max_health()


# ---------------------------------------------------------------------------
# Schnittstelle (Host)
# ---------------------------------------------------------------------------

func prepare_round(new_round_number: int) -> void:
	_round_token += 1
	_running = false
	_finishing = false
	_frost_called = false
	elapsed = 0.0
	_reset_round.rpc(new_round_number)
	var ids: Array[int] = []
	for id in player_ids:
		if Network.players.has(id) and not _gone.has(id):
			ids.append(id)
	var starts := {}
	var points := map.spawn_points(ids.size())
	for i in ids.size():
		starts[ids[i]] = points[i]
	herd.spawn_walruses(starts, map.rect.get_center())
	# Griffig statt rutschig, Blick folgt der Maus
	for w: Walrus in herd.walruses.values():
		w.face_aim = true
		w.acceleration = float(get_setting("beschleunigung", 1300.0))
		w.max_speed = float(get_setting("hoechsttempo", 260.0))
	herd.set_friction_factor(float(get_setting("reibung", 2.5)))
	herd.set_controls_enabled(false)


func begin_round() -> void:
	herd.set_controls_enabled(true)
	_running = true


func end_round() -> void:
	_running = false
	_reset_round.rpc(0)


func on_player_left(peer_id: int) -> void:
	_gone[peer_id] = true
	var w := herd.get_walrus(peer_id)
	if w and w.alive:
		w.knock_out()
		_check_round_over()


func get_status_text() -> String:
	var t := int(elapsed)
	var text := "%d:%02d" % [t / 60, t % 60]
	if is_frost_active():
		text += "  ·  FROST! Bleib im Kreis!"
	var me: Walrus = herd.get_walrus(Network.my_id()) if herd else null
	if me and me.alive:
		text += "\nLeben: %d" % ceili(health.get(me.peer_id, max_health()))
	elif me:
		text += "\nAusgeschieden – du schaust zu."
	if me and me.alive and roar.is_charging(me.peer_id):
		text += "  ·  BRÜLLEN %d %% – verwundbar!" % roundi(roar.get_charge(me.peer_id) * 100.0)
	var bonus := power_ups.own_status_text()
	if bonus != "":
		text += "\n" + bonus
	return text


func get_abilities() -> Array[Dictionary]:
	var me: Walrus = herd.get_walrus(Network.my_id()) if herd else null
	var flags := me.flags if me and me.alive else 0
	var shorted := power_ups.is_shorted(Network.my_id())
	var busy := shorted or flags & (Walrus.FLAG_ROAR | Walrus.FLAG_SLIP | Walrus.FLAG_ANCHOR) != 0
	var armed := power_ups.has_netzteil(Network.my_id())
	return [
		{"key": "fire", "label": "Feuer [LMB]" if power_ups.is_pizza(Network.my_id()) else "Fisch [LMB]", "ready": flags & Walrus.FLAG_ALIVE != 0 and not busy},
		{"key": "grenade", "label": "Netzteil [RMB]" if armed else "Granate [RMB]",
			"ready": flags & Walrus.FLAG_ALIVE != 0 and not busy and (armed or _off_cooldown("granate"))},
		{"key": "trap", "label": "Falle [Q]",
			"ready": flags & Walrus.FLAG_ALIVE != 0 and not busy and _off_cooldown("falle")},
		{"key": "sprint", "label": "Sprint [Leertaste]", "ready": flags & Walrus.FLAG_SPRINT_READY != 0},
		{"key": "tusk", "label": "Hieb [F]", "ready": flags & Walrus.FLAG_TUSK_READY != 0},
		{"key": "anchor", "label": "Anker [Shift]", "ready": flags & Walrus.FLAG_ANCHOR_READY != 0},
		{"key": "cry", "label": "Brüll-Super [E / Mikro]", "ready": flags & Walrus.FLAG_CRY_READY != 0},
	]


func _off_cooldown(kind: String) -> bool:
	return weapons.cooldown_left(kind, Network.my_id()) <= 0.0


## HUD-Balken: eigene Super-Ladung, solange geladen wird.
func get_charge() -> float:
	var charge := roar.get_charge(Network.my_id()) if roar else 0.0
	return charge if charge > 0.0 else -1.0


func get_stat_columns() -> Array:
	return [["Abschüsse", "abschuesse"], ["Schaden", "schaden"]]


# ---------------------------------------------------------------------------
# Spiellogik (Host)
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		# Clients: Zeit weiterlaufen lassen (wird regelmäßig korrigiert)
		if _running:
			elapsed += delta
		_update_frost_radius()
		weapons.advance(delta)
		power_ups.advance(delta)
		return
	if _running:
		tick(delta)


## Host: ein Spiel-Tick (wird von _physics_process aufgerufen; Tests rufen
## ihn mit eigener Uhr auf).
func tick(delta: float) -> void:
	elapsed += delta
	_update_frost(delta)
	power_ups.tick(delta)
	roar.tick(delta)
	_update_weapons(delta)
	_check_round_over()
	_send_state(delta)


## Ist der Frostring schon unterwegs?
func is_frost_active() -> bool:
	return elapsed >= float(get_setting("frost_ab", 60.0))


## Radius des sicheren Kreises aus der Rundenzeit (auf allen PCs gleich).
func _update_frost_radius() -> void:
	var start := float(get_setting("frost_ab", 60.0))
	if elapsed < start:
		frost_radius = INF
		return
	var duration := maxf(float(get_setting("frost_dauer", 45.0)), 0.01)
	frost_radius = map.circumradius() * clampf(1.0 - (elapsed - start) / duration, 0.0, 1.0)


func _update_frost(delta: float) -> void:
	_update_frost_radius()
	if not is_frost_active():
		return
	if not _frost_called:
		_frost_called = true
		callout.emit("sudden_death")
	var damage := float(get_setting("frost_schaden", 8.0)) * delta
	for w in herd.get_alive_walruses():
		if w.position.distance_to(map.rect.get_center()) > frost_radius:
			deal_damage(w, damage, 0, "Frost")


## Darf das Walross gerade eine Waffe benutzen?
func can_use_weapons(w: Walrus) -> bool:
	return w.alive and w.controls_enabled and w.roar_time <= 0.0 \
		and w.slip_time <= 0.0 and w.anchor_time <= 0.0 \
		and not power_ups.is_shorted(w.peer_id)


func _update_weapons(delta: float) -> void:
	for w in herd.get_alive_walruses():
		var input := InputSync.get_input(w.peer_id)
		if input.get("fire", false) and can_use_weapons(w):
			var aim := map.clamp_point(input.get("aim", w.position))
			# Scharfe Pizza: Feuerspucken statt Fisch
			if power_ups.is_pizza(w.peer_id):
				power_ups.try_flame(w, aim)
			else:
				weapons.try_fire(w, aim)
		# Granate und Falle: nur beim Tastendruck (Flanke), nicht beim Halten
		var prev: Dictionary = _prev_keys.get(w.peer_id, {})
		var grenade: bool = input.get("grenade", false)
		var trap: bool = input.get("trap", false)
		if can_use_weapons(w):
			if grenade and not prev.get("grenade", false):
				weapons.try_throw(w, map.clamp_point(input.get("aim", w.position)))
			if trap and not prev.get("trap", false):
				weapons.try_place_trap(w)
		_prev_keys[w.peer_id] = {"grenade": grenade, "trap": trap}
	weapons.tick(delta)


## Host: Schaden zufügen. Kappt am Restleben, zählt „schaden“ (nur an
## Gegnern) und merkt den Abschuss. from_id = Verursacher (0 = niemand, z. B.
## Frost; wer gegangen ist, zählt als 0). Im Nachlauf gibt es keinen Schaden.
## Wer gerade den Brüll-Super lädt, nimmt super_verwundbar-fachen Schaden.
func deal_damage(target: Walrus, amount: float, from_id: int, reason: String) -> void:
	if not _running or _finishing or target == null or not target.alive or amount <= 0.0:
		return
	if roar.is_charging(target.peer_id):
		amount *= float(get_setting("super_verwundbar", 1.5))
	if _gone.has(from_id) or not player_ids.has(from_id):
		from_id = 0
	var current: float = health.get(target.peer_id, max_health())
	var dealt := minf(amount, current)
	health[target.peer_id] = current - dealt
	if from_id != 0 and from_id != target.peer_id:
		Stats.add(from_id, "schaden", roundi(dealt))
	if health[target.peer_id] <= 0.0001:
		health[target.peer_id] = 0.0
		_knock_out(target, from_id, reason)


func _knock_out(victim: Walrus, killer_id: int, reason: String) -> void:
	victim.knock_out()
	if killer_id == victim.peer_id:
		killer_id = 0 # Selbst-Abschuss gibt keinen Punkt
	if killer_id != 0:
		Stats.add(killer_id, "abschuesse")
		points_awarded.emit(killer_id, int(get_setting("punkte_abschuss", 1)), "Abschuss")
	_knocked_out.rpc(victim.peer_id, killer_id, reason)


## Einmal am Tick-Ende: steht nur noch einer (oder keiner)?
func _check_round_over() -> void:
	if _finishing or not _running:
		return
	var alive := herd.get_alive_ids()
	if alive.size() > 1:
		return
	_finishing = true
	var winner: int = alive[0] if alive.size() == 1 else 0
	if winner != 0:
		callout.emit("letztes_walross")
	# Kurzer Nachlauf ohne Schaden, dann ist die Runde vorbei
	var token := _round_token
	await get_tree().create_timer(float(get_setting("nachlauf", 1.0)), false, true).timeout
	if token != _round_token:
		return
	_running = false
	_finish_round.rpc(elapsed, winner)
	herd.set_controls_enabled(false)
	if winner != 0:
		points_awarded.emit(winner, int(get_setting("punkte_rundensieg", 3)), "Rundensieg")
	round_finished.emit(winner)


## Host → Clients: Zeit, Leben und Super-Ladung (20× pro Sekunde).
func _send_state(delta: float) -> void:
	_send_timer -= delta
	if _send_timer > 0.0 or not Network.is_online():
		return
	_send_timer = STATE_SEND_INTERVAL
	var data := PackedFloat32Array()
	for id in player_ids:
		data.append(health.get(id, 0.0))
	_mode_state.rpc(elapsed, data, roar.get_charges(player_ids), power_ups.get_flags(player_ids))


## Host: Schuss an alle verteilen (von ArenaWeapons).
func spawn_shot(id: int, start: Vector2, velocity: Vector2, owner_id: int) -> void:
	_spawn_shot.rpc(id, start, velocity, owner_id)


## Host: Granate (kind „robbe“ oder „netzteil“) bei allen starten.
func throw_grenade(id: int, kind: String, from: Vector2, to: Vector2, owner_id: int) -> void:
	_throw.rpc(id, kind, from, to, owner_id)


## Host: Granate explodiert bei allen (kind „aus“ = von der Schallwelle gelöscht).
func explode_grenade(id: int, kind: String, pos: Vector2) -> void:
	_explode.rpc(id, kind, pos)


func place_trap(id: int, pos: Vector2, owner_id: int) -> void:
	_place_trap.rpc(id, pos, owner_id)


func remove_trap(id: int, triggered: bool) -> void:
	_remove_trap.rpc(id, triggered)


## Host: Schuss bei allen entfernen; pos = echter Endpunkt, hit = Walross getroffen.
func remove_shot(id: int, pos: Vector2, hit: bool) -> void:
	_remove_shot.rpc(id, pos, hit)


# ---------------------------------------------------------------------------
# Bots (Host und --bot)
# ---------------------------------------------------------------------------

## Sicherer Bereich für Bots: der Frostkreis (mit Abstand), sonst fast alles.
func _bot_home(_pos: Vector2) -> Dictionary:
	var radius := map.rect.size.length()
	if frost_radius < INF:
		radius = maxf(frost_radius - 70.0, 0.0)
	return {"center": map.rect.get_center(), "radius": radius}


## Nächsten Gegner anvisieren, unter 500 px und bei freier Sicht feuern.
func _bot_extra(w: Walrus, input: Dictionary) -> Dictionary:
	var target: Walrus = null
	for other in herd.get_alive_walruses():
		if other != w and not power_ups.hides(other, w.peer_id) and (target == null
				or w.position.distance_to(other.position) < w.position.distance_to(target.position)):
			target = other
	if target == null:
		return input
	var result := input.duplicate()
	result["aim"] = target.position
	result["fire"] = w.position.distance_to(target.position) < 500.0 \
		and not map.hits_wall(w.position, target.position, weapons.shot_radius())
	var dist := w.position.distance_to(target.position)
	result["grenade"] = dist >= BOT_GRENADE_MIN and dist <= BOT_GRENADE_MAX \
		and randf() < BOT_GRENADE_CHANCE
	result["trap"] = randf() < BOT_TRAP_CHANCE
	result["roar"] = _bot_roar(w, w.position.distance_to(target.position))
	result["roar_db"] = 0.0
	return result


## Bots brüllen 2–4 s (mit zufälliger Stärke), wenn niemand unter 300 px
## steht und der Super bereit ist. Liefert die Brüllstärke.
func _bot_roar(w: Walrus, nearest: float) -> float:
	var st: Dictionary = _bot_roars.get(w.peer_id, {})
	if st.get("until", -1.0) > elapsed:
		return st["strength"]
	var ready := w.flags & Walrus.FLAG_CRY_READY != 0 if not multiplayer.is_server() else w.cry_cd <= 0.0
	if ready and nearest > BOT_ROAR_DISTANCE and randf() < BOT_ROAR_CHANCE:
		st = {"until": elapsed + randf_range(2.0, 4.0), "strength": randf_range(0.4, 1.0)}
		_bot_roars[w.peer_id] = st
		return st["strength"]
	return 0.0


# ---------------------------------------------------------------------------
# RPCs
# ---------------------------------------------------------------------------

## Host → alle: neue Runde (round_number > 0) oder aufräumen (0).
@rpc("authority", "reliable", "call_local")
func _reset_round(new_round_number: int) -> void:
	elapsed = 0.0
	_running = false
	frost_radius = INF
	# Beim Aufräumen bleibt die Uhr stehen, bis die nächste Runde beginnt
	_clock_stopped = new_round_number == 0
	_reset_health()
	weapons.reset()
	roar.reset()
	power_ups.reset()
	_bot_roars.clear()
	_prev_keys.clear()
	Engine.time_scale = 1.0
	if new_round_number > 0:
		round_number = new_round_number
		print("[Arena] Runde %d: %d Walrosse" % [round_number, Network.players.size()])


@rpc("authority", "reliable", "call_local")
func _spawn_shot(id: int, start: Vector2, velocity: Vector2, owner_id: int) -> void:
	weapons.add_shot(id, start, velocity, owner_id)
	Sfx.play("kanone", -10.0)


@rpc("authority", "reliable", "call_local")
func _remove_shot(id: int, pos: Vector2, hit: bool) -> void:
	weapons.remove_shot(id)
	if hit:
		Sfx.play("treffer", -6.0)
		RingEffect.spawn(self, pos, 22.0, Color(1, 0.6, 0.3), 0.25, 1, 3.0)
	else:
		RingEffect.spawn(self, pos, 12.0, Color(0.9, 0.95, 1), 0.2, 1, 2.0)


## Host → alle: Granate fliegt los (kind „robbe“ oder „netzteil“).
@rpc("authority", "reliable", "call_local")
func _throw(id: int, kind: String, from: Vector2, to: Vector2, owner_id: int) -> void:
	weapons.add_grenade(id, kind, from, to, owner_id)
	if kind == "netzteil":
		Sfx.play("netzteil", -4.0)
	else:
		Sfx.play("robbe", -4.0) # „Ork!“


## Host → alle: Granate ist explodiert (kind „aus“: gelöscht, ohne Knall).
@rpc("authority", "reliable", "call_local")
func _explode(id: int, kind: String, pos: Vector2) -> void:
	weapons.remove_grenade(id)
	if kind == "aus":
		RingEffect.spawn(self, pos, 20.0, Color(0.9, 0.95, 1), 0.25, 1, 2.0)
		return
	if kind == "netzteil":
		var big := float(get_setting("netzteil_radius", 190.0))
		Sfx.play("explosion", -2.0)
		RingEffect.spawn(self, pos, big, Color(0.5, 0.8, 1.0), 0.45, 3, 6.0)
		RingEffect.spawn(self, pos, big * 0.5, Color(1, 1, 0.8), 0.3, 1, 10.0)
		return
	var radius := float(get_setting("granate_radius", 110.0))
	Sfx.play("explosion", -2.0)
	RingEffect.spawn(self, pos, radius, Color(1, 0.55, 0.2), 0.4, 2, 6.0)
	RingEffect.spawn(self, pos, radius * 0.5, Color(1, 0.9, 0.5), 0.3, 1, 8.0)


## Host → alle: Falle gelegt.
@rpc("authority", "reliable", "call_local")
func _place_trap(id: int, pos: Vector2, owner_id: int) -> void:
	weapons.add_trap(id, pos, owner_id)
	Sfx.play("falle", -8.0)


## Host → alle: Falle weg (ausgelöst, abgelaufen, verdrängt oder gelöscht).
@rpc("authority", "reliable", "call_local")
func _remove_trap(id: int, triggered: bool) -> void:
	var trap: Dictionary = weapons.traps.get(id, {})
	weapons.remove_trap(id)
	if triggered and not trap.is_empty():
		Sfx.play("rutschen", -4.0)
		RingEffect.spawn(self, trap["pos"], 40.0, Color(0.7, 0.9, 1.0), 0.35, 2, 4.0)


## Host → alle: ein Walross ist ausgeschaltet.
@rpc("authority", "reliable", "call_local")
func _knocked_out(victim_id: int, killer_id: int, reason: String) -> void:
	health[victim_id] = 0.0
	Sfx.play("ko")
	var w: Walrus = herd.get_walrus(victim_id) if herd else null
	if w:
		RingEffect.spawn(self, w.position, 60.0, Color(1, 0.4, 0.3), 0.6, 2, 5.0)
	print("[Arena] Runde %d: %s ausgeschaltet von %s (%s)" % [round_number, Network.player_name(victim_id),
		Network.player_name(killer_id) if killer_id else "niemand", reason])


## Host → alle: Runde vorbei, Uhr anhalten.
@rpc("authority", "reliable", "call_local")
func _finish_round(end_elapsed: float, winner_id: int) -> void:
	elapsed = end_elapsed
	_running = false
	_clock_stopped = true
	_update_frost_radius()
	print("[Arena] Runde %d vorbei, Sieger: %s" % [round_number,
		Network.player_name(winner_id) if winner_id else "niemand"])


@rpc("authority", "unreliable_ordered")
func _mode_state(new_elapsed: float, health_data: PackedFloat32Array, charge_data: PackedFloat32Array,
		power_data: PackedInt32Array) -> void:
	if _clock_stopped:
		return # Paket kam nach dem Rundenende an
	elapsed = new_elapsed
	_running = true # ab jetzt zählt der Client die Zeit selbst weiter
	for i in mini(health_data.size(), player_ids.size()):
		health[player_ids[i]] = health_data[i]
	roar.set_charges(player_ids, charge_data)
	power_ups.set_flags(player_ids, power_data)
