class_name ArenaPowerUps
extends Node2D
## Insider-Power-ups der Battle-Cry-Arena (Knoten „PowerUps“).
##
## Der Host legt alle powerup_intervall Sekunden einen zufälligen, aktiven Typ
## auf einen freien Punkt (höchstens powerup_max gleichzeitig, jeder liegt
## höchstens powerup_lebensdauer Sekunden). Wer in Reichweite kommt (bei
## mehreren: das nächste Walross), sammelt ihn ein:
##
##   N  Netzteil   der nächste Granatenwurf ist ein explodierendes PC-Netzteil
##                 (unabhängig von der Pause); Getroffene: Kurzschluss
##   P  Pizza      pizza_dauer Sekunden Feuerspucken statt Fisch, Tempo ×1,3
##   S  Schischa   Rauchwolke am Fundort: der Finder heilt darin, wer drin
##                 steht, ist von außen unsichtbar
##
## Der Zustand gehört der Arena (nicht dem Walross): Host rechnet Restzeiten,
## Clients bekommen je Walross Bits (FLAG_*) im Zustandspaket. Rauchwolken
## und Fundstücke gehen als Ereignis übers Netz, Alterung rechnet jeder PC.
##
## Schalter (config/spielmodi.cfg): powerups (auch als Lobby-Häkchen) schaltet
## alle, powerup_netzteil / _pizza / _schischa jeden Typ einzeln.

const TYPES: PackedStringArray = ["netzteil", "pizza", "schischa"]
const NAMES := {"netzteil": "Netzteil", "pizza": "Scharfe Pizza", "schischa": "Schischa"}
const LETTERS := {"netzteil": "N", "pizza": "P", "schischa": "S"}
const COLORS := {
	"netzteil": Color(0.4, 0.75, 1.0),
	"pizza": Color(1.0, 0.45, 0.25),
	"schischa": Color(0.7, 0.55, 0.95),
}
## Bits im Zustandspaket (je Walross)
const FLAG_NETZTEIL := 1
const FLAG_PIZZA := 2
const FLAG_SHORTED := 4
const FLAG_FIRING := 8
## Reichweite zum Einsammeln
const PICKUP_RANGE := 40.0
## So weit liegt ein Fundstück mindestens vom Rand entfernt …
const EDGE_MARGIN := 40.0
## … und am liebsten so weit von jedem Walross
const WALRUS_DISTANCE := 120.0
const MAX_TRIES := 40
## In den letzten Sekunden blinkt ein Fundstück
const BLINK_TIME := 3.0
## Takt des Feuers (Sekunden)
const FLAME_INTERVAL := 0.1
## So lange gilt „spuckt“ nach dem letzten Feuerstoß (Anzeige)
const FIRING_HOLD := 0.15
const SMOKE_Z := 15

## Zufall nur auf dem Host (in Tests mit festem Seed)
var rng := RandomNumberGenerator.new()
## ID → { "type", "pos", "age" }
var items: Dictionary = {}
## ID → { "pos", "owner", "age" }
var smokes: Dictionary = {}
## Peer-ID → FLAG_*-Bits (Host rechnet, Clients bekommen sie)
var flags: Dictionary = {}
## Test: alle Fundstücke dieses PCs als [art, id, typ, wer] („spawn“, „take“, „expire“)
var history: Array = []

## Host: Peer-ID → { "pizza": s, "short": s, "netzteil": bool, "flame": s, "firing": s }
var _effects: Dictionary = {}
var _next_id := 1
var _spawn_timer := 0.0
var _smoke_layer: Node2D = null

@onready var arena: Node = get_parent()


func _ready() -> void:
	rng.randomize()
	_spawn_timer = _interval()
	# Die Rauchwolke liegt über den Walrossen
	_smoke_layer = Node2D.new()
	_smoke_layer.z_index = SMOKE_Z
	_smoke_layer.draw.connect(_draw_smoke_layer)
	add_child(_smoke_layer)


func enabled() -> bool:
	return bool(arena.get_setting("powerups", true))


func type_enabled(type: String) -> bool:
	return enabled() and bool(arena.get_setting("powerup_" + type, true))


func _interval() -> float:
	return maxf(float(arena.get_setting("powerup_intervall", 8.0)), 0.5)


func smoke_radius() -> float:
	return float(arena.get_setting("schischa_radius", 160.0))


## Alle PCs: alles weg (neue Runde, aufräumen).
func reset() -> void:
	if arena.herd:
		for w: Walrus in arena.herd.walruses.values():
			_set_tempo(w, false)
	items.clear()
	smokes.clear()
	flags.clear()
	_effects.clear()
	_spawn_timer = _interval()
	queue_redraw()
	if _smoke_layer:
		_smoke_layer.queue_redraw()


# ---------------------------------------------------------------------------
# Abfragen (alle PCs)
# ---------------------------------------------------------------------------

func has_flag(peer_id: int, flag: int) -> bool:
	return int(flags.get(peer_id, 0)) & flag != 0


func is_shorted(peer_id: int) -> bool:
	return has_flag(peer_id, FLAG_SHORTED)


func is_pizza(peer_id: int) -> bool:
	return has_flag(peer_id, FLAG_PIZZA)


func has_netzteil(peer_id: int) -> bool:
	return has_flag(peer_id, FLAG_NETZTEIL)


## Steht das Walross in einer Rauchwolke?
func in_smoke(w: Walrus) -> bool:
	return smoke_at(w.position) != -1


## ID der Rauchwolke an diesem Punkt (-1 = keine).
func smoke_at(pos: Vector2) -> int:
	var r := smoke_radius()
	for id in smokes:
		if pos.distance_to(smokes[id]["pos"]) <= r:
			return id
	return -1


## Ist w für den Betrachter viewer_id unsichtbar? Wer selbst im Rauch steht
## (oder ausgeschieden ist, oder w selbst ist) sieht durch.
func hides(w: Walrus, viewer_id: int) -> bool:
	if w.peer_id == viewer_id or not w.alive or not in_smoke(w):
		return false
	var viewer: Walrus = arena.herd.get_walrus(viewer_id) if arena.herd else null
	if viewer == null or not viewer.alive:
		return false
	return smoke_at(viewer.position) == -1


## Statuszeile: eigene Power-ups.
func own_status_text() -> String:
	var id: int = Network.my_id()
	var parts: PackedStringArray = []
	if has_netzteil(id):
		parts.append("Netzteil bereit [RMB]")
	if is_pizza(id):
		var left := ceili(float(_effects.get(id, {}).get("pizza", 0.0)))
		parts.append("Scharfe Pizza %d s" % left if left > 0 else "Scharfe Pizza")
	if is_shorted(id):
		parts.append("KURZSCHLUSS!")
	return "Power-ups: " + "  ·  ".join(parts) if not parts.is_empty() else ""


# ---------------------------------------------------------------------------
# Host
# ---------------------------------------------------------------------------

## Host: einmal pro Tick (vor den Waffen).
func tick(delta: float) -> void:
	advance(delta)
	var alive: Array[Walrus] = arena.herd.get_alive_walruses()
	_tick_effects(delta)
	_tick_smokes(delta, alive)
	if not arena._finishing:
		_tick_pickups(alive)
		if enabled():
			_spawn_timer -= delta
			if _spawn_timer <= 0.0:
				_spawn_timer = _interval()
				if items.size() < int(arena.get_setting("powerup_max", 3)):
					_try_spawn(alive)
	_refresh_flags()


## Alle PCs: Fundstücke und Rauch altern; abgelaufene Wolken verschwinden.
func advance(delta: float) -> void:
	for item in items.values():
		item["age"] += delta
	var life := float(arena.get_setting("schischa_dauer", 8.0))
	for id in smokes.keys():
		smokes[id]["age"] += delta
		if smokes[id]["age"] >= life:
			smokes.erase(id)


func _tick_effects(delta: float) -> void:
	for id in _effects.keys():
		var e: Dictionary = _effects[id]
		e["short"] = maxf(e["short"] - delta, 0.0)
		e["flame"] = maxf(e["flame"] - delta, 0.0)
		e["firing"] = maxf(e["firing"] - delta, 0.0)
		if e["pizza"] > 0.0:
			e["pizza"] = maxf(e["pizza"] - delta, 0.0)
			if e["pizza"] <= 0.0:
				var w: Walrus = arena.herd.get_walrus(id)
				if w:
					_set_tempo(w, false)


## Der Finder heilt im Rauch, höchstens bis zum vollen Leben.
func _tick_smokes(delta: float, alive: Array[Walrus]) -> void:
	var rate := float(arena.get_setting("schischa_heilung", 6.0))
	var r := smoke_radius()
	for s in smokes.values():
		for w in alive:
			if w.peer_id == s["owner"] and w.position.distance_to(s["pos"]) <= r:
				var cur: float = arena.health.get(w.peer_id, arena.max_health())
				arena.health[w.peer_id] = minf(cur + rate * delta, arena.max_health())


func _tick_pickups(alive: Array[Walrus]) -> void:
	var lifetime := float(arena.get_setting("powerup_lebensdauer", 15.0))
	for id in items.keys():
		var item: Dictionary = items[id]
		if item["age"] > lifetime:
			_remove_item.rpc(id, 0)
			continue
		var taker: Walrus = null
		var best := PICKUP_RANGE
		for w in alive:
			var dist := w.position.distance_to(item["pos"])
			if dist < best:
				best = dist
				taker = w
		if taker:
			_apply(taker, item["type"], item["pos"])
			_remove_item.rpc(id, taker.peer_id)


func _effect(peer_id: int) -> Dictionary:
	if not _effects.has(peer_id):
		_effects[peer_id] = {"pizza": 0.0, "short": 0.0, "netzteil": false, "flame": 0.0, "firing": 0.0}
	return _effects[peer_id]


## Host: Wirkung auf w. Erneutes Einsammeln setzt die Dauer neu.
func _apply(w: Walrus, type: String, pos: Vector2) -> void:
	var e := _effect(w.peer_id)
	match type:
		"netzteil":
			e["netzteil"] = true
			arena.announcement.emit("NETZTEIL!", 2.0)
		"pizza":
			e["pizza"] = float(arena.get_setting("pizza_dauer", 6.0))
			_set_tempo(w, true)
		"schischa":
			_spawn_smoke.rpc(_next_id, pos, w.peer_id)
			_next_id += 1


## Pizza-Tempo: max_speed und acceleration × pizza_tempo, sonst Config-Werte.
func _set_tempo(w: Walrus, boosted: bool) -> void:
	var f := float(arena.get_setting("pizza_tempo", 1.3)) if boosted else 1.0
	w.acceleration = float(arena.get_setting("beschleunigung", 1300.0)) * f
	w.max_speed = float(arena.get_setting("hoechsttempo", 260.0)) * f


func _refresh_flags() -> void:
	for id in arena.player_ids:
		var e: Dictionary = _effects.get(id, {})
		var bits := 0
		if e.get("netzteil", false):
			bits |= FLAG_NETZTEIL
		if e.get("pizza", 0.0) > 0.0:
			bits |= FLAG_PIZZA
		if e.get("short", 0.0) > 0.0:
			bits |= FLAG_SHORTED
		if e.get("firing", 0.0) > 0.0:
			bits |= FLAG_FIRING
		if bits != 0:
			flags[id] = bits
		else:
			flags.erase(id)


func _try_spawn(alive: Array[Walrus]) -> void:
	var types: Array[String] = []
	for type in TYPES:
		if type_enabled(type):
			types.append(type)
	if types.is_empty():
		return
	var type: String = types[rng.randi() % types.size()]
	var fallback := Vector2.INF
	for i in MAX_TRIES:
		var spot: Vector2 = arena.map.random_free_point(EDGE_MARGIN, rng)
		if alive.all(func(w: Walrus): return w.position.distance_to(spot) >= WALRUS_DISTANCE):
			fallback = spot
			break
		if fallback == Vector2.INF:
			fallback = spot
	if fallback == Vector2.INF:
		return
	_spawn_item.rpc(_next_id, type, fallback)
	_next_id += 1


## Host: Netzteil verbrauchen (genau ein Wurf). true = war scharf.
func take_netzteil(peer_id: int) -> bool:
	var e: Dictionary = _effects.get(peer_id, {})
	if not e.get("netzteil", false):
		return false
	e["netzteil"] = false
	_refresh_flags()
	return true


## Host: Kurzschluss (keine Waffen, kein Brüllen) für Sekunden.
func short_circuit(peer_id: int) -> void:
	_effect(peer_id)["short"] = float(arena.get_setting("netzteil_kurzschluss", 2.0))
	_refresh_flags()


## Host: Walross w spuckt Feuer Richtung aim (im FLAME_INTERVAL-Takt). Der
## Kegel trifft Gegner in Reichweite und Winkel, nicht durch Wände.
func try_flame(w: Walrus, aim: Vector2) -> bool:
	var e := _effect(w.peer_id)
	if e["flame"] > 0.0:
		return false
	e["flame"] = FLAME_INTERVAL
	e["firing"] = FIRING_HOLD
	var dir := aim - w.position
	dir = dir.normalized() if dir.length() > 1.0 else w.facing_vector()
	var reach := float(arena.get_setting("pizza_reichweite", 170.0))
	var half := deg_to_rad(float(arena.get_setting("pizza_winkel", 50.0))) / 2.0
	var damage := float(arena.get_setting("pizza_schaden", 3.0))
	for t: Walrus in arena.herd.get_alive_walruses():
		if t == w:
			continue
		var off := t.position - w.position
		var dist := off.length()
		if dist > reach + ArenaWeapons.WALRUS_RADIUS:
			continue
		# Winkel zur Mitte des Ziels; sehr nahe Ziele zählen immer
		if dist > ArenaWeapons.WALRUS_RADIUS and absf(dir.angle_to(off)) > half:
			continue
		if arena.map.hits_wall(w.position, t.position):
			continue
		arena.deal_damage(t, damage, w.peer_id, "Scharfe Pizza")
	_refresh_flags()
	return true


# ---------------------------------------------------------------------------
# RPCs
# ---------------------------------------------------------------------------

@rpc("authority", "reliable", "call_local")
func _spawn_item(id: int, type: String, pos: Vector2) -> void:
	if not NAMES.has(type):
		return
	items[id] = {"type": type, "pos": pos, "age": 0.0}
	history.append(["spawn", id, type, 0])
	print("[Arena] Power-up #%d %s erscheint" % [id, NAMES[type]])
	queue_redraw()


## taker_id 0 = verfallen.
@rpc("authority", "reliable", "call_local")
func _remove_item(id: int, taker_id: int) -> void:
	var item: Dictionary = items.get(id, {})
	if item.is_empty():
		return
	items.erase(id)
	queue_redraw()
	var type: String = item["type"]
	if taker_id == 0:
		history.append(["expire", id, type, 0])
		print("[Arena] Power-up #%d %s verfällt" % [id, NAMES[type]])
		return
	history.append(["take", id, type, taker_id])
	print("[Arena] Power-up #%d %s: %s" % [id, NAMES[type], Network.player_name(taker_id)])
	RingEffect.spawn(self, item["pos"], 70.0, COLORS[type], 0.5, 2, 5.0)
	Sfx.play("bonus", -2.0)
	match type:
		"netzteil":
			Sfx.play("netzteil", -6.0)
		"pizza":
			Sfx.play("feuer", -6.0)


@rpc("authority", "reliable", "call_local")
func _spawn_smoke(id: int, pos: Vector2, owner_id: int) -> void:
	smokes[id] = {"pos": pos, "owner": owner_id, "age": 0.0}
	print("[Arena] Schischa-Rauch von %s" % Network.player_name(owner_id))
	Sfx.play("blubbern", -4.0)
	if _smoke_layer:
		_smoke_layer.queue_redraw()


## Clients: Bits aus dem Zustandspaket (Reihenfolge = ids).
func set_flags(ids: Array[int], data: PackedInt32Array) -> void:
	for i in mini(ids.size(), data.size()):
		if data[i] != 0:
			flags[ids[i]] = data[i]
		else:
			flags.erase(ids[i])


## Bits fürs Zustandspaket (Reihenfolge = ids).
func get_flags(ids: Array[int]) -> PackedInt32Array:
	var data := PackedInt32Array()
	for id in ids:
		data.append(int(flags.get(id, 0)))
	return data


# ---------------------------------------------------------------------------
# Zeichnen (alle PCs)
# ---------------------------------------------------------------------------

func _process(_delta: float) -> void:
	# Wer im Rauch steht, ist von außen unsichtbar
	if arena.herd:
		var me: int = Network.my_id()
		for w: Walrus in arena.herd.walruses.values():
			w.visible = not hides(w, me)
	queue_redraw()
	if _smoke_layer:
		_smoke_layer.queue_redraw()


func _draw() -> void:
	if arena == null or arena.herd == null:
		return
	var t := Time.get_ticks_msec() / 1000.0
	_draw_items(t)
	for w: Walrus in arena.herd.get_alive_walruses():
		var bits := int(flags.get(w.peer_id, 0))
		if bits & FLAG_PIZZA:
			draw_circle(w.position, 38.0, Color(1.0, 0.3, 0.15, 0.18 + 0.1 * sin(t * 10.0)))
		if bits & FLAG_FIRING:
			_draw_flame(w, t)
		if bits & FLAG_SHORTED:
			_draw_sparks(w.position, t)
		if bits & FLAG_NETZTEIL:
			draw_rect(Rect2(w.position + Vector2(-8, -48), Vector2(16, 12)), COLORS["netzteil"])
			draw_rect(Rect2(w.position + Vector2(-8, -48), Vector2(16, 12)), Color.BLACK, false, 1.5)


func _draw_items(t: float) -> void:
	var lifetime := float(arena.get_setting("powerup_lebensdauer", 15.0))
	var font := ThemeDB.fallback_font
	for item in items.values():
		var age: float = item["age"]
		if age > lifetime - BLINK_TIME and fmod(age, 0.3) < 0.12:
			continue
		var pos: Vector2 = item["pos"]
		var col: Color = COLORS[item["type"]]
		var grow := clampf(age / 0.3, 0.0, 1.0)
		var glow := 0.5 + 0.5 * sin(t * 6.0)
		draw_circle(pos, 26.0 * grow, Color(col, 0.18 + 0.12 * glow))
		draw_arc(pos, 24.0 * grow, 0, TAU, 28, Color(col.lightened(0.4), 0.6 + 0.4 * glow), 3.0, true)
		# Symbol je Typ: Kasten (Netzteil), Pizza-Stück, Wasserpfeife
		match item["type"]:
			"netzteil":
				draw_rect(Rect2(pos + Vector2(-13, -9) * grow, Vector2(26, 18) * grow), col.darkened(0.3))
				draw_circle(pos, 6.0 * grow, col.lightened(0.3))
			"pizza":
				draw_colored_polygon(PackedVector2Array([pos + Vector2(0, 12) * grow,
					pos + Vector2(-13, -9) * grow, pos + Vector2(13, -9) * grow]), col)
				draw_circle(pos + Vector2(-3, -2) * grow, 2.5 * grow, Color(0.8, 0.1, 0.1))
			"schischa":
				draw_circle(pos + Vector2(0, 5) * grow, 9.0 * grow, col.darkened(0.2))
				draw_rect(Rect2(pos + Vector2(-2, -12) * grow, Vector2(4, 12) * grow), col)
		var letter: String = LETTERS[item["type"]]
		var size := font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
		var at := pos + Vector2(-size.x / 2.0, 6.0)
		draw_string_outline(font, at, letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, Color(0, 0, 0, 0.7))
		draw_string(font, at, letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)


## Flammenkegel in Blickrichtung (die Walrosse schauen zur Maus).
func _draw_flame(w: Walrus, t: float) -> void:
	var reach := float(arena.get_setting("pizza_reichweite", 170.0))
	var half := deg_to_rad(float(arena.get_setting("pizza_winkel", 50.0))) / 2.0
	var base := w.facing_vector().angle()
	var o := w.position
	for i in 3:
		var len := reach * (1.0 - 0.18 * i) * (0.9 + 0.1 * sin(t * 40.0 + i))
		var spread := half * (1.0 - 0.25 * i)
		var col: Color = [Color(1.0, 0.25, 0.1, 0.45), Color(1.0, 0.6, 0.15, 0.55), Color(1.0, 0.95, 0.5, 0.65)][i]
		draw_colored_polygon(PackedVector2Array([o, o + Vector2.from_angle(base - spread) * len,
			o + Vector2.from_angle(base) * len * 1.05, o + Vector2.from_angle(base + spread) * len]), col)


func _draw_sparks(pos: Vector2, t: float) -> void:
	for i in 6:
		var a := t * 9.0 + i * 1.7
		var p := pos + Vector2.from_angle(a) * (22.0 + 8.0 * sin(t * 25.0 + i))
		draw_line(p, p + Vector2.from_angle(a + 1.0) * 9.0, Color(0.7, 0.9, 1.0), 2.0)


## Rauch über den Walrossen: von außen dicht, von innen und für Ausgeschiedene
## durchscheinend.
func _draw_smoke_layer() -> void:
	if arena == null or arena.herd == null or smokes.is_empty():
		return
	var me: Walrus = arena.herd.get_walrus(Network.my_id())
	var t := Time.get_ticks_msec() / 1000.0
	var r := smoke_radius()
	var life := float(arena.get_setting("schischa_dauer", 8.0))
	for s in smokes.values():
		var pos: Vector2 = s["pos"]
		var inside: bool = me != null and me.alive and me.position.distance_to(pos) <= r
		var see_through: bool = inside or me == null or not me.alive
		var fade := clampf(minf(s["age"] / 0.5, (life - s["age"]) / 1.0), 0.0, 1.0)
		var alpha := (0.3 if see_through else 0.92) * fade
		_smoke_layer.draw_circle(pos, r, Color(0.62, 0.58, 0.7, alpha * 0.6))
		for i in 7:
			var a := i * TAU / 7.0 + t * 0.3
			var puff := pos + Vector2.from_angle(a) * r * 0.55 * (0.8 + 0.2 * sin(t + i))
			_smoke_layer.draw_circle(puff, r * 0.42, Color(0.75, 0.7, 0.82, alpha * 0.55))
		_smoke_layer.draw_arc(pos, r, 0.0, TAU, 48, Color(COLORS["schischa"], 0.5 * fade), 2.0, true)
