extends Node2D
## Zeichnet die Fische auf dem Eis (unter den Walrossen).

@onready var mode: Node = get_parent()


func _draw() -> void:
	for f in mode.fish.values():
		var pos: Vector2 = f["pos"]
		var age: float = f["age"]
		var fall: float = clampf(age / mode.FISH_FALL_TIME, 0.0, 1.0)
		# Beim Fallen: Schatten wird größer, Fisch kommt von oben
		draw_circle(pos, 14.0 * fall, Color(0, 0, 0, 0.15))
		var p := pos + Vector2(0, -60.0 * (1.0 - fall))
		var col := Color(1, 0.55, 0.2)
		draw_set_transform(p, sin(age * 3.0) * 0.2)
		draw_colored_polygon(PackedVector2Array([Vector2(-16, 0), Vector2(-4, -8), Vector2(10, -6),
			Vector2(16, 0), Vector2(10, 6), Vector2(-4, 8)]), col)
		draw_colored_polygon(PackedVector2Array([Vector2(-14, 0), Vector2(-24, -9), Vector2(-24, 9)]), col.darkened(0.2))
		draw_circle(Vector2(9, -2), 2.0, Color.BLACK)
		draw_set_transform(Vector2.ZERO, 0.0)
