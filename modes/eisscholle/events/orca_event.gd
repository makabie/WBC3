extends FloeEvent
## Orca-Angriff: Eine Rückenflosse taucht am Rand auf und kommt näher
## (Vorwarnung), dann springt der Orca und beißt ein rundes Stück Eis weg.
##
## params: { "island": int, "local": Vector2 } – Randpunkt relativ zum
## Inselmittelpunkt, die Flosse folgt also der treibenden Insel.
## Der Kern bleibt unzerstörbar; ab dem Sudden Death kommt kein Orca mehr.
## Auf Treibeis beißt er nur Ränder an, die nach außen zeigen.

const WARNING := 2.5
const BITE_RADIUS := 75.0
## So lange dauert der Sprung nach dem Biss (nur Anzeige)
const JUMP_TIME := 0.8
## Startabstand der Flosse vom Rand (px)
const FIN_DISTANCE := 120.0
## So viele Richtungen probiert der Host aus
const TRIES := 36
## Treibeis: Randpunkt muss mindestens so sehr nach außen zeigen (cos)
const OUTWARD_MIN := 0.6

const FIN_COLOR := Color(0.12, 0.13, 0.16)
const BELLY_COLOR := Color(0.95, 0.95, 0.95)

var _bitten := false


func can_start() -> bool:
	return not director.mode._sudden_death and not _find_target(0.0).is_empty()


func make_params() -> Dictionary:
	var target := _find_target(director.rng.randf() * TAU)
	return {"island": target.get("island", -1), "local": target.get("local", Vector2.ZERO)}


## Erster beißbarer Randpunkt, beginnend bei Richtung offset ({} = keiner).
func _find_target(offset: float) -> Dictionary:
	var floe: IceFloe = director.floe()
	for k in TRIES:
		var edge := floe.edge_point(offset + TAU * k / TRIES)
		if edge.is_empty() or floe.is_core(edge["pos"]):
			continue
		var drift: Variant = floe.islands[edge["island"]].get("drift")
		if drift is Vector2 and drift.dot(edge["local"].normalized()) < OUTWARD_MIN:
			continue # Treibeis: nur außen liegende Ränder
		return edge
	return {}


func on_start() -> void:
	Sfx.play("orca", -2.0)


func tick_host(t: float, _delta: float) -> void:
	if _bitten or t < WARNING:
		return
	_bitten = true
	if director.mode._sudden_death:
		return # im Sudden Death beißt kein Orca mehr
	director.mode._bite.rpc(int(params["island"]), params["local"], BITE_RADIUS)


func duration() -> float:
	return WARNING + JUMP_TIME


## Randpunkt in Weltkoordinaten (folgt der Insel).
func edge_position() -> Vector2:
	var floe: IceFloe = director.floe()
	var island := int(params.get("island", -1))
	var center: Vector2 = floe.islands[island]["center"] if island >= 0 and island < floe.islands.size() else Vector2.ZERO
	return center + params.get("local", Vector2.ZERO)


func _outward() -> Vector2:
	var local: Vector2 = params.get("local", Vector2.ZERO)
	return local.normalized() if local.length() > 0.1 else Vector2.UP


func _draw() -> void:
	var t := time()
	var edge := edge_position()
	var out := _outward()
	if t < WARNING:
		# Rückenflosse kommt im Zickzack auf den Rand zu
		var k := t / WARNING
		var side := out.orthogonal() * sin(t * 5.0) * 18.0 * (1.0 - k)
		var pos := edge + out * lerpf(FIN_DISTANCE, 12.0, k) + side
		_draw_wake(pos, out)
		draw_colored_polygon(PackedVector2Array([pos + out.orthogonal() * 12.0, pos - out.orthogonal() * 12.0,
			pos + out * 6.0 + Vector2(0, -30)]), FIN_COLOR)
		# Warnkreis: hier wird gebissen
		draw_arc(edge, BITE_RADIUS, 0, TAU, 48, Color(1, 0.3, 0.2, 0.25 + 0.25 * sin(t * 12.0)), 3.0)
		return
	# Sprung: Orca steigt über dem Biss auf und taucht wieder ab
	var j := clampf((t - WARNING) / JUMP_TIME, 0.0, 1.0)
	var height := sin(j * PI) * 70.0
	var body := edge + out * lerpf(30.0, -30.0, j) + Vector2(0, -height)
	draw_circle(edge, BITE_RADIUS * (0.6 + 0.6 * j), Color(1, 1, 1, 0.5 * (1.0 - j)))
	draw_set_transform(body, out.angle() + PI, Vector2(1.0, 0.55))
	draw_circle(Vector2.ZERO, 46.0, FIN_COLOR)
	draw_circle(Vector2(8, 14), 26.0, BELLY_COLOR)
	draw_circle(Vector2(26, -12), 7.0, BELLY_COLOR)
	draw_set_transform(Vector2.ZERO, 0.0)


func _draw_wake(pos: Vector2, out: Vector2) -> void:
	for i in 3:
		draw_arc(pos + out * (10.0 + i * 12.0), 16.0 + i * 8.0, out.angle() - 0.9, out.angle() + 0.9,
			12, Color(1, 1, 1, 0.35 - i * 0.1), 2.0)
