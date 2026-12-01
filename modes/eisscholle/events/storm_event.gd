extends FloeEvent
## Schneesturm: Nach kurzer Vorwarnung weht 8 Sekunden lang Wind in eine
## Zufallsrichtung und schiebt alle Walrosse. Man sieht nur noch die nähere
## Umgebung des eigenen Walrosses (Geister-Möwen sehen fast alles).
##
## params: { "angle": float } – Windrichtung.
## Die Sicht ist reine Anzeige; die Regeln bleiben beim Host.

const WARNING := 1.5
const WIND_TIME := 8.0
## Zieltempo des Windes (px/s)
const WIND_SPEED := 90.0
## So lange blendet der Sturm am Ende aus (nur Anzeige)
const FADE_OUT := 0.8
## Freie Sicht um das eigene Walross (px) und Breite des weichen Randes
const CLEAR_RADIUS := 170.0
const SOFT_EDGE := 110.0
## Deckkraft des Weiß: für Walrosse und für Möwen/Zuschauer
const ALPHA_WALRUS := 0.93
const ALPHA_LIGHT := 0.3
const SNOW_COLOR := Color(0.93, 0.96, 1.0)
const FLAKES := 140
## Ring aus so vielen Stücken, bis so weit hinaus (px)
const SEGMENTS := 48
const FAR := 5000.0
## Über allen Walrossen, unter den Möwen (z_index 20)
const LAYER := 15


func _ready() -> void:
	z_index = LAYER


func make_params() -> Dictionary:
	return {"angle": director.rng.randf() * TAU}


func on_start() -> void:
	Sfx.play("sturm", -3.0)


## Windrichtung (Einheitsvektor).
func direction() -> Vector2:
	return Vector2.from_angle(float(params.get("angle", 0.0)))


## Wind zur Zeit t (px/s) – null während der Vorwarnung und danach.
func wind_at(t: float) -> Vector2:
	return direction() * WIND_SPEED if t >= WARNING and t < WARNING + WIND_TIME else Vector2.ZERO


func tick_host(t: float, _delta: float) -> void:
	var wind := wind_at(t)
	for w in director.herd().get_alive_walruses():
		w.wind = wind


func stop_host() -> void:
	if director.herd() == null:
		return
	for w in director.herd().walruses.values():
		w.wind = Vector2.ZERO


func duration() -> float:
	return WARNING + WIND_TIME + FADE_OUT


## Stärke der Anzeige 0..1 (Einblenden während der Vorwarnung, Ausblenden am Ende).
func strength(t: float) -> float:
	if t < WARNING:
		return t / WARNING
	return clampf((duration() - t) / FADE_OUT, 0.0, 1.0)


func _draw() -> void:
	var t := time()
	var k := strength(t)
	if k <= 0.0:
		return
	var focus := Vector2.ZERO
	var alpha := ALPHA_LIGHT
	var me := Network.my_id() if Network.is_online() else 1
	var w: Walrus = director.herd().get_walrus(me) if director.herd() else null
	if w and w.alive:
		focus = w.position
		alpha = ALPHA_WALRUS
	elif director.mode.gulls.has(me):
		focus = director.mode.gulls[me]["pos"]
	alpha *= k
	# Weiß außerhalb der freien Sicht: Kreisring aus Vierecken (ein Polygon
	# kann kein Loch haben), innen mit weichem Übergang
	var clear := Color(SNOW_COLOR, 0.0)
	var snow := Color(SNOW_COLOR, alpha)
	var outer := CLEAR_RADIUS + SOFT_EDGE
	for i in SEGMENTS:
		var a := Vector2.from_angle(TAU * i / SEGMENTS)
		var b := Vector2.from_angle(TAU * (i + 1) / SEGMENTS)
		draw_polygon(PackedVector2Array([focus + a * CLEAR_RADIUS, focus + b * CLEAR_RADIUS,
			focus + b * outer, focus + a * outer]), PackedColorArray([clear, clear, snow, snow]))
		draw_colored_polygon(PackedVector2Array([focus + a * outer, focus + b * outer,
			focus + b * FAR, focus + a * FAR]), snow)
	# Flocken treiben mit dem Wind (immer gleich, damit nichts flackert)
	var dir := direction()
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	for i in FLAKES:
		var base := Vector2(rng.randf_range(-900, 900), rng.randf_range(-900, 900))
		var speed := rng.randf_range(160.0, 320.0)
		var p := base + dir * speed * t + dir.orthogonal() * sin(t * 2.0 + i) * 12.0
		p = Vector2(fposmod(p.x + 900.0, 1800.0) - 900.0, fposmod(p.y + 900.0, 1800.0) - 900.0)
		draw_circle(p, rng.randf_range(1.5, 3.5), Color(1, 1, 1, 0.8 * k))
