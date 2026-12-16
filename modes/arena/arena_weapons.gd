class_name ArenaWeapons
extends Node2D
## Waffen der Battle-Cry-Arena: Fisch-Kanone, Robben-Granate, Eiszapfen-Falle.
## Die Schallwelle des Brüll-Supers (arena_roar.gd) löscht gegnerische
## Schüsse, Granaten und Fallen.
##
## Host: try_fire() erzeugt Schüsse, tick() bewegt sie und prüft Treffer.
## Je Tick wird die ganze Strecke geprüft (nicht nur der Endpunkt), gegen
## Wände und Walrosse – der erste Kontakt zählt. Der Schütze trifft sich nie
## selbst.
## Alle PCs: Ein Schuss kostet je ein Paket beim Entstehen und beim
## Verschwinden (RPCs in arena.gd); dazwischen rechnet jeder PC die Bahn
## selbst aus Start, Tempo und Alter.
##
## Robben-Granate: fliegt granate_flugzeit Sekunden im Bogen (Start, Ziel und
## Zeit legen die Bahn fest, jeder PC rechnet sie selbst) und explodiert am
## Zielpunkt – ohne Rücksicht auf Wände. Eiszapfen-Falle: wird unter dem
## Walross gelegt, ist nach falle_scharf Sekunden scharf und wirkt auf
## Gegner im Umkreis (die eigene nie). Pausen kennen alle PCs (wer wirft oder
## legt, löst sie über den RPC bei allen aus), damit das HUD stimmt.

## Radius des Walross-Körpers (wie in walrus.tscn)
const WALRUS_RADIUS := 26.0
## Wie hoch der Bogen der Granate wird (Pixel, nur Optik)
const ARC_HEIGHT := 90.0

## Die Arena (Einstellungen, Karte, Schaden) – setzt arena.gd.
var arena: Node = null
## Schuss-ID → { "start", "velocity", "owner", "age", "pos" }
var shots: Dictionary = {}

## Granaten-ID → { "from", "to", "owner", "kind", "age", "time", "pos" }
## (pos = Punkt am Boden, der Bogen wird nur gezeichnet)
var grenades: Dictionary = {}
## Fallen-ID → { "pos", "owner", "age" }
var traps: Dictionary = {}
## Peer-ID → Restzeit bis zur nächsten Granate / Falle (auf allen PCs)
var grenade_cooldowns: Dictionary = {}
var trap_cooldowns: Dictionary = {}

## Host: Peer-ID → Restzeit bis zum nächsten Schuss
var _cooldowns: Dictionary = {}
var _next_id := 1


## Werte der Kanone aus der Config (Abschnitt [arena]).
func shot_radius() -> float:
	return float(arena.get_setting("kanone_radius", 10.0))


func shot_speed() -> float:
	return float(arena.get_setting("kanone_tempo", 620.0))


## So lange fliegt ein Schuss höchstens (Reichweite ÷ Tempo).
func max_age() -> float:
	return float(arena.get_setting("kanone_reichweite", 870.0)) / maxf(shot_speed(), 1.0)


## Alles weg (neue Runde).
func reset() -> void:
	shots.clear()
	grenades.clear()
	traps.clear()
	grenade_cooldowns.clear()
	trap_cooldowns.clear()
	_cooldowns.clear()
	queue_redraw()


# ---------------------------------------------------------------------------
# Host
# ---------------------------------------------------------------------------

## Host: Walross w möchte zum Punkt aim schießen. true = Schuss abgegeben.
func try_fire(w: Walrus, aim: Vector2) -> bool:
	if _cooldowns.get(w.peer_id, 0.0) > 0.0:
		return false
	_cooldowns[w.peer_id] = float(arena.get_setting("kanone_intervall", 0.35))
	var dir := aim - w.position
	dir = dir.normalized() if dir.length() > 1.0 else w.facing_vector()
	var start := w.position + dir * (WALRUS_RADIUS + shot_radius() + 2.0)
	arena.spawn_shot(_next_id, start, dir * shot_speed(), w.peer_id)
	_next_id += 1
	return true


## Host: Schüsse bewegen, Treffer auswerten, Abklingzeiten zählen.
func tick(delta: float) -> void:
	for id in _cooldowns:
		_cooldowns[id] = maxf(_cooldowns[id] - delta, 0.0)
	_count_down(delta)
	_tick_grenades(delta)
	_tick_traps(delta)
	var radius := shot_radius()
	var limit := max_age()
	for id in shots.keys():
		var shot: Dictionary = shots[id]
		var from: Vector2 = shot["pos"]
		shot["age"] = minf(shot["age"] + delta, limit)
		var to: Vector2 = shot["start"] + shot["velocity"] * shot["age"]
		shot["pos"] = to
		# Erster Kontakt auf der Strecke from → to: Wand oder Walross?
		var best_t: float = arena.map.wall_hit(from, to, radius)
		var victim: Walrus = null
		for w: Walrus in arena.herd.get_alive_walruses():
			if w.peer_id == shot["owner"]:
				continue
			var t := segment_circle(from, to, w.position, radius + WALRUS_RADIUS)
			if t >= 0.0 and (best_t < 0.0 or t < best_t):
				best_t = t
				victim = w
		if best_t >= 0.0:
			var hit_pos := from.lerp(to, best_t)
			if victim:
				var dir: Vector2 = shot["velocity"].normalized()
				arena.deal_damage(victim, float(arena.get_setting("kanone_schaden", 10.0)),
					shot["owner"], "Fisch-Kanone")
				victim.receive_push(dir * float(arena.get_setting("kanone_stoss", 90.0)), shot["owner"])
			arena.remove_shot(id, hit_pos, victim != null)
		elif shot["age"] >= limit:
			arena.remove_shot(id, to, false)


## Host: Walross w wirft eine Granate Richtung aim. true = geworfen.
func try_throw(w: Walrus, aim: Vector2) -> bool:
	# Ein Netzteil geht unabhängig von der Pause und lässt sie unberührt
	var kind := "robbe"
	if arena.power_ups.take_netzteil(w.peer_id):
		kind = "netzteil"
	elif grenade_cooldowns.get(w.peer_id, 0.0) > 0.0:
		return false
	arena.throw_grenade(_next_id, kind, w.position, grenade_target(w.position, aim), w.peer_id)
	_next_id += 1
	return true


## Wohin fliegt die Granate? Höchstens granate_reichweite von `from`, in der
## Arena; liegt der Punkt in einem Eisblock, der nächste freie Punkt auf dem
## Weg zurück zum Werfer.
func grenade_target(from: Vector2, aim: Vector2) -> Vector2:
	var reach := float(arena.get_setting("granate_reichweite", 420.0))
	var target: Vector2 = arena.map.clamp_point(aim)
	target = from + (target - from).limit_length(reach)
	var back := (from - target)
	var length := back.length()
	var step := 10.0
	var walked := 0.0
	while not arena.map.is_free(target) and walked < length:
		target += back.normalized() * step
		walked += step
	return target if walked < length else from


## Host: Walross w legt eine Falle unter sich. true = gelegt. Die älteste
## von mehr als falle_max Fallen verschwindet.
func try_place_trap(w: Walrus) -> bool:
	if trap_cooldowns.get(w.peer_id, 0.0) > 0.0:
		return false
	trap_cooldowns[w.peer_id] = float(arena.get_setting("falle_pause", 6.0))
	var mine: Array[int] = []
	for id in traps.keys():
		if traps[id]["owner"] == w.peer_id:
			mine.append(id)
	mine.sort() # IDs wachsen: die kleinste ist die älteste
	while mine.size() >= int(arena.get_setting("falle_max", 2)):
		arena.remove_trap(mine.pop_front(), false)
	arena.place_trap(_next_id, w.position, w.peer_id)
	_next_id += 1
	return true


func _tick_grenades(delta: float) -> void:
	for id in grenades.keys():
		var g: Dictionary = grenades[id]
		g["age"] = minf(g["age"] + delta, g["time"])
		g["pos"] = grenade_position(g)
		if g["age"] >= g["time"]:
			_explode(id, g)


## Explosion: alle lebenden Walrosse im Radius (auch hinter Wänden), Schaden
## von Mitte → Rand, Stoß vom Mittelpunkt weg. Der Werfer nimmt halben Schaden.
func _explode(id: int, g: Dictionary) -> void:
	var center: Vector2 = g["to"]
	var netzteil: bool = g["kind"] == "netzteil"
	var prefix := "netzteil" if netzteil else "granate"
	var radius := float(arena.get_setting(prefix + "_radius", 190.0 if netzteil else 110.0))
	var near := float(arena.get_setting(prefix + "_schaden_mitte", 60.0 if netzteil else 35.0))
	var far := float(arena.get_setting(prefix + "_schaden_rand", 25.0 if netzteil else 15.0))
	var push := float(arena.get_setting(prefix + "_stoss", 500.0 if netzteil else 350.0))
	var owner_id: int = g["owner"]
	arena.explode_grenade(id, g["kind"], center)
	for w: Walrus in arena.herd.get_alive_walruses():
		var offset := w.position - center
		var dist := offset.length()
		if dist > radius + WALRUS_RADIUS:
			continue
		var amount := lerpf(near, far, clampf(dist / radius, 0.0, 1.0))
		if w.peer_id == owner_id:
			amount *= 0.5
		var dir := offset.normalized() if dist > 0.1 else Vector2.RIGHT
		w.receive_push(dir * push, owner_id)
		arena.deal_damage(w, amount, owner_id, "Netzteil" if netzteil else "Robben-Granate")
		if netzteil:
			arena.power_ups.short_circuit(w.peer_id)


func _tick_traps(delta: float) -> void:
	var lifetime := float(arena.get_setting("falle_lebensdauer", 25.0))
	var armed_at := float(arena.get_setting("falle_scharf", 1.0))
	var reach := float(arena.get_setting("falle_radius", 34.0))
	for id in traps.keys():
		var t: Dictionary = traps[id]
		t["age"] += delta
		if t["age"] >= lifetime:
			arena.remove_trap(id, false)
			continue
		if t["age"] < armed_at:
			continue
		for w: Walrus in arena.herd.get_alive_walruses():
			if w.peer_id == t["owner"] or w.position.distance_to(t["pos"]) > reach:
				continue
			arena.deal_damage(w, float(arena.get_setting("falle_schaden", 25.0)), t["owner"], "Eiszapfen-Falle")
			w.slip(float(arena.get_setting("falle_rutschen", 1.2)), t["owner"])
			arena.remove_trap(id, true)
			break


## Host: Schüsse anderer Schützen im Umkreis löschen (Schallwelle des
## Brüll-Supers). Gibt die Zahl der gelöschten Schüsse zurück.
func clear_shots_near(center: Vector2, radius: float, owner_id: int) -> int:
	var count := 0
	for id in shots.keys():
		var shot: Dictionary = shots[id]
		if shot["owner"] != owner_id and shot["pos"].distance_to(center) <= radius:
			arena.remove_shot(id, shot["pos"], false)
			count += 1
	return count


## Host: gegnerische Granaten und Fallen im Umkreis löschen (Schallwelle).
## Gibt die Zahl der gelöschten Dinge zurück.
func clear_bombs_near(center: Vector2, radius: float, owner_id: int) -> int:
	var count := 0
	for id in grenades.keys():
		var g: Dictionary = grenades[id]
		if g["owner"] != owner_id and g["pos"].distance_to(center) <= radius:
			arena.explode_grenade(id, "aus", g["pos"])
			count += 1
	for id in traps.keys():
		var t: Dictionary = traps[id]
		if t["owner"] != owner_id and t["pos"].distance_to(center) <= radius:
			arena.remove_trap(id, false)
			count += 1
	return count


## Erster Kontakt der Strecke a → b mit dem Kreis (Mitte c, Radius r) als
## Anteil 0..1; -1 = kein Kontakt. Liegt a schon im Kreis: 0.
static func segment_circle(a: Vector2, b: Vector2, c: Vector2, r: float) -> float:
	var d := b - a
	var f := a - c
	var cc := f.dot(f) - r * r
	if cc <= 0.0:
		return 0.0
	var aa := d.dot(d)
	if aa < 0.000001:
		return -1.0
	var bb := 2.0 * f.dot(d)
	var disc := bb * bb - 4.0 * aa * cc
	if disc < 0.0:
		return -1.0
	var t := (-bb - sqrt(disc)) / (2.0 * aa)
	return t if t >= 0.0 and t <= 1.0 else -1.0


# ---------------------------------------------------------------------------
# Alle PCs
# ---------------------------------------------------------------------------

func add_shot(id: int, start: Vector2, velocity: Vector2, owner_id: int) -> void:
	shots[id] = {"start": start, "velocity": velocity, "owner": owner_id, "age": 0.0, "pos": start}


func remove_shot(id: int) -> void:
	shots.erase(id)


func add_grenade(id: int, kind: String, from: Vector2, to: Vector2, owner_id: int) -> void:
	grenades[id] = {"from": from, "to": to, "owner": owner_id, "kind": kind, "age": 0.0,
		"time": maxf(float(arena.get_setting("netzteil_zuender", 1.5) if kind == "netzteil"
			else arena.get_setting("granate_flugzeit", 0.8)), 0.05), "pos": from}
	if kind != "netzteil":
		grenade_cooldowns[owner_id] = float(arena.get_setting("granate_pause", 5.0))


## Granate weg: explodiert (kind "robbe") oder gelöscht (kind "aus").
func remove_grenade(id: int) -> void:
	grenades.erase(id)


func add_trap(id: int, pos: Vector2, owner_id: int) -> void:
	traps[id] = {"pos": pos, "owner": owner_id, "age": 0.0}
	trap_cooldowns[owner_id] = float(arena.get_setting("falle_pause", 6.0))


func remove_trap(id: int) -> void:
	traps.erase(id)


## Punkt am Boden, über dem die Granate gerade ist.
static func grenade_position(g: Dictionary) -> Vector2:
	return g["from"].lerp(g["to"], clampf(g["age"] / g["time"], 0.0, 1.0))


## Höhe des Bogens (Pixel) bei Flugfortschritt 0..1.
static func arc_height(progress: float) -> float:
	return ARC_HEIGHT * 4.0 * progress * (1.0 - progress)


## Wie lange noch Pause? (0 = bereit)
func cooldown_left(kind: String, peer_id: int) -> float:
	var d: Dictionary = grenade_cooldowns if kind == "granate" else trap_cooldowns
	return d.get(peer_id, 0.0)


func _count_down(delta: float) -> void:
	for d in [grenade_cooldowns, trap_cooldowns]:
		for id in d:
			d[id] = maxf(d[id] - delta, 0.0)


## Clients: Flugbahn selbst weiterrechnen (der Host meldet das Ende).
func advance(delta: float) -> void:
	var limit := max_age()
	for id in shots.keys():
		var shot: Dictionary = shots[id]
		shot["age"] += delta
		shot["pos"] = shot["start"] + shot["velocity"] * minf(shot["age"], limit)
		if shot["age"] > limit + 1.0:
			shots.erase(id) # Sicherheitsnetz, falls das Ende nie ankommt
	_count_down(delta)
	for id in grenades.keys():
		var g: Dictionary = grenades[id]
		g["age"] += delta
		g["pos"] = grenade_position(g)
		if g["age"] > g["time"] + 1.0:
			grenades.erase(id) # Sicherheitsnetz
	var lifetime := float(arena.get_setting("falle_lebensdauer", 25.0))
	for id in traps.keys():
		traps[id]["age"] += delta
		if traps[id]["age"] > lifetime + 1.0:
			traps.erase(id) # Sicherheitsnetz


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if arena == null:
		return
	var radius := shot_radius()
	for t in traps.values():
		_draw_trap(t)
	for g in grenades.values():
		_draw_grenade(g)
	for shot in shots.values():
		_draw_fish(shot["pos"], shot["velocity"].angle(), radius, Network.player_color(shot["owner"]))


## Eiszapfen-Falle: Zacken im Eis. Der Besitzer sieht sie deutlich, Gegner
## nur blass; vor dem Scharfwerden blinkt sie.
func _draw_trap(t: Dictionary) -> void:
	var mine: bool = t["owner"] == Network.my_id()
	var armed: bool = t["age"] >= float(arena.get_setting("falle_scharf", 1.0))
	var alpha := 0.9 if mine else 0.18
	if not armed:
		alpha *= 0.4 + 0.3 * sin(t["age"] * 30.0)
	var col := Color(0.7, 0.9, 1.0, alpha)
	var edge := Color(Network.player_color(t["owner"]), alpha)
	var pos: Vector2 = t["pos"]
	draw_circle(pos, 20.0, Color(0.6, 0.85, 1.0, alpha * 0.3))
	for i in 5:
		var a := TAU * i / 5.0 + 0.3
		var base := pos + Vector2.from_angle(a) * 9.0
		var side := Vector2.from_angle(a + PI / 2.0) * 4.5
		draw_colored_polygon(PackedVector2Array([base - side, base + side,
			pos + Vector2.from_angle(a) * 24.0]), col)
	draw_arc(pos, 20.0, 0.0, TAU, 24, edge, 1.5, true)


## Fliegende Granate: Schatten am Boden, die Kugel im Bogen darüber, dazu
## der Rand der Explosion, damit man weiß, wohin man laufen muss.
func _draw_grenade(g: Dictionary) -> void:
	var progress: float = clampf(g["age"] / g["time"], 0.0, 1.0)
	var ground: Vector2 = g["pos"]
	var lifted := ground + Vector2(0, -arc_height(progress))
	var col := Network.player_color(g["owner"])
	var netzteil: bool = g["kind"] == "netzteil"
	var blast := float(arena.get_setting("netzteil_radius", 190.0) if netzteil
		else arena.get_setting("granate_radius", 110.0))
	draw_arc(g["to"], blast, 0.0, TAU, 48, Color(col, 0.25 + 0.3 * progress), 2.0, true)
	draw_circle(ground, 9.0, Color(0, 0, 0, 0.3))
	if netzteil:
		_draw_netzteil(lifted, col, g["age"])
		return
	draw_circle(lifted, 12.0, Color(0.35, 0.3, 0.28))
	draw_circle(lifted + Vector2(-3, -3), 4.0, Color(0.6, 0.55, 0.5))
	draw_arc(lifted, 12.0, 0.0, TAU, 20, col, 2.5, true)


## Qualmender Kasten mit Lüfter, Funken und Blitz.
func _draw_netzteil(pos: Vector2, col: Color, age: float) -> void:
	var box := Rect2(pos + Vector2(-15, -11), Vector2(30, 22))
	draw_rect(box, Color(0.3, 0.32, 0.36))
	draw_rect(box, col, false, 2.5)
	draw_circle(pos, 7.0, Color(0.15, 0.15, 0.18))
	var spin := age * 25.0
	for i in 3:
		var a := spin + i * TAU / 3.0
		draw_line(pos, pos + Vector2.from_angle(a) * 6.5, Color(0.7, 0.75, 0.8), 2.0)
	for i in 3:
		var puff := pos + Vector2(sin(age * 6.0 + i * 2.0) * 5.0, -16.0 - i * 9.0 - fmod(age * 20.0, 9.0))
		draw_circle(puff, 4.0 + i, Color(0.25, 0.25, 0.28, 0.5 - i * 0.12))
	if fmod(age, 0.2) < 0.1:
		var a := age * 50.0
		var p := pos + Vector2.from_angle(a) * 13.0
		draw_polyline(PackedVector2Array([p, p + Vector2(4, -6), p + Vector2(-2, -3), p + Vector2(3, -11)]),
			Color(1.0, 0.95, 0.4), 2.0)


## Ein fliegender Fisch: silbriger Körper, Schwanzflosse, Auge – der Rand in
## der Farbe des Schützen.
func _draw_fish(pos: Vector2, angle: float, radius: float, owner_color: Color) -> void:
	var xf := Transform2D(angle, pos)
	draw_set_transform_matrix(xf)
	var body := PackedVector2Array()
	for i in 16:
		var a := TAU * i / 16.0
		body.append(Vector2(cos(a) * radius * 1.5, sin(a) * radius * 0.75))
	var tail := PackedVector2Array([Vector2(-radius * 1.2, 0), Vector2(-radius * 2.3, -radius * 0.9),
		Vector2(-radius * 2.3, radius * 0.9)])
	draw_colored_polygon(tail, Color(0.55, 0.65, 0.75))
	draw_colored_polygon(body, Color(0.8, 0.86, 0.92))
	body.append(body[0])
	draw_polyline(body, owner_color, 2.5)
	draw_circle(Vector2(radius * 0.8, -radius * 0.15), radius * 0.18, Color(0.1, 0.1, 0.15))
	draw_set_transform_matrix(Transform2D.IDENTITY)
