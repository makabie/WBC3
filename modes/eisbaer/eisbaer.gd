extends GameMode
## Spielmodus „Herde gegen Eisbär“ – ein Team-Modus für 2–12 Spieler.
##
## Einer jagt als Eisbär, die anderen sammeln als Herde gemeinsam Fische und
## lassen sich nicht fangen. Der Bär wechselt jede Runde. Gespielt wird auf
## einem runden Eisfeld mit Schneewall und Eisblöcken als Deckung (SnowField).
##
##   0 s   Der Bär steht in der Mitte, die Walrosse auf einem Kreis; der Bär
##         darf erst nach baer_start Sekunden los
##   dann  Fangen heißt berühren (fang_abstand); wer gefangen ist, schaut zu
##
## Ende: Die Herde gewinnt, sobald sie fische_pro_walross × Walrosse Fische
## gesammelt hat – jedes Walross, das dann noch frei ist, bekommt den
## Rundensieg. Der Bär gewinnt, wenn alle gefangen sind oder die Zeit abläuft.
## Fische und Fangen bekommen Punkte; gewonnen wird über Rundensiege.
##
## Brüllen genug Walrosse in der Nähe des Bären binnen bruell_fenster (RoarPact),
## flieht er flucht_dauer Sekunden, fängt niemanden und ist danach baer_immun
## Sekunden unbeeindruckt. Die Druckwelle wirkt nur zwischen Walross und Bär.
## Wie immer rechnet nur der Host; Clients zeigen an (Rollen, Fische und
## Fänge zuverlässig als Ereignis, die Uhr 10× pro Sekunde).
## Alle Zahlen stehen in config/spielmodi.cfg im Abschnitt [eisbaer].

## So oft pro Sekunde geht die Zeit an die Clients
const STATE_SEND_INTERVAL := 0.1
## Kamera: so viel Rand um das Feld (Pixel)
const CAMERA_MARGIN := 50.0
## Bot-Walrosse weichen dem Bären unter dieser Entfernung aus (Pixel)
const BOT_FLEE_DISTANCE := 220.0
## Fluchtpunkt: so viele Kandidaten auf diesem Anteil des Feldradius
const FLEE_CANDIDATES := 24
const FLEE_RADIUS_FACTOR := 0.85

## Zustand des Bären: jagt, flieht, lässt sich nicht verjagen
enum BearState { HUNT, FLEE, IMMUNE }

## Sekunden seit Rundenbeginn (auf allen PCs)
var elapsed := 0.0
## Der Eisbär dieser Runde (0 = noch keiner)
var bear_id := 0
## Ziel: so viele Fische muss die Herde sammeln
var goal := 0
## Bisher gesammelte Fische
var collected := 0
## Walrosse (ohne Bär) beim Start der Runde
var total := 0
## Fisch-ID → Position (auf allen PCs)
var fish: Dictionary = {}
## Nummer der laufenden Runde (auf allen PCs)
var round_number := 0
## Die Runde ist entschieden (Uhr steht)
var finished := false
## Zustand des Bären und bis wann (elapsed) er gilt (auf allen PCs)
var bear_state: BearState = BearState.HUNT
var bear_state_until := 0.0
## Brüll-Anzeige (auf allen PCs): gültige Schreier und nötige Schreie
var roar_ids: Array[int] = []
var roar_needed := 0

var _pact := RoarPact.new()
## Host: Ziel der laufenden Flucht
var _flee_target := Vector2.ZERO
var _running := false
var _roles_pending := false
var _bear_released := false
var _last_one_called := false
var _send_timer := 0.0
var _next_fish_id := 1
## Host: Sekunden bis zum Ersatz für jeden eingesammelten Fisch
var _respawn: Array[float] = []
## Host: wer als Nächstes Bär wird (gemischt)
var _queue: Array[int] = []
var _last_bear := 0
## Host: wer schon einmal Bär war
var _was_bear: Dictionary = {}
## Host: Peer-IDs, die das Spiel verlassen haben
var _gone: Dictionary = {}
var _rng := RandomNumberGenerator.new()

@onready var field: SnowField = $Feld
@onready var camera: Camera2D = $Kamera


func setup_mode() -> void:
	herd = $Herde
	herd.splash_on_death = false # kein Wasser auf dem Eisfeld
	herd.bot_driver = _bot_driver
	herd.cry_effect = _on_cry_effect
	if multiplayer.is_server():
		herd.battle_cry_performed.connect(_on_battle_cry)
	field.build(player_ids.size(), float(get_setting("radius_basis", 340.0)),
		float(get_setting("radius_pro_spieler", 30.0)))
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()


## Kamera steht fest und zeigt das ganze Feld.
func _fit_camera() -> void:
	var view := get_viewport_rect().size
	var needed := 2.0 * (field.extent() + CAMERA_MARGIN)
	var z := minf(view.x, view.y) / needed
	camera.position = Vector2.ZERO
	camera.zoom = Vector2(z, z)


# ---------------------------------------------------------------------------
# Schnittstelle (Host)
# ---------------------------------------------------------------------------

func prepare_round(new_round_number: int) -> void:
	_running = false
	_bear_released = false
	_last_one_called = false
	_respawn.clear()
	_pact.clear()
	_calm_bear()
	_rng.randomize()
	var ids := _connected_ids()
	var bear := _next_bear(ids)
	_reset_round.rpc(new_round_number)
	var starts := {}
	var points := field.spawn_points(ids.size() - (1 if bear != 0 else 0))
	var slot := 0
	for id in ids:
		if id == bear:
			starts[id] = Vector2.ZERO
		else:
			starts[id] = points[slot]
			slot += 1
	herd.spawn_walruses(starts, Vector2.ZERO)
	herd.set_controls_enabled(false)
	herd.set_friction_factor(1.0)
	# Rollen erst jetzt: Die Walrosse müssen auf allen PCs schon da sein
	var count := maxi(ids.size() - 1, 0) if bear != 0 else 0
	var bear_walrus := herd.get_walrus(bear)
	if bear_walrus:
		bear_walrus.mass_factor = float(get_setting("baer_masse", 3.0))
		bear_walrus.acceleration = float(get_setting("baer_beschleunigung", 420.0))
		bear_walrus.max_speed = float(get_setting("baer_tempo", 290.0))
		bear_walrus.sprint_speed = float(get_setting("baer_sprint_tempo", 620.0))
		bear_walrus.sprint_cooldown = float(get_setting("baer_sprint_pause", 4.0))
	_set_roles.rpc(bear, count * int(get_setting("fische_pro_walross", 5)))
	for i in _fish_on_field(count):
		_place_fish()
	_send_roar_progress()


func begin_round() -> void:
	_running = true
	# Walrosse dürfen sofort los, der Bär erst nach baer_start Sekunden
	for w: Walrus in herd.get_alive_walruses():
		if w.peer_id != bear_id:
			w.controls_enabled = true
	# Der Bär ist schon weg oder kein Walross da: Runde sofort zu Ende
	_check_end()


func end_round() -> void:
	_running = false
	_pact.clear()
	_calm_bear()
	_reset_round.rpc(0)


func on_player_left(peer_id: int) -> void:
	_gone[peer_id] = true
	_queue.erase(peer_id)
	var w := herd.get_walrus(peer_id)
	if w == null or finished or bear_id == 0:
		return
	if peer_id == bear_id:
		if w.alive:
			w.knock_out()
	elif w.alive:
		# Ein freies Walross geht: ohne Fang-Punkt raus, sein Fischanteil entfällt
		w.knock_out()
		goal = maxi(goal - int(get_setting("fische_pro_walross", 5)), 0)
		_set_goal.rpc(goal)
	_pact.remove(peer_id)
	if _running and not _check_end():
		_check_roar()


func get_status_text() -> String:
	var remaining := maxf(float(get_setting("rundenzeit", 75.0)) - elapsed, 0.0)
	var t := ceili(remaining)
	var text := "Fische %d/%d  ·  Walrosse %d/%d  ·  %d:%02d" % [collected, goal,
		_free_count_local(), total, t / 60, t % 60]
	if Network.my_id() == bear_id and bear_id != 0:
		text = "Du bist der EISBÄR – fang alle!\n" + text
	if bear_id != 0 and not finished:
		match bear_state:
			BearState.FLEE:
				text += "\nBär flieht!"
			BearState.IMMUNE:
				text += "\nBär unbeeindruckt (%d s)" % ceili(maxf(bear_state_until - elapsed, 0.0))
			_:
				if roar_needed > 0:
					text += "\nZusammen brüllen: %d" % roar_needed
	return text


func get_stat_columns() -> Array:
	return [["Fänge", "faenge"], ["Fische", "eisfische"], ["Bär verjagt", "verjagt"]]


## Host: Das Match endet bei „alle“, sobald jeder verbundene Spieler einmal
## Bär war, sonst nach der gewählten Rundenzahl. Keine Siege-Grenze.
func is_match_over(_round_wins: Dictionary, rounds_played: int) -> bool:
	var rounds := str(get_setting("runden", "alle"))
	if rounds != "alle":
		return rounds_played >= int(rounds)
	for id in _connected_ids():
		if not _was_bear.has(id):
			return false
	return true


# ---------------------------------------------------------------------------
# Rollen (Host)
# ---------------------------------------------------------------------------

## Verbundene Spieler des Matches, sortiert.
func _connected_ids() -> Array[int]:
	var result: Array[int] = []
	for id in player_ids:
		if Network.players.has(id) and not _gone.has(id):
			result.append(id)
	return result


## Nächster Bär aus der gemischten Warteschlange; ist sie leer, wird neu
## gemischt – nie derselbe zweimal hintereinander.
func _next_bear(connected: Array[int]) -> int:
	_queue.assign(_queue.filter(func(id): return connected.has(id)))
	if _queue.is_empty():
		_queue.assign(connected)
		_shuffle(_queue)
		if _queue.size() > 1 and _queue[0] == _last_bear:
			_queue.append(_queue.pop_front())
	if _queue.is_empty():
		return 0
	_last_bear = _queue.pop_front()
	_was_bear[_last_bear] = true
	return _last_bear


func _shuffle(list: Array[int]) -> void:
	for i in range(list.size() - 1, 0, -1):
		var j := _rng.randi_range(0, i)
		var tmp := list[i]
		list[i] = list[j]
		list[j] = tmp


## Freie Walrosse (leben, nicht der Bär) – auf dem Host.
func _free_walruses() -> Array[Walrus]:
	var result: Array[Walrus] = []
	for w in herd.get_alive_walruses():
		if w.peer_id != bear_id:
			result.append(w)
	return result


func _free_count_local() -> int:
	return _free_walruses().size() if herd else 0


# ---------------------------------------------------------------------------
# Spiellogik (Host)
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		# Clients: Zeit weiterlaufen lassen (wird regelmäßig korrigiert)
		if _running and not finished:
			elapsed += delta
		return
	if _running and not finished:
		tick(delta)


## Host: ein Spiel-Tick (wird von _physics_process aufgerufen; Tests rufen
## ihn mit eigener Uhr auf). Reihenfolge: Uhr → Fangen → Fische → Ende prüfen.
func tick(delta: float) -> void:
	if finished:
		return
	elapsed += delta
	var bear := herd.get_walrus(bear_id)
	if bear and bear.alive and not _bear_released and elapsed >= float(get_setting("baer_start", 3.0)):
		_bear_released = true
		bear.controls_enabled = bear_state != BearState.FLEE
	_update_bear_state(bear)
	_update_catching(bear)
	_update_fish(delta)
	if not _check_end():
		_send_roar_progress() # Schreie verfallen nach bruell_fenster
	_send_state(delta)


## Fangen: Der Bär berührt ein freies Walross – nur wenn er steuern darf und
## nicht ausrutscht. Mehrere im selben Tick werden alle gefangen.
func _update_catching(bear: Walrus) -> void:
	if bear == null or not bear.alive or not bear.controls_enabled or bear.slip_time > 0.0:
		return
	var reach := float(get_setting("fang_abstand", 60.0))
	var caught := false
	for w in _free_walruses():
		if w.position.distance_to(bear.position) <= reach:
			_catch(bear, w)
			caught = true
	# Weniger freie Walrosse senken die Schwelle
	if caught:
		_check_roar()
	if not _last_one_called and total > 1 and _free_walruses().size() == 1:
		_last_one_called = true
		callout.emit("letztes_walross")


func _catch(bear: Walrus, victim: Walrus) -> void:
	victim.knock_out()
	_pact.remove(victim.peer_id)
	Stats.add(bear.peer_id, "faenge")
	points_awarded.emit(bear.peer_id, int(get_setting("punkte_fang", 2)), "Fang")
	_caught.rpc(victim.peer_id)


# ---------------------------------------------------------------------------
# Gemeinsam brüllen und Flucht (Host)
# ---------------------------------------------------------------------------

## Haken herd.cry_effect: Walrosse stoßen sich nicht gegenseitig weg – nur
## zwischen Walross und Bär wirkt die normale Druckwelle.
func _on_cry_effect(source: Walrus, target: Walrus, level: int, counter: float) -> void:
	if source.peer_id == bear_id or target.peer_id == bear_id:
		herd.push_by_cry(source, target, level, counter)


## Ein Schrei (sofort beim Auslösen, die Stufe enthält schon das Megafon).
## Gesammelt wird nur, solange der Bär jagt, und nur in seiner Nähe.
func _on_battle_cry(peer_id: int, level: int, _loudness: float) -> void:
	if not _running or finished or bear_state != BearState.HUNT or peer_id == bear_id:
		return
	var w := herd.get_walrus(peer_id)
	var bear := herd.get_walrus(bear_id)
	if w == null or not w.alive or bear == null or not bear.alive:
		return
	if w.position.distance_to(bear.position) > float(get_setting("bruell_reichweite", 420.0)):
		return
	_pact.add(peer_id, level, elapsed)
	_check_roar()


## Die Schreier, die gerade für die Schwelle zählen.
func _valid_roarers(free_count: int) -> Array[int]:
	return _pact.roarers(elapsed, float(get_setting("bruell_fenster", 1.0)),
		RoarPact.min_level(free_count))


## Schwelle prüfen (nach jedem Schrei, Fang und Weggang) und ggf. verjagen.
func _check_roar() -> void:
	if not _running or finished or bear_state != BearState.HUNT:
		return
	var bear := herd.get_walrus(bear_id)
	var free_count := _free_walruses().size()
	if bear == null or not bear.alive or free_count == 0:
		return
	var ids := _valid_roarers(free_count)
	if ids.size() >= RoarPact.needed(free_count):
		_start_flight(bear, ids, free_count)
	_send_roar_progress()


func _start_flight(bear: Walrus, ids: Array[int], free_count: int) -> void:
	_pact.clear()
	_flee_target = _pick_flee_target()
	var duration := float(get_setting("flucht_dauer_allein", 2.0) if free_count == 1
		else get_setting("flucht_dauer", 4.0))
	_bear_state.rpc(BearState.FLEE, elapsed + duration)
	_drive_flight(bear)
	for id in ids:
		Stats.add(id, "verjagt")
		points_awarded.emit(id, int(get_setting("punkte_verjagt", 1)), "Bär verjagt")
	announcement.emit("BÄR VERJAGT!", 2.0)


## Von den Kandidaten am Rand gewinnt der, der am weitesten vom nächsten
## freien Walross entfernt ist.
func _pick_flee_target() -> Vector2:
	var free := _free_walruses()
	var best := Vector2.ZERO
	var best_distance := -1.0
	for i in FLEE_CANDIDATES:
		var point := Vector2.from_angle(i * TAU / FLEE_CANDIDATES) * field.radius * FLEE_RADIUS_FACTOR
		var nearest := INF
		for w in free:
			nearest = minf(nearest, point.distance_to(w.position))
		if nearest > best_distance:
			best_distance = nearest
			best = point
	return best


## Richtung zum Fluchtpunkt (am Ziel wird sie kürzer), vor Blöcken seitlich.
func _flee_dir(bear: Walrus) -> Vector2:
	var to := _flee_target - bear.position
	if to.length() < 1.0:
		return Vector2.ZERO
	var dir := to.normalized()
	var ahead := bear.position + dir * 90.0
	var block := field.block_near(ahead, WalrusPainter.BODY_RADIUS)
	if block >= 0:
		var side := dir.orthogonal()
		if side.dot(bear.position - field.blocks[block]) < 0.0:
			side = -side
		dir = (dir + side * 1.2).normalized()
	return dir * minf(to.length() / 80.0, 1.0)


## Die Flucht läuft über den Wind: Er wirkt auch ohne Steuerung.
func _drive_flight(bear: Walrus) -> void:
	bear.controls_enabled = false # kein Fangen, kein Sprint, kein Brüllen
	bear.wind = _flee_dir(bear) * float(get_setting("flucht_tempo", 380.0))
	if bear.wind.length() > 1.0:
		bear.facing = bear.wind.angle()


func _update_bear_state(bear: Walrus) -> void:
	if bear == null or not bear.alive:
		return
	match bear_state:
		BearState.FLEE:
			if elapsed < bear_state_until:
				_drive_flight(bear)
			else:
				bear.wind = Vector2.ZERO
				bear.controls_enabled = _bear_released
				_bear_state.rpc(BearState.IMMUNE, elapsed + float(get_setting("baer_immun", 6.0)))
		BearState.IMMUNE:
			if elapsed >= bear_state_until:
				_bear_state.rpc(BearState.HUNT, 0.0)


## Rundenende, Aufräumen, neue Runde: kein Wind bleibt hängen.
func _calm_bear() -> void:
	var bear: Walrus = herd.get_walrus(bear_id) if bear_id != 0 else null
	if bear:
		bear.wind = Vector2.ZERO


## Brüll-Anzeige an alle, aber nur bei Änderungen.
func _send_roar_progress() -> void:
	var free_count := _free_walruses().size()
	var ids := _valid_roarers(free_count)
	var needed := RoarPact.needed(free_count) if bear_id != 0 and free_count > 0 else 0
	if ids == roar_ids and needed == roar_needed:
		return
	_roar_progress.rpc(ids, needed)


## Fische einsammeln (das nächste Walross gewinnt) und Ersatz nachlegen.
func _update_fish(delta: float) -> void:
	var reach := float(get_setting("fisch_abstand", 44.0))
	var free := _free_walruses()
	for id in fish.keys():
		var best: Walrus = null
		for w in free:
			var d := w.position.distance_to(fish[id])
			if d <= reach and (best == null or d < best.position.distance_to(fish[id])):
				best = w
		if best == null:
			continue
		collected += 1
		Stats.add(best.peer_id, "eisfische")
		points_awarded.emit(best.peer_id, int(get_setting("punkte_fisch", 1)), "Fisch")
		_take_fish.rpc(id, best.peer_id, collected)
		_respawn.append(float(get_setting("fisch_ersatz", 1.5)))
	for i in range(_respawn.size() - 1, -1, -1):
		_respawn[i] -= delta
		if _respawn[i] <= 0.0:
			_respawn.remove_at(i)
			_place_fish()


## Anzahl Fische, die gleichzeitig auf dem Feld liegen.
func _fish_on_field(walruses: int) -> int:
	return maxi(2, ceili(walruses * 0.75))


func _place_fish() -> void:
	var others := []
	for w: Walrus in herd.get_alive_walruses():
		if w.peer_id != bear_id:
			others.append(w.position)
	var bear := herd.get_walrus(bear_id)
	var pos := field.random_free_point(_rng, bear.position if bear else Vector2.ZERO, others)
	_spawn_fish.rpc(_next_fish_id, pos)
	_next_fish_id += 1


## Ende prüfen: kein Walross übrig (Bär), sonst Ziel erreicht (Herde), sonst
## Zeit um (Bär). Der Bär ist weg: kein Sieger. true = die Runde ist zu Ende.
func _check_end() -> bool:
	if finished or not _running:
		return finished
	if bear_id == 0 or _gone.has(bear_id) or herd.get_walrus(bear_id) == null:
		_finish([], "Der Eisbär ist geflohen!")
		return true
	var free := _free_walruses()
	if free.is_empty():
		_finish_bear()
	elif collected >= goal:
		_finish_herd(free)
	elif elapsed >= float(get_setting("rundenzeit", 75.0)):
		_finish_bear()
	else:
		return false
	return true


func _finish_bear() -> void:
	points_awarded.emit(bear_id, int(get_setting("punkte_baer_sieg", 3)), "Bär gewinnt")
	_finish([bear_id], "%s gewinnt als Eisbär!" % Extras.full_name(bear_id))


func _finish_herd(free: Array[Walrus]) -> void:
	var winners: Array[int] = []
	for w in free:
		winners.append(w.peer_id)
		points_awarded.emit(w.peer_id, int(get_setting("punkte_ueberleben", 2)), "Überlebt")
	var text := "Die Herde gewinnt! %s überleben." % (
		"1 Walross" if free.size() == 1 else "%d Walrosse" % free.size())
	_finish(winners, text)


func _finish(winners: Array[int], text: String) -> void:
	finished = true
	_pact.clear()
	_calm_bear()
	herd.set_controls_enabled(false)
	_finish_round.rpc(elapsed, text)
	team_round_finished.emit(winners, text)


## Host → Clients: Zeit (10× pro Sekunde).
func _send_state(delta: float) -> void:
	_send_timer -= delta
	if _send_timer > 0.0 or not Network.is_online():
		return
	_send_timer = STATE_SEND_INTERVAL
	_mode_state.rpc(elapsed)


# ---------------------------------------------------------------------------
# Bots (Host und --bot) – nur synchronisierte Daten
# ---------------------------------------------------------------------------

## Walross-Bots laufen zum nächsten Fisch und weichen unter 220 px vor dem
## Bären aus (mit Sprint), Bär-Bots jagen das nächste Walross. Beide weichen
## Eisblöcken seitlich aus und bleiben vom Wall weg.
func _bot_driver(w: Walrus) -> Dictionary:
	var bear: Walrus = herd.get_walrus(bear_id) if bear_id != 0 else null
	var dir := Vector2.ZERO
	var sprint := false
	if w.peer_id == bear_id:
		var best: Walrus = null
		for other in herd.get_alive_walruses():
			if other != w and (best == null
					or w.position.distance_to(other.position) < w.position.distance_to(best.position)):
				best = other
		if best:
			var to := best.position - w.position
			dir = to.normalized()
			sprint = to.length() < 260.0 and Vector2.from_angle(w.facing).dot(dir) > 0.9 and randf() < 0.1
	else:
		var best_pos := Vector2.INF
		for pos: Vector2 in fish.values():
			if best_pos == Vector2.INF or w.position.distance_to(pos) < w.position.distance_to(best_pos):
				best_pos = pos
		if best_pos != Vector2.INF:
			dir = (best_pos - w.position).normalized()
		if bear and bear.alive and bear.position.distance_to(w.position) < BOT_FLEE_DISTANCE:
			dir = (w.position - bear.position).normalized()
			sprint = bear.position.distance_to(w.position) < 140.0 and randf() < 0.1
	# Vom Wall weg, Blöcken seitlich ausweichen
	if w.position.length() > field.radius - 110.0:
		dir = (dir - w.position.normalized() * 1.5).normalized()
	var ahead := w.position + dir * 80.0
	var block := field.block_near(ahead, WalrusPainter.BODY_RADIUS)
	if block >= 0:
		dir = (dir + (ahead - field.blocks[block]).normalized() * 1.2).normalized()
	return {"dir": dir, "sprint": sprint, "tusk": false, "anchor": false}


# ---------------------------------------------------------------------------
# Rollen anwenden (alle PCs)
# ---------------------------------------------------------------------------

func _apply_roles() -> void:
	if herd == null or (bear_id != 0 and herd.get_walrus(bear_id) == null):
		return # Walrosse noch nicht da – im nächsten _process erneut
	_roles_pending = false
	total = maxi(herd.walruses.size() - (1 if bear_id != 0 else 0), 0)
	for w: Walrus in herd.walruses.values():
		w.painter = BearPainter.draw_bear if w.peer_id == bear_id else Callable()


func _process(_delta: float) -> void:
	if _roles_pending:
		_apply_roles()


# ---------------------------------------------------------------------------
# RPCs
# ---------------------------------------------------------------------------

## Host → alle: neue Runde (round_number > 0) oder aufräumen (0).
@rpc("authority", "reliable", "call_local")
func _reset_round(new_round_number: int) -> void:
	elapsed = 0.0
	_running = false
	finished = new_round_number == 0 # beim Aufräumen steht die Uhr bis zur nächsten Runde
	bear_id = 0
	goal = 0
	collected = 0
	total = 0
	fish.clear()
	bear_state = BearState.HUNT
	bear_state_until = 0.0
	roar_ids = []
	roar_needed = 0
	Engine.time_scale = 1.0
	if new_round_number > 0:
		round_number = new_round_number


## Host → alle: Bär und Ziel dieser Runde (nach dem Erzeugen der Walrosse).
@rpc("authority", "reliable", "call_local")
func _set_roles(new_bear_id: int, new_goal: int) -> void:
	bear_id = new_bear_id
	goal = new_goal
	collected = 0
	_roles_pending = true
	_apply_roles()
	print("[Eisbaer] Runde %d: Bär %s, Ziel %d Fische" % [round_number, Network.player_name(bear_id), goal])


@rpc("authority", "reliable", "call_local")
func _set_goal(new_goal: int) -> void:
	goal = new_goal


@rpc("authority", "reliable", "call_local")
func _spawn_fish(id: int, pos: Vector2) -> void:
	fish[id] = pos
	Sfx.play("fisch", -10.0)


@rpc("authority", "reliable", "call_local")
func _take_fish(id: int, taker_id: int, new_collected: int) -> void:
	var pos: Vector2 = fish.get(id, Vector2.ZERO)
	fish.erase(id)
	collected = new_collected
	Sfx.play("powerup", -8.0)
	RingEffect.spawn(self, pos, 34.0, Color(0.7, 0.9, 1.0), 0.3, 1, 3.0)
	print("[Eisbaer] Fisch: %s (%d/%d)" % [Network.player_name(taker_id), collected, goal])


## Host → alle: Der Bär hat ein Walross gefangen.
@rpc("authority", "reliable", "call_local")
func _caught(victim_id: int) -> void:
	Sfx.play("mampf")
	var w: Walrus = herd.get_walrus(victim_id) if herd else null
	if w:
		RingEffect.spawn(self, w.position, 60.0, Color(1, 0.3, 0.25), 0.6, 2, 5.0)
	print("[Eisbaer] Fang: %s" % Network.player_name(victim_id))


## Host → alle: Der Bär jagt, flieht oder ist unbeeindruckt (bis `until`).
@rpc("authority", "reliable", "call_local")
func _bear_state(state: BearState, until: float) -> void:
	bear_state = state
	bear_state_until = until
	match state:
		BearState.FLEE:
			Sfx.play("baer_flucht")
			print("[Eisbaer] verjagt: Runde %d" % round_number)
		BearState.IMMUNE:
			print("[Eisbaer] Bär unbeeindruckt: Runde %d" % round_number)
		BearState.HUNT:
			print("[Eisbaer] Bär jagt wieder: Runde %d" % round_number)


## Host → alle: Wer hat gerade gebrüllt, und wie viele Schreie sind nötig?
@rpc("authority", "reliable", "call_local")
func _roar_progress(ids: Array[int], needed: int) -> void:
	roar_ids = ids
	roar_needed = needed


## Host → alle: Runde vorbei, Uhr anhalten.
@rpc("authority", "reliable", "call_local")
func _finish_round(end_elapsed: float, text: String) -> void:
	elapsed = end_elapsed
	_running = false
	finished = true
	print("[Eisbaer] Ende Runde %d: %s" % [round_number, text])


@rpc("authority", "unreliable_ordered")
func _mode_state(new_elapsed: float) -> void:
	if finished:
		return # Paket kam nach dem Rundenende an
	elapsed = new_elapsed
	_running = true # ab jetzt zählt der Client die Zeit selbst weiter
