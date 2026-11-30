class_name RingEffect
extends Node2D
## Kurzer Effekt: sich ausbreitende Ringe (Battle-Cry-Druckwelle, Platscher).
## Löscht sich nach Ablauf selbst.

var max_radius := 150.0
var duration := 0.5
var color := Color.WHITE
var rings := 2
var width := 6.0
var _time := 0.0


## Bequemer Helfer: Effekt erzeugen und anhängen.
static func spawn(parent: Node, pos: Vector2, radius: float, col: Color,
		time: float = 0.5, ring_count: int = 2, line_width: float = 6.0) -> RingEffect:
	var fx := RingEffect.new()
	fx.position = pos
	fx.max_radius = radius
	fx.color = col
	fx.duration = time
	fx.rings = ring_count
	fx.width = line_width
	fx.z_index = 10
	parent.add_child(fx)
	return fx


func _process(delta: float) -> void:
	_time += delta
	if _time >= duration:
		queue_free()
	queue_redraw()


func _draw() -> void:
	var p := _time / duration
	for i in rings:
		var rp := clampf(p - i * 0.15, 0.0, 1.0)
		if rp <= 0.0:
			continue
		var c := color
		c.a *= 1.0 - rp
		draw_arc(Vector2.ZERO, max_radius * ease(rp, 0.4), 0, TAU, 48, c, width * (1.0 - rp * 0.5))
