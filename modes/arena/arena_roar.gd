class_name ArenaRoar
extends Node
## Brüll-Super der Battle-Cry-Arena (Knoten „Bruellen“).
##
## Taste E halten oder ins Mikrofon brüllen lädt einen Super auf. Das Tempo
## ist Brüllstärke × Zeit (InputSync „roar“: Taste 0,7, Mikrofon 0,4 … 1,0):
## Bei Urschrei-Lautstärke ist die Ladung nach super_ladezeit Sekunden voll,
## per Taste nach gut 3,5 s, beim leisen Grunzen nach rund 6 s.
##
## Wer lädt, steht still (roar_time des Walrosses), kann nicht schießen und
## nimmt super_verwundbar-fachen Schaden. Loslassen oder Verstummen (länger
## als super_luftholen – kurzes Luftholen unterbricht nicht) löst aus:
##   unter Stufe 1   verpufft, super_pause_abbruch Sekunden Pause
##   Stufe 1–3       Schallwelle um das Walross (geht durch Wände, löscht
##                   gegnerische Schüsse im Radius), dann super_pause
## Ausrutschen bricht das Laden ab (Ladung weg, kurze Pause). Nach einer
## Pause zählt erst neues Brüllen: Wer durchgehend weiterbrüllt, lädt nicht
## sofort wieder.
##
## Host: tick() rechnet, Clients bekommen die Ladung mit dem Zustandspaket
## der Arena (set_charges) und zeigen sie an.

## Walross-Körper (wie in walrus.tscn) – zählt beim Radius der Welle mit
const WALRUS_RADIUS := 26.0
## Solange lädt, wird roar_time immer wieder hierauf gesetzt
const HOLD_FREEZE := 0.1
## Farben der Stufen (Grunzen, Brüllen, Urschrei)
const LEVEL_COLORS: Array[Color] = [Color(1, 1, 1, 0.8), Color(1, 0.85, 0.3, 0.9), Color(1, 0.3, 0.2, 1)]

## Die Arena (Einstellungen, Herde, Schaden, Waffen) – setzt arena.gd.
var arena: Node = null
## Peer-ID → Ladung 0..1 (auf allen PCs; > 0 = lädt gerade)
var charges: Dictionary = {}

## Host: Peer-ID → { "quiet": s, "may_start": bool, "peak_db": float }
var _state: Dictionary = {}


## Ladung eines Walrosses (0 = lädt nicht).
func get_charge(peer_id: int) -> float:
	return charges.get(peer_id, 0.0)


func is_charging(peer_id: int) -> bool:
	return get_charge(peer_id) > 0.0


## Ab welcher Ladung gilt Stufe level (1..3)?
func level_threshold(level: int) -> float:
	match level:
		1:
			return float(arena.get_setting("super_stufe1_ab", 0.35))
		2:
			return float(arena.get_setting("super_stufe2_ab", 0.7))
	return 1.0


## Welche Stufe ergibt diese Ladung? 0 = verpufft.
func level_for(charge: float) -> int:
	for level in [3, 2, 1]:
		if charge >= level_threshold(level) - 0.0001:
			return level
	return 0


func radius(level: int) -> float:
	return float(arena.get_setting("super_radius_%d" % level, [180.0, 280.0, 420.0][level - 1]))


func damage(level: int) -> float:
	return float(arena.get_setting("super_schaden_%d" % level, [20.0, 40.0, 65.0][level - 1]))


func push(level: int) -> float:
	return float(arena.get_setting("super_stoss_%d" % level, [300.0, 480.0, 700.0][level - 1]))


## Alles weg (neue Runde, aufräumen).
func reset() -> void:
	charges.clear()
	_state.clear()


# ---------------------------------------------------------------------------
# Host
# ---------------------------------------------------------------------------

## Host: einmal pro Tick, für jedes Walross.
func tick(delta: float) -> void:
	var load_time := maxf(float(arena.get_setting("super_ladezeit", 2.5)), 0.01)
	var gap := float(arena.get_setting("super_luftholen", 0.25))
	for w: Walrus in arena.herd.walruses.values():
		var id := w.peer_id
		var st: Dictionary = _state.get(id, {"quiet": 0.0, "may_start": true, "peak_db": 0.0})
		_state[id] = st
		var charge := get_charge(id)
		if not w.alive or not w.controls_enabled:
			_set_charge(id, 0.0) # ausgeschieden oder Runde vorbei: still abbrechen
			continue
		if charge > 0.0 and w.slip_time > 0.0:
			_abort(w) # Ausrutschen bricht das Laden ab
			continue
		if arena.power_ups.is_shorted(id):
			if charge > 0.0:
				_abort(w) # Kurzschluss: kein Brüllen
			continue
		var input := InputSync.get_input(id)
		var roar := clampf(float(input.get("roar", 0.0)), 0.0, 1.0)
		if roar <= 0.0:
			st["may_start"] = true
		var ready := w.cry_cd <= 0.0 and w.sprint_time <= 0.0 and w.anchor_time <= 0.0 \
			and w.slip_time <= 0.0
		if roar > 0.0 and (charge > 0.0 or (ready and st["may_start"])):
			if charge <= 0.0:
				st["peak_db"] = 0.0
				w.linear_velocity *= 0.2 # stehen bleiben
			charge = minf(charge + roar * delta / load_time, 1.0)
			_set_charge(id, charge)
			st["quiet"] = 0.0
			var db := float(input.get("roar_db", 0.0))
			if db < 0.0 and (st["peak_db"] == 0.0 or db > st["peak_db"]):
				st["peak_db"] = db # lautester Moment seit Ladebeginn (0 = nur Taste)
			w.roar_time = maxf(w.roar_time, HOLD_FREEZE)
		elif charge > 0.0:
			st["quiet"] += delta
			if st["quiet"] > gap:
				_release(w)
			else:
				# Luftholen: weiter verwundbar, kein Laufen, kein Schießen
				w.roar_time = maxf(w.roar_time, HOLD_FREEZE)


## Loslassen: unter Stufe 1 verpufft es, sonst kommt die Schallwelle.
func _release(w: Walrus) -> void:
	var level := level_for(get_charge(w.peer_id))
	var peak: float = _state[w.peer_id]["peak_db"]
	if level == 0:
		_abort(w)
		return
	_set_charge(w.peer_id, 0.0)
	_state[w.peer_id]["may_start"] = false
	w.start_roar()
	w.cry_cd = float(arena.get_setting("super_pause", 6.0))
	Stats.record_battle_cry(w.peer_id, level, peak)
	# match.gd ruft beim Urschrei von selbst den Ansager
	arena.herd.battle_cry_performed.emit(w.peer_id, level, peak)
	_super_fx.rpc(w.peer_id, level)
	_shockwave(w, level)


## Abbruch ohne Super (verpufft, ausgerutscht): Ladung weg, kurze Pause.
func _abort(w: Walrus) -> void:
	_set_charge(w.peer_id, 0.0)
	_state[w.peer_id]["may_start"] = false
	w.roar_time = 0.0
	w.cry_cd = maxf(w.cry_cd, float(arena.get_setting("super_pause_abbruch", 1.0)))


## Schallwelle: Schaden und Stoß für alle Gegner im Radius (auch hinter
## Wänden), gegnerische Schüsse, Granaten und Fallen im Radius verschwinden.
func _shockwave(source: Walrus, level: int) -> void:
	var r := radius(level)
	for target: Walrus in arena.herd.get_alive_walruses():
		if target == source:
			continue
		var offset := target.position - source.position
		var dist := offset.length()
		if dist > r + WALRUS_RADIUS:
			continue
		var dir := offset.normalized() if dist > 0.1 else Vector2.RIGHT
		var strength := push(level) * (1.0 - 0.5 * clampf(dist / r, 0.0, 1.0))
		target.receive_push(dir * strength, source.peer_id)
		arena.deal_damage(target, damage(level), source.peer_id, "Brüll-Super")
	arena.weapons.clear_shots_near(source.position, r, source.peer_id)
	arena.weapons.clear_bombs_near(source.position, r, source.peer_id)


## Ladung setzen (Host direkt, Clients aus dem Zustandspaket). Beim
## Ladebeginn kommt der Sound „laden“.
func _set_charge(peer_id: int, charge: float) -> void:
	var old := get_charge(peer_id)
	if charge > 0.0:
		charges[peer_id] = charge
	else:
		charges.erase(peer_id)
	if old <= 0.0 and charge > 0.0:
		Sfx.play("laden", -8.0)


# ---------------------------------------------------------------------------
# Alle PCs
# ---------------------------------------------------------------------------

## Clients: Ladungen aus dem Zustandspaket (Reihenfolge = player_ids).
func set_charges(ids: Array[int], data: PackedFloat32Array) -> void:
	for i in mini(ids.size(), data.size()):
		_set_charge(ids[i], data[i])


## Ladungen fürs Zustandspaket (Reihenfolge = ids).
func get_charges(ids: Array[int]) -> PackedFloat32Array:
	var data := PackedFloat32Array()
	for id in ids:
		data.append(get_charge(id))
	return data


## Host → alle: Super ausgelöst – Schrei in der eigenen Stimme und Ring.
@rpc("authority", "reliable", "call_local")
func _super_fx(peer_id: int, level: int) -> void:
	level = clampi(level, 1, 3)
	charges.erase(peer_id)
	print("[Arena] Runde %d: Super Stufe %d von %s" % [arena.round_number, level,
		Network.player_name(peer_id)])
	var w: Walrus = arena.herd.get_walrus(peer_id) if arena and arena.herd else null
	if w == null:
		return
	Extras.play_voice(peer_id, "schrei_%d" % level)
	RingEffect.spawn(arena, w.position, radius(level), LEVEL_COLORS[level - 1], 0.5, level + 1,
		4.0 + level * 2.0)
