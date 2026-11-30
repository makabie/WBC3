extends Node2D
## Zeichnet die Geister-Möwen (halb durchsichtig, über allem).

@onready var mode: Node = get_parent()


func _draw() -> void:
	var t := Time.get_ticks_msec() / 1000.0
	for id in mode.gulls:
		var pos: Vector2 = mode.gulls[id]["pos"]
		var col := Network.player_color(id)
		var flap := sin(t * 10.0 + id % 7) * 8.0
		var ghost := Color(1, 1, 1, 0.75)
		# Schatten auf dem Eis
		draw_circle(pos + Vector2(10, 40), 10.0, Color(0, 0, 0, 0.15))
		# Flügel (V-Form) und Körper
		draw_polyline(PackedVector2Array([pos + Vector2(-30, -6 + flap), pos + Vector2(-12, 2),
			pos, pos + Vector2(12, 2), pos + Vector2(30, -6 + flap)]), ghost, 5.0)
		draw_circle(pos, 8.0, ghost)
		draw_circle(pos, 4.0, col)
		# Schnabel
		draw_colored_polygon(PackedVector2Array([pos + Vector2(-3, 6), pos + Vector2(3, 6), pos + Vector2(0, 12)]),
			Color(1, 0.7, 0.2, 0.8))
		# Bereit-Anzeige: kleiner Fisch über der Möwe
		if mode.gulls[id]["cooldown"] <= 0.0:
			draw_circle(pos + Vector2(0, -18), 4.0, Color(1, 0.55, 0.2, 0.9))
		draw_string(ThemeDB.fallback_font, pos + Vector2(-60, -26), Network.player_name(id),
			HORIZONTAL_ALIGNMENT_CENTER, 120, 14, Color(col, 0.8))
