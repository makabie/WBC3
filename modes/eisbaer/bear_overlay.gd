extends Node2D
## Anzeige über den Walrossen (z_index 5): in den ersten Sekunden „EISBÄR“
## samt Pfeil über dem Bären (der Text in der Bildmitte ginge im Countdown
## unter). Liest nur den Zustand des Modus – läuft auf allen PCs gleich.

## So lange (Sekunden Rundenzeit) zeigt der Pfeil auf den Bären
const SHOW_TIME := 6.0

@onready var mode: Node = get_parent()


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if mode == null or mode.herd == null or mode.bear_id == 0 or mode.finished:
		return
	if mode.elapsed >= SHOW_TIME:
		return
	var bear: Walrus = mode.herd.get_walrus(mode.bear_id)
	if bear == null or not bear.alive:
		return
	var t := Time.get_ticks_msec() / 1000.0
	var bob := sin(t * 6.0) * 5.0
	var tip := bear.position + Vector2(0, -62.0 + bob)
	draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-12, -18), tip + Vector2(12, -18)]),
		Color(1, 0.3, 0.25))
	var font := ThemeDB.fallback_font
	var text := "EISBÄR"
	var size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 28)
	var at := tip + Vector2(-size.x / 2.0, -26.0)
	draw_string_outline(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, 8, Color.BLACK)
	draw_string(font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, 28, Color(1, 0.3, 0.25))
