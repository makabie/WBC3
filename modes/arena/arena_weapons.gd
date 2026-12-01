class_name ArenaWeapons
extends Node2D
## Waffen der Battle-Cry-Arena. Paket 1: die Fisch-Kanone.
## Die Schallwelle des Brüll-Supers (arena_roar.gd) löscht gegnerische Schüsse.
##
## Host: try_fire() erzeugt Schüsse, tick() bewegt sie und prüft Treffer.
## Je Tick wird die ganze Strecke geprüft (nicht nur der Endpunkt), gegen
## Wände und Walrosse – der erste Kontakt zählt. Der Schütze trifft sich nie
## selbst.
## Alle PCs: Ein Schuss kostet je ein Paket beim Entstehen und beim
## Verschwinden (RPCs in arena.gd); dazwischen rechnet jeder PC die Bahn
## selbst aus Start, Tempo und Alter.

## Radius des Walross-Körpers (wie in walrus.tscn)
const WALRUS_RADIUS := 26.0

## Die Arena (Einstellungen, Karte, Schaden) – setzt arena.gd.
var arena: Node = null
## Schuss-ID → { "start", "velocity", "owner", "age", "pos" }
var shots: Dictionary = {}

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


## Clients: Flugbahn selbst weiterrechnen (der Host meldet das Ende).
func advance(delta: float) -> void:
	var limit := max_age()
	for id in shots.keys():
		var shot: Dictionary = shots[id]
		shot["age"] += delta
		shot["pos"] = shot["start"] + shot["velocity"] * minf(shot["age"], limit)
		if shot["age"] > limit + 1.0:
			shots.erase(id) # Sicherheitsnetz, falls das Ende nie ankommt


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var radius := shot_radius() if arena else 10.0
	for shot in shots.values():
		_draw_fish(shot["pos"], shot["velocity"].angle(), radius, Network.player_color(shot["owner"]))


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
