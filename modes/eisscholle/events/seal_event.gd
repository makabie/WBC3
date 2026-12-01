extends FloeEvent
## Robbenparade: Nach einer Ansage watscheln fünf Robben hintereinander auf
## gerader Bahn quer durch die Mitte. Wer im Weg steht, wird weggeschubst.
##
## params: { "angle": float, "length": float } – Laufrichtung und Länge der
## Bahn (von Wasser zu Wasser über die ganze Scholle).
## Robben sind keine Physik-Körper: Sie stoßen per receive_push(dv, 0), der
## letzte Schubser eines Walrosses bleibt also stehen.

const WARNING := 1.5
const COUNT := 5
## Tempo (px/s) und Abstand der Robben in der Reihe (px)
const SPEED := 130.0
const SPACING := 70.0
## Stoß und Mindestabstand zwischen zwei Stößen für dasselbe Walross
const PUSH := 260.0
const PUSH_COOLDOWN := 0.6
## Körperradius einer Robbe und eines Walrosses (core/walrus/walrus.tscn)
const SEAL_RADIUS := 22.0
const WALRUS_RADIUS := 26.0
## So weit draußen beginnt und endet die Bahn
const MARGIN := 80.0

const SEAL_COLOR := Color(0.55, 0.57, 0.62)
const SEAL_DARK := Color(0.38, 0.4, 0.45)

## Host: Peer-ID → Zeitpunkt (t) des letzten Stoßes
var _last_push: Dictionary = {}


func make_params() -> Dictionary:
	return {"angle": director.rng.randf() * TAU, "length": 2.0 * (director.floe().extent() + MARGIN)}


func on_start() -> void:
	Sfx.play("robbe", -4.0)


func direction() -> Vector2:
	return Vector2.from_angle(float(params.get("angle", 0.0)))


func _length() -> float:
	return float(params.get("length", 1000.0))


## Positionen aller Robben, die gerade unterwegs sind (Weltkoordinaten).
func seal_positions(t: float) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var walked := (t - WARNING) * SPEED
	var dir := direction()
	for i in COUNT:
		var s := walked - i * SPACING
		if s >= 0.0 and s <= _length():
			result.append(dir * (s - _length() / 2.0))
	return result


func tick_host(t: float, _delta: float) -> void:
	for seal in seal_positions(t):
		for w in director.herd().get_alive_walruses():
			var offset: Vector2 = w.position - seal
			if offset.length() > SEAL_RADIUS + WALRUS_RADIUS:
				continue
			if t - _last_push.get(w.peer_id, -INF) < PUSH_COOLDOWN:
				continue
			_last_push[w.peer_id] = t
			var away := offset.normalized() if offset.length() > 0.1 else direction().orthogonal()
			w.receive_push(away * PUSH, 0)


func duration() -> float:
	return WARNING + (_length() + (COUNT - 1) * SPACING) / SPEED


func _draw() -> void:
	var t := time()
	var dir := direction()
	if t < WARNING:
		# Vorwarnung: gestrichelte Bahn
		var a := 0.15 + 0.15 * sin(t * 10.0)
		var half := _length() / 2.0
		for i in int(_length() / 40.0):
			var p := dir * (-half + i * 40.0)
			draw_line(p, p + dir * 20.0, Color(1, 1, 1, a), 4.0)
		return
	var floe: IceFloe = director.floe()
	for i in seal_positions(t).size():
		var pos: Vector2 = seal_positions(t)[i]
		if floe.is_on_ice(pos):
			_draw_waddling(pos, dir, t + i * 0.4)
		else:
			_draw_swimming(pos, dir, t + i * 0.4)


## Auf dem Eis: watscheln (wackelt hin und her).
func _draw_waddling(pos: Vector2, dir: Vector2, t: float) -> void:
	var wobble := sin(t * 9.0) * 0.18
	draw_circle(pos + Vector2(4, 6), 18.0, Color(0, 0, 0, 0.15))
	draw_set_transform(pos, dir.angle() + wobble, Vector2(1.0, 0.7))
	draw_circle(Vector2(-8, 0), 20.0, SEAL_COLOR)
	draw_circle(Vector2(12, 0), 14.0, SEAL_COLOR)
	draw_colored_polygon(PackedVector2Array([Vector2(-26, 0), Vector2(-38, -10), Vector2(-38, 10)]), SEAL_DARK)
	draw_colored_polygon(PackedVector2Array([Vector2(0, 14), Vector2(-8, 26), Vector2(6, 18)]), SEAL_DARK)
	draw_colored_polygon(PackedVector2Array([Vector2(0, -14), Vector2(-8, -26), Vector2(6, -18)]), SEAL_DARK)
	draw_circle(Vector2(20, -5), 2.5, Color.BLACK)
	draw_circle(Vector2(20, 5), 2.5, Color.BLACK)
	draw_circle(Vector2(26, 0), 3.0, Color(0.15, 0.15, 0.15))
	draw_set_transform(Vector2.ZERO, 0.0)


## Im Wasser: nur der Kopf schaut heraus, Kreise im Wasser.
func _draw_swimming(pos: Vector2, dir: Vector2, t: float) -> void:
	for k in 2:
		var r := 16.0 + fposmod(t * 20.0 + k * 12.0, 24.0)
		draw_arc(pos, r, 0, TAU, 24, Color(1, 1, 1, 0.3 * (1.0 - (r - 16.0) / 24.0)), 2.0)
	draw_circle(pos + dir * 4.0, 12.0, SEAL_COLOR)
	draw_circle(pos + dir * 10.0 + dir.orthogonal() * 4.0, 2.0, Color.BLACK)
	draw_circle(pos + dir * 10.0 - dir.orthogonal() * 4.0, 2.0, Color.BLACK)
