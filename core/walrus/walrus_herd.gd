class_name WalrusHerd
extends Node2D
## Die Herde: verwaltet alle Walrosse einer Runde (modusneutral).
##
## Ein Spielmodus legt diesen Knoten in seine Szene und ruft auf dem Host
## spawn_walruses() auf. Die Herde kümmert sich dann um:
## - Walrosse auf allen PCs erzeugen
## - Zustand ~60×/s vom Host an alle Clients schicken
## - Battle Cries auswerten (Druckwelle, gegenseitiges Aufheben)
## - Bots steuern (aus der Lobby, Übungsplatz, --bot)
## - Effekte (Druckwelle, Platscher) auf allen PCs anzeigen

## Host: ein Battle Cry wurde ausgeführt (für Statistik / Ansager).
signal battle_cry_performed(peer_id: int, level: int, loudness: float)

const WALRUS_SCENE := preload("res://core/walrus/walrus.tscn")

## Battle Cry: Radius und Stoß pro Stufe (Grunzen, Brüllen, Urschrei).
const CRY_RADIUS: Array[float] = [110.0, 180.0, 270.0]
const CRY_PUSH: Array[float] = [260.0, 420.0, 640.0]
const CRY_COLORS: Array[Color] = [Color(1, 1, 1, 0.7), Color(1, 0.85, 0.3, 0.85), Color(1, 0.3, 0.2, 1)]
## Schreie innerhalb dieses Zeitfensters zählen als „gleichzeitig“.
const CRY_SIMULTANEOUS_WINDOW := 0.15
## Wer selbst gleichzeitig brüllt, bekommt nur diesen Anteil ab.
const CRY_COUNTER_FACTOR := 0.35
## Bots schauen so weit voraus, ob sie den sicheren Bereich verlassen würden.
const BOT_LOOKAHEAD := 120.0

## Wohin Bots zurücksteuern, wenn sie zu weit draußen sind.
var bot_center := Vector2.ZERO
var bot_safe_radius := 200.0
## Optional: sicherer Bereich abhängig von der Position,
## func(pos: Vector2) -> { "center": Vector2, "radius": float }.
## Ungesetzt gelten bot_center und bot_safe_radius (z. B. Übungsplatz).
var bot_home: Callable
## Optional: Bot-Eingabe des Modus ergänzen (z. B. Zielen und Feuern),
## func(w: Walrus, input: Dictionary) -> Dictionary. Gilt nur für lebende
## Walrosse.
var bot_extra: Callable
## Optional: Bot-Eingabe komplett vom Modus statt der Jagd-Logik (z. B.
## Renn-Bots), func(w: Walrus) -> Dictionary (dir, sprint, tusk, anchor). Gilt
## nur für lebende Walrosse; ungesetzt laufen Bots wie bisher, bot_extra
## bearbeitet das Ergebnis weiter. Darf nur synchronisierte Daten lesen (Bots
## gibt es auch auf Clients mit --bot).
var bot_driver: Callable
## Aus: kein Platscher-Sound und -Ring beim Ausscheiden (Modi ohne Wasser).
## Auf allen PCs setzen (in setup_mode), der eigene Platsch-Schrei bleibt.
var splash_on_death := true
## Battle Cry: Reichweite je Stufe – für die Druckwelle und den Ring in
## _cry_fx. Der Modus darf sie auf allen PCs ersetzen (in setup_mode).
var cry_radius: Array[float] = CRY_RADIUS
## Optional: ersetzt die Druckwelle, der Modus entscheidet selbst, wer
## getroffen wird. func(source: Walrus, target: Walrus, level: int,
## counter: float) -> void; counter ist CRY_COUNTER_FACTOR, wenn target
## gleichzeitig selbst brüllt, sonst 1.0. Ungesetzt: Druckwelle wie bisher.
## Nur auf dem Host gerufen, für jedes lebende Walross außer dem Schreier.
var cry_effect: Callable
## Aus: Battle Cries (Druckwelle) ruhen ganz – angefragte Schreie und
## Bot-Schreie tun nichts. Für Modi mit eigenem Brüllen (z. B. der
## Brüll-Super der Arena). Auf dem Host in setup_mode setzen.
var battle_cry_enabled := true

## Peer-ID → Walrus
var walruses: Dictionary = {}
## Slot → Walrus (gleiche Reihenfolge auf allen PCs)
var _by_slot: Array[Walrus] = []
## Host: Peer-IDs, die von Bots gesteuert werden.
var _bot_ids: Array[int] = []
var _bot_state: Dictionary = {}
## Host: Schreie, die gerade gesammelt werden.
var _pending_cries: Array[Dictionary] = []
var _pending_since := 0.0
## Test: Wird der lokale Spieler von einem Bot gesteuert (--bot)?
var _local_bot := false


func _ready() -> void:
	if multiplayer.is_server():
		InputSync.battle_cry_requested.connect(_on_battle_cry_requested)
	_local_bot = DevArgs.parse().has("bot")
	if _local_bot:
		# Test: Dieser PC wird von einem Bot gesteuert.
		InputSync.local_input_provider = func(): return _bot_input(Network.my_id() if Network.is_online() else 1)


func _exit_tree() -> void:
	InputSync.local_input_provider = Callable()


# ---------------------------------------------------------------------------
# Öffentliche Funktionen (Host)
# ---------------------------------------------------------------------------

## Host: Walrosse erzeugen. starts = { peer_id: Vector2 }, Blick zur Mitte.
func spawn_walruses(starts: Dictionary, look_at_point: Vector2 = Vector2.ZERO) -> void:
	var ids: Array = starts.keys()
	ids.sort()
	var positions := []
	var facings := []
	for id in ids:
		positions.append(starts[id])
		facings.append((look_at_point - starts[id]).angle())
	_spawn.rpc(PackedInt32Array(ids), positions, facings)


## Host: Steuerung für alle an/aus (z. B. aus während des Countdowns).
func set_controls_enabled(enabled: bool) -> void:
	for w: Walrus in walruses.values():
		if w.alive:
			w.controls_enabled = enabled


## Host: Rutschigkeit für alle setzen (1 = normal, kleiner = rutschiger).
func set_friction_factor(factor: float) -> void:
	for w: Walrus in walruses.values():
		w.friction_factor = factor


## Host: Diese Peer-ID wird von einem Bot gesteuert.
func add_bot(peer_id: int) -> void:
	if not peer_id in _bot_ids:
		_bot_ids.append(peer_id)


func get_walrus(peer_id: int) -> Walrus:
	return walruses.get(peer_id)


func get_alive_walruses() -> Array[Walrus]:
	var result: Array[Walrus] = []
	for w: Walrus in walruses.values():
		if w.alive:
			result.append(w)
	return result


func get_alive_ids() -> Array[int]:
	var result: Array[int] = []
	for w in get_alive_walruses():
		result.append(w.peer_id)
	return result


## Platscher-Effekt (wird von Walrus.fall_into_water auf jedem PC ausgelöst).
func spawn_splash(pos: Vector2) -> void:
	RingEffect.spawn(self, pos, 70.0, Color(0.6, 0.85, 1.0), 0.8, 3, 5.0)


# ---------------------------------------------------------------------------
# Erzeugen (alle PCs)
# ---------------------------------------------------------------------------

@rpc("authority", "reliable", "call_local")
func _spawn(ids: PackedInt32Array, positions: Array, facings: Array) -> void:
	for w in walruses.values():
		w.queue_free()
	walruses.clear()
	_by_slot.clear()
	var authority := multiplayer.is_server()
	for i in ids.size():
		var w: Walrus = WALRUS_SCENE.instantiate()
		w.name = "Walross_%d" % ids[i]
		w.position = positions[i]
		w.herd = self
		w.setup(ids[i], i, facings[i], authority)
		add_child(w)
		walruses[ids[i]] = w
		_by_slot.append(w)
		if authority and Network.is_bot(ids[i]):
			add_bot(ids[i])


# ---------------------------------------------------------------------------
# Netzwerk-Abgleich
# ---------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	if _local_bot and battle_cry_enabled and InputSync.active and randf() < 0.002:
		InputSync.request_battle_cry(randi_range(1, 3), 0.0)
	if not multiplayer.is_server() or walruses.is_empty():
		return
	for id in _bot_ids:
		InputSync.set_input(id, _bot_input(id))
		_bot_maybe_cry(id, delta)
	_resolve_cries()
	_send_snapshot()


## Host → Clients: alle Walrosse in einem Paket.
## Pro Walross 5 Zahlen: Slot, x, y, Blickrichtung, Zustands-Bits.
func _send_snapshot() -> void:
	if not Network.is_online():
		return
	var data := PackedFloat32Array()
	for w in _by_slot:
		data.append_array([w.slot, w.position.x, w.position.y, w.facing, w.get_flags()])
	_snapshot.rpc(data)


@rpc("authority", "unreliable_ordered")
func _snapshot(data: PackedFloat32Array) -> void:
	for i in range(0, data.size() - 4, 5):
		var slot := int(data[i])
		if slot < _by_slot.size():
			_by_slot[slot].apply_snapshot(Vector2(data[i + 1], data[i + 2]), data[i + 3], int(data[i + 4]))


# ---------------------------------------------------------------------------
# Battle Cry (Host)
# ---------------------------------------------------------------------------

func _on_battle_cry_requested(peer_id: int, level: int, loudness: float) -> void:
	if not battle_cry_enabled:
		return
	var w := get_walrus(peer_id)
	if w == null or not w.can_battle_cry():
		return
	w.start_roar()
	# Megafon (Power-up): dieser Schrei wird ein Urschrei – für Druckwelle,
	# Effekt, Statistik und Signal. Die gemessene Lautstärke bleibt.
	var effective := 3 if w.consume_megaphone() else clampi(level, 1, 3)
	if _pending_cries.is_empty():
		_pending_since = Time.get_ticks_msec() / 1000.0
	_pending_cries.append({"walrus": w, "level": effective, "loudness": loudness})
	_cry_fx.rpc(w.slot, effective)
	Stats.record_battle_cry(peer_id, effective, loudness)
	battle_cry_performed.emit(peer_id, effective, loudness)


## Schreie werden kurz gesammelt und dann gemeinsam ausgewertet. Wer im
## selben Moment selbst brüllt, hält besser dagegen (Schreie heben sich
## teilweise auf).
func _resolve_cries() -> void:
	if _pending_cries.is_empty():
		return
	if Time.get_ticks_msec() / 1000.0 - _pending_since < CRY_SIMULTANEOUS_WINDOW:
		return
	var screamers := {}
	for cry in _pending_cries:
		screamers[cry["walrus"]] = true
	for cry in _pending_cries:
		var source: Walrus = cry["walrus"]
		for target in get_alive_walruses():
			if target == source:
				continue
			var counter := CRY_COUNTER_FACTOR if screamers.has(target) else 1.0
			if cry_effect.is_valid():
				cry_effect.call(source, target, cry["level"], counter)
			else:
				push_by_cry(source, target, cry["level"], counter)
	_pending_cries.clear()


## Host: die normale Druckwelle eines Schreis von source auf target. Ein Modus
## mit cry_effect kann sie für ausgewählte Paare selbst auslösen.
func push_by_cry(source: Walrus, target: Walrus, level: int, counter: float) -> void:
	var radius: float = cry_radius[level - 1]
	var offset := target.position - source.position
	var dist := offset.length()
	if dist > radius + 26.0:
		return
	var strength: float = CRY_PUSH[level - 1] * (1.0 - 0.5 * clampf(dist / radius, 0.0, 1.0)) * counter
	var dir := offset.normalized() if dist > 0.1 else Vector2.RIGHT
	target.receive_push(dir * strength, source.peer_id)


@rpc("authority", "reliable", "call_local")
func _cry_fx(slot: int, level: int) -> void:
	if slot >= _by_slot.size():
		return
	var w := _by_slot[slot]
	Extras.play_voice(w.peer_id, "schrei_%d" % clampi(level, 1, 3))
	RingEffect.spawn(self, w.position, cry_radius[level - 1], CRY_COLORS[level - 1], 0.45, level + 1, 4.0 + level * 2.0)


# ---------------------------------------------------------------------------
# Bots (dumm, aber lebhaft)
# ---------------------------------------------------------------------------

func _bot_input(peer_id: int) -> Dictionary:
	var input := _bot_move_input(peer_id)
	var me := get_walrus(peer_id)
	if bot_extra.is_valid() and me != null and me.alive:
		input = bot_extra.call(me, input)
	return input


func _bot_move_input(peer_id: int) -> Dictionary:
	var me := get_walrus(peer_id)
	if me == null or not me.alive:
		# Ausgeschieden (z. B. als Möwe): ziellos kreisen, ab und zu Leertaste
		var t := Time.get_ticks_msec() / 1000.0 + peer_id % 100
		return {"dir": Vector2.from_angle(t * 0.7), "sprint": randf() < 0.02, "tusk": false, "anchor": false}
	if bot_driver.is_valid():
		return bot_driver.call(me)
	var home_center := bot_center
	var safe_radius := bot_safe_radius
	if bot_home.is_valid():
		var home: Dictionary = bot_home.call(me.position)
		home_center = home.get("center", bot_center)
		safe_radius = home.get("radius", bot_safe_radius)
	var to_center := home_center - me.position
	var target_dir: Vector2
	if to_center.length() > safe_radius:
		target_dir = to_center.normalized()
	else:
		# Nächstes Walross jagen
		var best: Walrus = null
		for other in get_alive_walruses():
			if other != me and (best == null or me.position.distance_to(other.position) < me.position.distance_to(best.position)):
				best = other
		target_dir = (best.position - me.position).normalized() if best else Vector2.from_angle(randf() * TAU)
		# Führt die Jagd aus dem sicheren Bereich (z. B. quer übers Donut-Loch)?
		# Dann zum sicheren Punkt vor uns – so geht es außen herum.
		if bot_home.is_valid():
			var ahead := me.position + target_dir * BOT_LOOKAHEAD
			var ahead_home: Dictionary = bot_home.call(ahead)
			var ahead_center: Vector2 = ahead_home.get("center", bot_center)
			if ahead.distance_to(ahead_center) > float(ahead_home.get("radius", bot_safe_radius)) * 1.2:
				if ahead_center.distance_to(me.position) > 10.0:
					target_dir = (ahead_center - me.position).normalized()
				else:
					target_dir = target_dir.orthogonal() # genau gegenüber: seitlich ausweichen
	var state: Dictionary = _bot_state.get(peer_id, {"wobble": randf() * TAU})
	state["wobble"] += 0.05
	_bot_state[peer_id] = state
	var dir := (target_dir + Vector2.from_angle(state["wobble"]) * 0.4).normalized()
	var aligned := Vector2.from_angle(me.facing).dot(target_dir) > 0.9
	var moving_out := me.velocity_estimate.dot(-to_center) > 150.0 and to_center.length() > safe_radius * 1.2
	return {
		"dir": dir,
		"sprint": aligned and randf() < 0.02,
		"tusk": randf() < 0.03,
		"anchor": moving_out,
	}


func _bot_maybe_cry(peer_id: int, _delta: float) -> void:
	var me := get_walrus(peer_id)
	if battle_cry_enabled and me and me.can_battle_cry() and randf() < 0.002:
		_on_battle_cry_requested(peer_id, randi_range(1, 3), 0.0)
