extends GameMode
## Spielmodus „Eisscholle“.
##
## Wer als letztes Walross noch auf der Scholle ist, gewinnt die Runde.
## Welche Scholle gespielt wird (klassisch, Donut oder jede Runde per Zufall),
## stellt der Host in der Lobby ein (Einstellung „scholle“).
##
##   0 s   Walrosse stehen im Kreis am Rand, Countdown, los
##  30 s   Die Scholle bricht stückweise vom Rand ab (Risse vorher sichtbar)
##  90 s   Sudden Death: nur noch der Kern, das Eis wird rutschiger
## Treibeis: sieben Inseln treiben auseinander (Lage = Funktion von elapsed,
## auf allen PCs gleich). Wer sprintet, springt über den Spalt. Statt Rand-
## stücken versinkt alle treibeis_abbruch_intervall Sekunden eine Außeninsel.
## Ansager-Rufe (callout): Doppel-Platsch (zwei Stürze binnen
## DOUBLE_SPLASH_WINDOW), Schollenbruch (erster Riss der Runde), Letztes
## Walross (Runde endet mit einem Überlebenden), Sudden Death.
## Ausgeschiedene fliegen als Geister-Möwe herum und werfen Fische.
## Zufallsevents (Orca, Schneesturm, Robbenparade) steuert der Knoten
## „Ereignisse“ (events/event_director.gd); Lobby-Häkchen „zufallsevents“.
## Power-up-Fische (Hering, Blubber-Schicht, Spikes, Megafon) legt der Knoten
## „PowerUps“ (power_ups.gd) aus; Lobby-Häkchen „powerups“.
##
## Punkte: Rundensieg + je ein Punkt für jedes Walross, das man zuletzt
## berührt hat, bevor es ins Wasser fiel.
## Alle Zahlen stehen in config/spielmodi.cfg im Abschnitt [eisscholle].

const GULL_SPEED := 380.0
## So weit dürfen Möwen über die Scholle hinaus fliegen
const GULL_MARGIN := 140.0
## Fisch: so lange fällt er, so groß ist er, so lange rutscht man
const FISH_FALL_TIME := 0.5
const FISH_RADIUS := 18.0
const FISH_SLIP_TIME := 1.3
## Zwei Stürze innerhalb dieser Zeit (s) = „Doppel-Platsch!“
const DOUBLE_SPLASH_WINDOW := 1.0
## So oft pro Sekunde gehen Zeit und Möwen an die Clients
const STATE_SEND_INTERVAL := 0.05

## Peer-ID → { "pos": Vector2, "cooldown": float }
var gulls: Dictionary = {}
## Fisch-ID → { "pos": Vector2, "age": float, "owner": int, "island": int,
## "local": Vector2 } – der Fisch treibt mit seiner Insel (island -1 =
## Wasser, local ist dann die Weltposition).
var fish: Dictionary = {}
## Sekunden seit Rundenbeginn
var elapsed := 0.0
## ID der Scholle dieser Runde (siehe FloeLayouts)
var floe_id := "klassisch"

var _running := false
var _finishing := false
var _sudden_death := false
var _next_break := 0.0
var _next_fish_id := 1
var _send_timer := 0.0
## Zählt Runden mit, damit alte Timer keine neue Runde stören
var _round_token := 0
## Peer-IDs, die das Spiel verlassen haben (bekommen keine Möwe)
var _gone: Dictionary = {}
## Ansager: Zeitpunkt (elapsed) des letzten Sturzes, -1 = keiner offen
var _last_fall_time := -1.0
## Ansager: „Schollenbruch“ schon gerufen in dieser Runde?
var _break_called := false
## Client: Uhr am Rundenende angehalten – späte Zeit-Pakete verwerfen
var _clock_stopped := false

@onready var floe: IceFloe = $Scholle
@onready var camera: Camera2D = $Kamera
@onready var events: EventDirector = $Ereignisse
@onready var power_ups: PowerUps = $PowerUps


func setup_mode() -> void:
	herd = $Herde
	herd.bot_home = floe.bot_home
	# Bis der Host die erste Runde vorbereitet: die eingestellte Scholle,
	# bei „Zufall“ erst einmal die klassische.
	var wanted := str(get_setting("scholle", "klassisch"))
	floe_id = "klassisch" if wanted == FloeLayouts.RANDOM_ID else wanted
	_build_floe()
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()


## Radius der klassischen Scholle (Grundmaß für alle Layouts).
func _floe_radius() -> float:
	return float(get_setting("radius_basis", 260.0)) \
		+ float(get_setting("radius_pro_spieler", 28.0)) * player_ids.size()


func _build_floe() -> void:
	floe.build(FloeLayouts.create(floe_id, _floe_radius(), float(get_setting("radius_kern", 150.0)), {
		"gap_start": float(get_setting("treibeis_spalt_start", 40.0)),
		"drift": float(get_setting("treibeis_drift", 2.0)),
		"gap_max": float(get_setting("treibeis_spalt_max", 110.0)),
	}))
	floe_id = floe.layout_id


## Einstellung je nach Scholle: Treibeis hat eigene Abbruch-Werte.
func _break_setting(key: String, default: float) -> float:
	if floe_id == "treibeis":
		return float(get_setting("treibeis_" + key, get_setting(key, default)))
	return float(get_setting(key, default))


## Kamera so zoomen, dass die ganze Scholle zu sehen ist.
func _fit_camera() -> void:
	var view := get_viewport_rect().size
	var needed := 2.0 * (floe.extent() + 90.0)
	var z := minf(view.x, view.y) / needed
	camera.zoom = Vector2(z, z)


# ---------------------------------------------------------------------------
# Schnittstelle (Host)
# ---------------------------------------------------------------------------

func prepare_round(_round_number: int) -> void:
	_round_token += 1
	_running = false
	_finishing = false
	_sudden_death = false
	_last_fall_time = -1.0
	_break_called = false
	elapsed = 0.0
	# Scholle bestimmen („Zufall“ lost jede Runde neu aus) – alle bauen sie neu
	var wanted := str(get_setting("scholle", "klassisch"))
	_reset_round.rpc(FloeLayouts.pick_random() if wanted == FloeLayouts.RANDOM_ID else wanted)
	# Walrosse gleichmäßig auf die Startplätze der Scholle stellen
	var ids: Array[int] = []
	for id in player_ids:
		if Network.players.has(id):
			ids.append(id)
	var starts := {}
	var points := floe.spawn_points(ids.size())
	for i in ids.size():
		starts[ids[i]] = points[i]
	herd.spawn_walruses(starts, Vector2.ZERO)
	herd.set_controls_enabled(false)
	herd.set_friction_factor(1.0)


func begin_round() -> void:
	herd.set_controls_enabled(true)
	_next_break = float(get_setting("schrumpfen_ab", 30.0))
	_running = true


## Uhr anhalten (Rundenende): Host und Clients bleiben bei derselben Zeit
## und damit bei derselben Lage der Inseln stehen.
func _halt_clock() -> void:
	_stop_clock.rpc(elapsed)
	for w in herd.walruses.values():
		w.ice_velocity = Vector2.ZERO
		w.wind = Vector2.ZERO
		w.clear_powerups()


func end_round() -> void:
	_running = false
	_reset_round.rpc("")


func on_player_left(peer_id: int) -> void:
	_gone[peer_id] = true
	gulls.erase(peer_id)
	var w := herd.get_walrus(peer_id)
	if w and w.alive:
		w.fall_into_water()
		_check_round_over()


func get_status_text() -> String:
	var t := int(elapsed)
	var text := "%s  ·  %d:%02d" % [FloeLayouts.display_name(floe_id), t / 60, t % 60]
	if _sudden_death:
		text += "  ·  SUDDEN DEATH!"
	elif elapsed >= float(get_setting("schrumpfen_ab", 30.0)):
		text += "  ·  Die Scholle bricht!"
	if gulls.has(Network.my_id()):
		var fish_ready: bool = gulls[Network.my_id()]["cooldown"] <= 0.0
		text += "\nDu bist eine Geister-Möwe! WASD fliegen, Leertaste = Fisch %s" \
			% ("bereit" if fish_ready else "lädt …")
	var bonus := power_ups.own_status_text()
	if bonus != "":
		text += "
" + bonus
	return text


# ---------------------------------------------------------------------------
# Spiellogik (Host)
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		# Clients: Zeit weiterlaufen lassen (wird regelmäßig korrigiert)
		if _running:
			elapsed += delta
		floe.set_time(elapsed)
		_age_fish(delta)
		_place_fish()
		power_ups.advance(delta)
		return
	if not _running:
		return
	elapsed += delta
	floe.set_time(elapsed)
	_place_fish()
	_update_ice_velocity()
	_update_shrinking()
	_update_gulls(delta)
	_update_fish(delta)
	events.tick(delta)
	power_ups.tick(delta)
	_check_falls()
	_send_state(delta)


## Walrosse werden vom treibenden Eis mitgenommen (wer springt, nicht).
func _update_ice_velocity() -> void:
	for w in herd.get_alive_walruses():
		if floe.jump_by_sprint and w.sprint_time > 0.0:
			w.ice_velocity = Vector2.ZERO
		else:
			w.ice_velocity = floe.ice_velocity_at(w.position)


## Fische liegen auf ihrer Insel und treiben mit ihr.
func _place_fish() -> void:
	for f in fish.values():
		var island: int = f["island"]
		if island >= 0 and island < floe.islands.size():
			f["pos"] = floe.islands[island]["center"] + f["local"]


func _update_shrinking() -> void:
	var warning := _break_setting("riss_vorwarnung", 2.0)
	if not _sudden_death and elapsed >= float(get_setting("sudden_death_ab", 90.0)):
		# Sudden Death: alles außer dem Kern reißt auf einmal, Eis wird glatter
		_sudden_death = true
		_set_sudden_death.rpc()
		callout.emit("sudden_death")
		herd.set_friction_factor(get_setting("reibung_sudden_death", 0.4))
		_crack_and_break(floe.intact_segments(), warning)
		return
	if _sudden_death or elapsed < _next_break:
		return
	_next_break = elapsed + _break_setting("abbruch_intervall", 1.5)
	var candidates := floe.outermost_intact_segments()
	if not candidates.is_empty():
		if not _break_called:
			_break_called = true
			callout.emit("schollenbruch")
		_crack_and_break([candidates.pick_random()], warning)


## Segmente reißen lassen und nach `warning` Sekunden abbrechen.
func _crack_and_break(indices: Array, warning: float) -> void:
	if indices.is_empty():
		return
	var token := _round_token
	var packed := PackedInt32Array(indices)
	_set_segments.rpc(packed, 1)
	await get_tree().create_timer(warning, false).timeout
	if _running and token == _round_token:
		_set_segments.rpc(packed, 2)


func _check_falls() -> void:
	if _finishing:
		return # Sieger steht fest – in der Zeitlupe fällt niemand mehr
	for w in herd.get_alive_walruses():
		# Auf Treibeis ist ein sprintendes Walross in der Luft
		if floe.falls_into_water(w.position, w.sprint_time > 0.0):
			_walrus_fell(w)


func _walrus_fell(w: Walrus) -> void:
	w.fall_into_water()
	var pusher := w.get_recent_pusher()
	if _gone.has(pusher) or not player_ids.has(pusher):
		pusher = 0
	Stats.record_fall(w.peer_id, pusher)
	print("[Eisscholle] %.1f s: %s fällt ins Wasser (geschubst von: %s)"
		% [elapsed, w.display_name, Network.player_name(pusher) if pusher else "niemand"])
	if pusher != 0:
		points_awarded.emit(pusher, int(get_setting("punkte_rausschubser", 1)), "Rausschubser")
	# Ausgeschieden → Geister-Möwe
	if not _gone.has(w.peer_id):
		gulls[w.peer_id] = {"pos": w.position, "cooldown": 2.0}
	# Zweiter Sturz kurz nach dem ersten → Doppel-Platsch. Danach zurücksetzen,
	# damit ein dritter Sturz nicht noch einmal ruft.
	if _last_fall_time >= 0.0 and elapsed - _last_fall_time <= DOUBLE_SPLASH_WINDOW:
		callout.emit("doppel_platsch")
		_last_fall_time = -1.0
	else:
		_last_fall_time = elapsed
	_check_round_over()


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
	# Kurze Zeitlupe des letzten Platschers
	_set_slowmo.rpc(true)
	await get_tree().create_timer(get_setting("zeitlupe_dauer", 1.5), true, false, true).timeout
	_set_slowmo.rpc(false)
	_running = false
	_halt_clock()
	herd.set_controls_enabled(false)
	if winner != 0:
		points_awarded.emit(winner, int(get_setting("punkte_rundensieg", 3)), "Rundensieg")
	round_finished.emit(winner)


# ---------------------------------------------------------------------------
# Geister-Möwen und Fische (Host)
# ---------------------------------------------------------------------------

func _update_gulls(delta: float) -> void:
	var limit := floe.extent() + GULL_MARGIN
	for id in gulls:
		var gull: Dictionary = gulls[id]
		var input := InputSync.get_input(id)
		gull["pos"] = (gull["pos"] + input["dir"] * GULL_SPEED * delta).limit_length(limit)
		gull["cooldown"] = maxf(gull["cooldown"] - delta, 0.0)
		if input["sprint"] and gull["cooldown"] <= 0.0:
			gull["cooldown"] = float(get_setting("moewe_fisch_cooldown", 10.0))
			var island := floe.island_at(gull["pos"])
			var local: Vector2 = gull["pos"] - floe.islands[island]["center"] if island >= 0 else gull["pos"]
			_spawn_fish.rpc(_next_fish_id, island, local, id)
			Stats.add(id, "fische")
			_next_fish_id += 1


func _update_fish(delta: float) -> void:
	var lifetime: float = get_setting("fisch_lebensdauer", 12.0)
	for id in fish.keys():
		var f: Dictionary = fish[id]
		f["age"] += delta
		if f["age"] < FISH_FALL_TIME:
			continue
		if f["age"] > lifetime or not floe.is_on_ice(f["pos"]):
			_remove_fish.rpc(id)
			continue
		for w in herd.get_alive_walruses():
			if w.position.distance_to(f["pos"]) < FISH_RADIUS + 22.0:
				w.slip(FISH_SLIP_TIME, f["owner"])
				_remove_fish.rpc(id)
				break


func _age_fish(delta: float) -> void:
	for f in fish.values():
		f["age"] += delta


## Host → Clients: Zeit und Möwen-Positionen (20× pro Sekunde).
func _send_state(delta: float) -> void:
	_send_timer -= delta
	if _send_timer > 0.0 or not Network.is_online():
		return
	_send_timer = STATE_SEND_INTERVAL
	var data := PackedFloat32Array()
	for id in gulls:
		data.append_array([player_ids.find(id), gulls[id]["pos"].x, gulls[id]["pos"].y, gulls[id]["cooldown"]])
	_mode_state.rpc(elapsed, data)


# ---------------------------------------------------------------------------
# RPCs
# ---------------------------------------------------------------------------

## Host → alle: Runde zurücksetzen. new_floe_id = Scholle der nächsten Runde
## („“ = die bisherige behalten, z. B. am Rundenende).
@rpc("authority", "reliable", "call_local")
func _reset_round(new_floe_id: String) -> void:
	if new_floe_id != "":
		floe_id = new_floe_id
	elapsed = 0.0
	_running = false
	_sudden_death = false
	# Am Rundenende („“) bleibt die Uhr stehen, bis die nächste Runde beginnt
	_clock_stopped = new_floe_id == ""
	gulls.clear()
	fish.clear()
	if herd:
		for w in herd.walruses.values():
			w.ice_velocity = Vector2.ZERO
			w.wind = Vector2.ZERO
			w.clear_powerups()
	if events:
		events.reset()
	if power_ups:
		power_ups.reset()
	Engine.time_scale = 1.0
	_build_floe()
	_fit_camera()
	if new_floe_id != "":
		print("[Eisscholle] Scholle: %s" % floe_id)
	$Moewen.queue_redraw()
	$Fische.queue_redraw()


@rpc("authority", "reliable", "call_local")
func _set_segments(indices: PackedInt32Array, state: int) -> void:
	for i in indices:
		floe.set_segment_state(i, state)
	Sfx.play("riss" if state == 1 else "bruch", -8.0 if state == 1 else -3.0)


@rpc("authority", "reliable", "call_local")
func _set_sudden_death() -> void:
	_sudden_death = true


@rpc("authority", "reliable", "call_local")
func _set_slowmo(enabled: bool) -> void:
	Engine.time_scale = 0.25 if enabled else 1.0


## Host → alle: Uhr am Rundenende anhalten. Danach verwerfen Clients
## verspätete Zeit-Pakete bis zur nächsten Runde.
@rpc("authority", "reliable", "call_local")
func _stop_clock(end_elapsed: float) -> void:
	elapsed = end_elapsed
	_running = false
	_clock_stopped = true
	floe.set_time(elapsed)


## Host → alle: Orca-Biss. Kreis um local (relativ zum Mittelpunkt der
## Insel) wird Wasser – der Kern bleibt Eis.
@rpc("authority", "reliable", "call_local")
func _bite(island: int, local: Vector2, radius: float) -> void:
	floe.add_bite(island, local, radius)
	Sfx.play("bruch", -3.0)
	print("[Eisscholle] Orca-Biss: Insel %d, %s" % [island, local.round()])


## island = Insel des Fisches (-1 = Wasser), local = Lage relativ zu ihrem
## Mittelpunkt (bei -1 die Weltposition).
@rpc("authority", "reliable", "call_local")
func _spawn_fish(id: int, island: int, local: Vector2, owner_id: int) -> void:
	if island < 0 or island >= floe.islands.size():
		island = -1
	fish[id] = {"pos": local, "age": 0.0, "owner": owner_id, "island": island, "local": local}
	_place_fish()
	Sfx.play("fisch")


@rpc("authority", "reliable", "call_local")
func _remove_fish(id: int) -> void:
	fish.erase(id)


@rpc("authority", "unreliable_ordered")
func _mode_state(new_elapsed: float, gull_data: PackedFloat32Array) -> void:
	if _clock_stopped:
		return # Paket kam nach dem Rundenende an
	elapsed = new_elapsed
	_running = true # ab jetzt zählt der Client die Zeit selbst weiter
	var seen := {}
	for i in range(0, gull_data.size() - 3, 4):
		var index := int(gull_data[i])
		if index < 0 or index >= player_ids.size():
			continue
		var id := player_ids[index]
		seen[id] = true
		var target := Vector2(gull_data[i + 1], gull_data[i + 2])
		if gulls.has(id):
			gulls[id]["target"] = target
			gulls[id]["cooldown"] = gull_data[i + 3]
		else:
			gulls[id] = {"pos": target, "target": target, "cooldown": gull_data[i + 3]}
	for id in gulls.keys():
		if not seen.has(id):
			gulls.erase(id)


func _process(delta: float) -> void:
	# Clients: Möwen sanft zur Zielposition gleiten lassen
	if not multiplayer.is_server():
		for gull in gulls.values():
			if gull.has("target"):
				gull["pos"] = gull["pos"].lerp(gull["target"], 1.0 - exp(-15.0 * delta))
	$Moewen.queue_redraw()
	$Fische.queue_redraw()
