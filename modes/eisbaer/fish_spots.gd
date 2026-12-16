extends Node2D
## Zeichnet die Fische des Eisfelds (unter den Walrossen): silberblau mit
## hellem Schein, damit sie nicht wie die Rutsch-Fische der Eisscholle
## aussehen.

@onready var mode: Node = get_parent()


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var t := Time.get_ticks_msec() / 1000.0
	for id in mode.fish:
		var pos: Vector2 = mode.fish[id]
		var bob := sin(t * 3.0 + id) * 2.0
		var body := Color(0.55, 0.78, 0.95)
		draw_circle(pos, 24.0 + sin(t * 4.0 + id) * 2.0, Color(0.8, 0.95, 1.0, 0.35))
		draw_set_transform(pos + Vector2(0, bob), sin(t * 2.0 + id) * 0.2)
		draw_colored_polygon(PackedVector2Array([Vector2(-14, 0), Vector2(-4, -7), Vector2(9, -5),
			Vector2(15, 0), Vector2(9, 5), Vector2(-4, 7)]), body)
		draw_colored_polygon(PackedVector2Array([Vector2(-12, 0), Vector2(-22, -8), Vector2(-22, 8)]),
			body.darkened(0.2))
		draw_line(Vector2(-6, -3), Vector2(8, -2), Color(1, 1, 1, 0.8), 2.0)
		draw_circle(Vector2(8, -1), 1.8, Color.BLACK)
		draw_set_transform(Vector2.ZERO, 0.0)
