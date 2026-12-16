extends GameMode
## Spielmodus „Bauchrutsch-Rennen“ – Walross-Kart für 2–12 Walrosse.
##
## Auf dem Bauch um die Wette über eine geschlossene Eisstrecke (Gletscherring,
## Robbenbucht oder Eisbergpass, Schneewände). Ein Rennen ist eine Match-Runde: Standard 3 Umläufe, Punkte
## für die ersten vier Plätze (5, 3, 2, 1). Nach dem ersten Zieleinlauf bleibt
## ein Nachlauf, spätestens nach dem Zeitlimit ist Schluss.
##
## Der Host misst für jedes Walross den Weg entlang der Mittellinie
## (race_track.gd) und wertet ihn aus (race_progress.gd): Umlauf, Platz, Ziel.
## Clients zeigen nur an: Strecke aus Daten, Kamera am eigenen Walross,
## Minikarte, Statustext. Wer im Ziel ist, steht auf der Zielscholle neben der
## Startgeraden und schaut zu (die Kamera folgt dem Besten, der noch fährt).
## Hindernisse (Lobby-Häkchen „Hindernisse“): Eisberge prallen ab, hinter
## offenen Kanten und in Wasserlöchern liegt Wasser – wer hineinfällt, kommt nach
## 1,5 s auf der Mittellinie zurück (Walrus.revive). Blankeis ist rutschig,
## Fischschwärme pendeln quer über die Bahn und lassen ausrutschen.
## Alle Zahlen stehen in config/spielmodi.cfg im Abschnitt [rennen].

## So oft pro Sekunde gehen Zeit und Wege an die Clients
const STATE_SEND_INTERVAL := 0.1
## Kamera: Bildhöhe in Weltpixeln, Vorausblick (Sekunden · Tempo, höchstens)
const CAMERA_HEIGHT := 900.0
const LOOKAHEAD_TIME := 0.35
const LOOKAHEAD_MAX := 180.0
## Sicherheitsnetz: so weit über den Rand hinaus (Pixel) wird zurückgesetzt
const SAFETY_MARGIN := 30.0
## Bots steuern auf diesen Punkt voraus (Pixel)
const BOT_AHEAD := 220.0
## Schrei-Bremse: Luftlinie darf so viel über der Reichweite liegen (Pixel)
const CRY_SLACK := 26.0
## Wie lange man im Wasser bleibt, bevor man zurückkommt (Sekunden), und wie
## weit hinter der Sturzstelle das Walross wieder aufsetzt (Pixel)
const REVIVE_DELAY := 1.5
const REVIVE_BACK := 100.0
## Schritt beim Zurückgehen, bis ein sicherer Platz gefunden ist (Pixel)
const REVIVE_STEP := 40.0
## Bots schauen so weit auf Eisberge und Löcher voraus (Pixel)
const BOT_HAZARD_AHEAD := 450.0
## „Falsche Richtung!“ ab diesem Tempo rückwärts (px/s)
const WRONG_WAY_SPEED := 90.0

## Sekunden seit Rennstart
var elapsed := 0.0
## Nummer der laufenden Runde (auf allen PCs)
var round_number := 0
## Rennstand (auf allen PCs; Clients bekommen ihn vom Host)
var progress := RaceProgress.new()

## Host: Schrei-Treffer dieses Ticks (Peer-ID → { level, duration, factor }),
## werden im nächsten Tick angewendet – der stärkste gewinnt
var _cry_hits: Dictionary = {}
## Host: Peer-ID → Rennzeit, bis zu der keine neue Bremsung wirkt
var _brake_immune: Dictionary = {}
## Host: Peer-ID → Rennzeit, zu der das Walross aus dem Wasser zurückkommt,
## und Weg der Sturzstelle
var _revive_at: Dictionary = {}
var _fall_s: Dictionary = {}
## Host: Peer-ID → Rennzeit des letzten Fisch-Ausrutschers
var _fish_hit: Dictionary = {}
## Fahrwert „reibung“ (auf Blankeis kleiner)
var _base_friction := 0.6

var _running := false
var _finishing := false
var _send_timer := 0.0
## Peer-IDs, die das Spiel verlassen haben
var _gone: Dictionary = {}
## Client: Uhr am Rennende angehalten – späte Pakete verwerfen
var _clock_stopped := false
## Host: Zeitpunkt des ersten Zieleinlaufs (-1 = noch keiner)
var _first_finish := -1.0
var _last_lap_called := false
## Host: Reihenfolge des letzten Rennens (Platz 1 zuerst)
var _last_order: Array[int] = []
## Bots: Peer-ID → letzter Weg (Suchhinweis)
var _bot_hint: Dictionary = {}
var _camera_ready := false

@onready var track: RaceTrack = $Strecke
@onready var camera: Camera2D = $Kamera
@onready var minimap: Minimap = $Karte/Minikarte


func setup_mode() -> void:
	herd = $Herde
	herd.bot_driver = _bot_drive
	herd.cry_radius = _float_list("schrei_reichweite", [220.0, 320.0, 450.0])
	herd.cry_effect = _on_cry_effect
	_apply_track(RaceTracks.resolve(str(get_setting("strecke", RaceTracks.GLETSCHERRING)), 0))
	if multiplayer.is_server():
		track.build_walls()
	minimap.mode = self
	camera.zoom = Vector2.ONE * get_viewport_rect().size.y / CAMERA_HEIGHT
	get_viewport().size_changed.connect(_fit_camera)
	_fit_camera()
	camera.position = track.point_at(0.0)
	progress.setup(track.length, laps(), {})


## Sind die Hindernisse an? (Lobby-Häkchen)
func hazards_on() -> bool:
	return get_setting("hindernisse", true) != false


## Strecke bauen (alle PCs). false, wenn sie schon steht.
func _apply_track(track_id: String) -> bool:
	var wanted := hazards_on()
	if track.track_id == track_id and track.hazards.enabled == wanted and track.length > 0.0:
		return false
	track.build(RaceTracks.get_def(track_id), wanted)
	minimap.queue_redraw()
	return true


func _fit_camera() -> void:
	var z := get_viewport_rect().size.y / CAMERA_HEIGHT
	camera.zoom = Vector2(z, z)


## Anzahl der Umläufe (Lobby-Option, kommt als Text).
func laps() -> int:
	return maxi(int(str(get_setting("umlaeufe", "3"))), 1)


# ---------------------------------------------------------------------------
# Schnittstelle (Host)
# ---------------------------------------------------------------------------

func prepare_round(new_round_number: int) -> void:
	_running = false
	_finishing = false
	_cry_hits.clear()
	_brake_immune.clear()
	_revive_at.clear()
	_fall_s.clear()
	_fish_hit.clear()
	_first_finish = -1.0
	_last_lap_called = false
	elapsed = 0.0
	var ids: Array[int] = []
	for id in player_ids:
		if Network.players.has(id) and not _gone.has(id):
			ids.append(id)
	# Startplätze: im ersten Rennen ausgelost, danach umgekehrte Reihenfolge
	# des letzten Rennens (der Letzte steht vorn)
	var order: Array[int] = []
	if _last_order.is_empty():
		order = ids.duplicate()
		order.shuffle()
	else:
		for id in _last_order:
			if ids.has(id):
				order.push_front(id)
		for id in ids:
			if not order.has(id):
				order.append(id)
	# Strecke: die Lobby-Wahl, „Zufall“ lost der Host je Rennen aus
	var track_id := RaceTracks.resolve(str(get_setting("strecke", RaceTracks.GLETSCHERRING)), randi())
	if _apply_track(track_id):
		track.build_walls()
	var grid := track.grid_positions(order.size())
	var starts := {}
	var start_s := {}
	for i in order.size():
		starts[order[i]] = grid[i]
		start_s[order[i]] = track.project(grid[i], -1.0)["s"]
	progress.setup(track.length, laps(), start_s)
	_reset_round.rpc(new_round_number, laps(), track_id)
	herd.spawn_walruses(starts, track.point_at(0.0) + track.tangent_at(0.0) * 100000.0)
	_base_friction = float(get_setting("reibung", 0.6))
	for w: Walrus in herd.walruses.values():
		w.acceleration = float(get_setting("beschleunigung", 640.0))
		w.max_speed = float(get_setting("tempo", 320.0))
		w.friction_factor = _base_friction
		w.sprint_hit_push = float(get_setting("sprint_stoss", 300.0))
		# Im Sprint sind es gut 11 px je Tick – nicht durch die Wand tunneln
		w.continuous_cd = RigidBody2D.CCD_MODE_CAST_RAY
		# Brüllen bremst die anderen, nicht den Schreier selbst
		w.roar_slows = false
		w.cry_cooldown = float(get_setting("schrei_abklingzeit", 6.0))
	herd.set_controls_enabled(false)


func begin_round() -> void:
	_revive_at.clear()
	herd.set_controls_enabled(true)
	_running = true


func end_round() -> void:
	_running = false
	_cry_hits.clear()
	_revive_at.clear()
	_reset_round.rpc(0, laps(), track.track_id)


func on_player_left(peer_id: int) -> void:
	_gone[peer_id] = true
	_revive_at.erase(peer_id)
	progress.remove(peer_id)
	var w := herd.get_walrus(peer_id)
	if w and w.alive:
		w.fall_into_water()
	if _running:
		_check_end()


func get_status_text() -> String:
	var me := Network.my_id()
	var t := int(elapsed)
	var clock := "%d:%02d" % [t / 60, t % 60]
	if not progress.has_racer(me):
		var leader := progress.leader_driving()
		return "Zuschauer · Umlauf %d/%d · %s" % [progress.lap(leader), progress.laps, clock]
	if progress.has_racer(me) and not progress.is_finished(me) and not is_alive(me):
		return "Platsch! Du kommst gleich zurück · Umlauf %d/%d · %s" % [progress.lap(me), progress.laps, clock]
	if progress.finish_place(me) > 0:
		return "Im Ziel: Platz %d/%d · %s" % [progress.finish_place(me), progress.count(),
			"%d:%02d" % [int(progress.finish_time(me)) / 60, int(progress.finish_time(me)) % 60]]
	var text := "Platz %d/%d · Umlauf %d/%d · %s" % [progress.rank_of(me), progress.count(),
		progress.lap(me), progress.laps, clock]
	if is_wrong_way(me):
		text += "\nFalsche Richtung!"
	return text


func get_stat_columns() -> Array:
	return [["Rennsiege", "rennsiege"], ["Zieleinläufe", "zieleinlaeufe"]]


func is_alive(id: int) -> bool:
	var w: Walrus = herd.get_walrus(id) if herd else null
	return w != null and w.alive


## Fährt dieses Walross deutlich gegen die Fahrtrichtung?
func is_wrong_way(id: int) -> bool:
	var w: Walrus = herd.get_walrus(id) if herd else null
	if w == null or not w.alive or progress.is_finished(id):
		return false
	var tangent := track.tangent_at(progress.last_s(id))
	return w.velocity_estimate.dot(tangent) < -WRONG_WAY_SPEED


# ---------------------------------------------------------------------------
# Spiellogik (Host)
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if not multiplayer.is_server():
		# Clients: Zeit weiterlaufen lassen (wird regelmäßig korrigiert)
		if _running:
			elapsed += delta
		return
	if _running:
		tick(delta)


## Host: ein Spiel-Tick (wird von _physics_process aufgerufen; Tests rufen
## ihn mit eigener Uhr auf).
func tick(delta: float) -> void:
	elapsed += delta
	_apply_cry_hits()
	_process_revives()
	var hazards := track.hazards
	for id in progress.ids():
		var w := herd.get_walrus(id)
		# Wer im Wasser liegt, hat keinen Weg: er friert ein
		if w == null or not w.alive or progress.is_finished(id):
			continue
		var hit := track.project(w.position, progress.last_s(id))
		var s: float = hit["s"]
		var lateral: float = hit["lateral"]
		if hazards.enabled:
			progress.update(id, s)
			if hazards.in_hole(w.position) or hazards.drops_off(s, lateral) \
					or absf(lateral) > track.width / 2.0 + SAFETY_MARGIN:
				# Loch, offene Kante oder durch die Wand getunnelt: ab ins Wasser
				_walrus_fell(w, s)
				continue
			w.friction_factor = RaceHazards.ICE_FRICTION if hazards.is_icy(s) else _base_friction
			_check_fish(w)
			continue
		if absf(lateral) > track.width / 2.0 + SAFETY_MARGIN:
			# Sicherheitsnetz: durch die Wand getunnelt → zurück auf die Linie
			w.place_at(track.point_at(s), track.tangent_at(s).angle())
		progress.update(id, s)
	for id in progress.end_tick(elapsed):
		_on_finished(id)
	_check_last_lap()
	_check_end()
	_send_state(delta)


## Host: Fischschwarm unter dem Walross? Dann rutscht es aus – je Walross
## höchstens alle FISH_PAUSE Sekunden.
func _check_fish(w: Walrus) -> void:
	if elapsed - _fish_hit.get(w.peer_id, -100.0) < RaceHazards.FISH_PAUSE:
		return
	if track.hazards.touches_fish(w.position, elapsed):
		_fish_hit[w.peer_id] = elapsed
		w.slip(RaceHazards.FISH_SLIP)
		print("[Rennen] %.1f s: %s rutscht auf einem Fisch aus" % [elapsed, w.display_name])


## Host: Das Walross ist ins Wasser gefallen (Loch, offene Kante, Sicherheitsnetz).
## Der letzte Schubser zählt für die Statistik (gegangene Spieler als 0), es
## gibt keine Punkte. Nach REVIVE_DELAY kommt es auf der Strecke zurück.
func _walrus_fell(w: Walrus, s: float) -> void:
	w.fall_into_water()
	var pusher := w.get_recent_pusher()
	if _gone.has(pusher) or not player_ids.has(pusher):
		pusher = 0
	Stats.record_fall(w.peer_id, pusher)
	print("[Rennen] %.1f s: %s fällt ins Wasser (geschubst von: %s)"
		% [elapsed, w.display_name, Network.player_name(pusher) if pusher else "niemand"])
	if not _gone.has(w.peer_id):
		_revive_at[w.peer_id] = elapsed + REVIVE_DELAY
		_fall_s[w.peer_id] = s


## Host: Wer lange genug im Wasser lag, kommt auf der Mittellinie zurück.
func _process_revives() -> void:
	for id in _revive_at.keys():
		if _revive_at[id] > elapsed:
			continue
		_revive_at.erase(id)
		var w := herd.get_walrus(id)
		if w == null or w.alive or _gone.has(id) or not progress.has_racer(id) or progress.is_finished(id):
			continue
		var s := _revive_spot(_fall_s.get(id, progress.last_s(id)))
		w.revive(track.point_at(s), track.tangent_at(s).angle())
		w.controls_enabled = _running
		progress.update(id, s)
		print("[Rennen] %.1f s: %s ist zurück auf der Strecke" % [elapsed, w.display_name])


## Weg s, an dem ein Walross nach dem Sturz bei fall_s wieder aufsetzt: 100 px
## dahinter, und weiter zurück, bis 60 px um den Platz keine Gefahr liegt.
func _revive_spot(fall_s: float) -> float:
	var s := fall_s - REVIVE_BACK
	var limit := track.length / 2.0
	var walked := 0.0
	while not track.hazards.is_safe(s) and walked < limit:
		s -= REVIVE_STEP
		walked += REVIVE_STEP
	return fposmod(s, track.length)


## Wert je Stufe aus der Config (Liste), sonst der Standard.
func _float_list(key: String, default: Array[float]) -> Array[float]:
	var result: Array[float] = []
	var raw: Variant = get_setting(key, default)
	if raw is Array:
		for v in raw:
			result.append(float(v))
	if result.size() < 3:
		return default.duplicate()
	return result


## Wert für Stufe `level` (1–3) aus der Config-Liste `key`.
func _cry_value(key: String, level: int, default: Array[float]) -> float:
	var list := _float_list(key, default)
	return list[clampi(level, 1, list.size()) - 1]


## Host (Haken herd.cry_effect): Wen trifft dieser Schrei? Wer noch fährt und
## im Kreis gerechnet 0 bis Reichweite VOR dem Schreier liegt (auch
## Überrundete) und höchstens Reichweite + CRY_SLACK Luftlinie entfernt ist.
## Der Treffer wird gesammelt und im nächsten Tick angewendet.
func _on_cry_effect(source: Walrus, target: Walrus, level: int, counter: float) -> void:
	if not progress.has_racer(source.peer_id) or not progress.has_racer(target.peer_id):
		return
	if progress.is_finished(target.peer_id) or not target.alive:
		return
	var radius: float = herd.cry_radius[clampi(level, 1, herd.cry_radius.size()) - 1]
	var ahead := fposmod(progress.dist(target.peer_id) - progress.dist(source.peer_id), progress.length)
	if ahead > radius or source.position.distance_to(target.position) > radius + CRY_SLACK:
		return
	var factor := _cry_value("schrei_faktor", level, [0.7, 0.55, 0.4])
	var duration := _cry_value("schrei_dauer", level, [0.8, 1.4, 2.0]) * counter
	var old: Dictionary = _cry_hits.get(target.peer_id, {})
	# Der stärkste Schrei zählt: kleinerer Faktor, bei Gleichstand längere Dauer
	if old.is_empty() or factor < old["factor"] or (is_equal_approx(factor, old["factor"]) and duration > old["duration"]):
		_cry_hits[target.peer_id] = {"duration": duration, "factor": factor}


## Host: gesammelte Schrei-Treffer anwenden; danach ist das Walross immun.
func _apply_cry_hits() -> void:
	if _cry_hits.is_empty():
		return
	var immune := float(get_setting("schrei_immun", 2.5))
	for id in _cry_hits:
		var w := herd.get_walrus(id)
		if w == null or not w.alive or progress.is_finished(id):
			continue
		if _brake_immune.get(id, -1.0) > elapsed:
			continue
		var hit: Dictionary = _cry_hits[id]
		w.brake(hit["duration"], hit["factor"])
		_brake_immune[id] = elapsed + hit["duration"] + immune
	_cry_hits.clear()


## Host: ein Walross hat das Ziel erreicht.
func _on_finished(id: int) -> void:
	var place := progress.finish_place(id)
	if _first_finish < 0.0:
		_first_finish = elapsed
	var table: Array = get_setting("punkte_plaetze", [5, 3, 2, 1])
	if place <= table.size() and int(table[place - 1]) > 0:
		points_awarded.emit(id, int(table[place - 1]), "Platz %d" % place)
	Stats.add(id, "zieleinlaeufe")
	_revive_at.erase(id)
	var w := herd.get_walrus(id)
	if w:
		w.controls_enabled = false
		var spots := track.parking_positions(maxi(progress.count(), place))
		w.place_at(spots[place - 1], track.tangent_at(0.0).angle())
	_finished.rpc(id, place, elapsed)


## „Letzter Umlauf!“ – einmal je Rennen, sobald der Erste ihn beginnt.
func _check_last_lap() -> void:
	if _last_lap_called or progress.laps < 2:
		return
	var leader := progress.leader_driving()
	if leader != 0 and progress.lap(leader) >= progress.laps:
		_last_lap_called = true
		announcement.emit("Letzter Umlauf!", 1.5)


## Host: Rennen vorbei? (alle im Ziel, Nachlauf oder Zeitlimit abgelaufen)
func _check_end() -> void:
	if _finishing or not _running:
		return
	var after_first := _first_finish >= 0.0 \
		and elapsed - _first_finish >= float(get_setting("nachlauf", 25.0))
	if progress.all_finished() or after_first or elapsed >= float(get_setting("zeitlimit", 180.0)):
		_end_race()


func _end_race() -> void:
	_finishing = true
	_running = false
	_revive_at.clear()
	var order := progress.ranking()
	var winner := 0
	if progress.any_finished():
		winner = order[0]
	elif not order.is_empty():
		# Niemand im Ziel: Der Führende gewinnt und bekommt die Punkte für Platz 1
		winner = order[0]
		var table: Array = get_setting("punkte_plaetze", [5, 3, 2, 1])
		if not table.is_empty() and int(table[0]) > 0:
			points_awarded.emit(winner, int(table[0]), "Führender")
	_last_order = order
	if winner != 0:
		Stats.add(winner, "rennsiege")
	_stop_clock.rpc(elapsed)
	herd.set_controls_enabled(false)
	round_finished.emit(winner)


## Host → Clients: Zeit und Wege (10× pro Sekunde, unzuverlässig).
func _send_state(delta: float) -> void:
	_send_timer -= delta
	if _send_timer > 0.0 or not Network.is_online():
		return
	_send_timer = STATE_SEND_INTERVAL
	var data := PackedFloat32Array()
	for id in progress.ids():
		data.append(player_ids.find(id))
		data.append(progress.dist(id))
	_race_state.rpc(elapsed, data)


# ---------------------------------------------------------------------------
# Kamera (alle PCs)
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	track.clock = elapsed
	if herd == null:
		return
	var target := _camera_target()
	if target == null:
		return
	var ahead := (target.velocity_estimate * LOOKAHEAD_TIME).limit_length(LOOKAHEAD_MAX)
	var wanted := target.position + ahead
	if not _camera_ready:
		_camera_ready = true
		camera.position = wanted
	else:
		camera.position = camera.position.lerp(wanted, 1.0 - exp(-6.0 * delta))


## Wem folgt die Kamera? Dem eigenen Walross – im Ziel (oder als Zuschauer)
## dem Besten, der noch fährt.
func _camera_target() -> Walrus:
	var me := Network.my_id()
	var mine: Walrus = herd.get_walrus(me)
	if mine and not progress.is_finished(me) and (mine.alive or progress.has_racer(me)):
		return mine
	var leader := progress.leader_driving()
	var w: Walrus = herd.get_walrus(leader) if leader != 0 else null
	return w if w else mine


# ---------------------------------------------------------------------------
# Bots (Host und --bot)
# ---------------------------------------------------------------------------

## Bot-Eingabe: auf den Mittellinien-Punkt voraus zusteuern (mit kleinem
## seitlichem Versatz je Spieler), auf Geraden ab und zu sprinten. Braucht nur
## Strecke und Walross-Ort – deshalb geht es auch für --bot auf Clients.
func _bot_drive(w: Walrus) -> Dictionary:
	var hit := track.project(w.position, _bot_hint.get(w.peer_id, -1.0))
	var s: float = hit["s"]
	_bot_hint[w.peer_id] = s
	var offset := (float(posmod(w.peer_id, 5)) - 2.0) * 25.0
	# Vor Eisberg oder Loch: durch die breitere Lücke
	var steer := track.hazards.steer_lateral(s, BOT_HAZARD_AHEAD, offset)
	var aim_s := s + BOT_AHEAD
	var aim := track.pos_at(aim_s, steer)
	var dir := (aim - w.position).normalized()
	var straight := track.tangent_at(s).dot(track.tangent_at(s + 300.0)) > 0.97
	var aligned := Vector2.from_angle(w.facing).dot(dir) > 0.9
	var clear := not track.hazards.obstacle_ahead(s, BOT_HAZARD_AHEAD)
	return {"dir": dir, "sprint": straight and aligned and clear and randf() < 0.01,
		"tusk": false, "anchor": false}


# ---------------------------------------------------------------------------
# RPCs
# ---------------------------------------------------------------------------

## Host → alle: neues Rennen (new_round_number > 0) oder aufräumen (0).
@rpc("authority", "reliable", "call_local")
func _reset_round(new_round_number: int, lap_count: int, track_id: String) -> void:
	_apply_track(track_id)
	elapsed = 0.0
	_running = false
	# Beim Aufräumen bleibt die Uhr stehen, bis das nächste Rennen beginnt
	_clock_stopped = new_round_number == 0
	_bot_hint.clear()
	_camera_ready = false
	Engine.time_scale = 1.0
	if new_round_number > 0:
		round_number = new_round_number
		if not multiplayer.is_server():
			var starts := {}
			for id in player_ids:
				if Network.players.has(id):
					starts[id] = 0.0
			progress.setup(track.length, lap_count, starts)
		print("[Rennen] Runde %d: %d Walrosse, %d Umläufe, Strecke %s%s" % [round_number, progress.count(),
			lap_count, track.track_id, "" if hazards_on() else " (ohne Hindernisse)"])


## Host → alle: ein Walross ist im Ziel.
@rpc("authority", "reliable", "call_local")
func _finished(peer_id: int, place: int, time: float) -> void:
	if not multiplayer.is_server():
		progress.apply_finish(peer_id, place, time)
	Sfx.play("rundensieg" if place == 1 else "los", -6.0)
	print("[Rennen] Runde %d: %s im Ziel, Platz %d nach %.1f s" % [round_number,
		Network.player_name(peer_id), place, time])


## Host → alle: Rennen vorbei, Uhr anhalten.
@rpc("authority", "reliable", "call_local")
func _stop_clock(end_elapsed: float) -> void:
	elapsed = end_elapsed
	_running = false
	_clock_stopped = true
	print("[Rennen] Runde %d vorbei nach %.1f s" % [round_number, end_elapsed])


@rpc("authority", "unreliable_ordered")
func _race_state(new_elapsed: float, data: PackedFloat32Array) -> void:
	if _clock_stopped:
		return # Paket kam nach dem Rennende an
	elapsed = new_elapsed
	_running = true # ab jetzt zählt der Client die Zeit selbst weiter
	for i in range(0, data.size() - 1, 2):
		var index := int(data[i])
		if index >= 0 and index < player_ids.size():
			progress.apply_remote(player_ids[index], data[i + 1])
