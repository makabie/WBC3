extends Node2D
## Anzeige über den Walrossen (z_index 5): in den ersten Sekunden „EISBÄR“
## samt Pfeil über dem Bären (der Text in der Bildmitte ginge im Countdown
## unter), dazu Brüll-Reichweite, ein Punkt je nötigem Schrei und bei der
## Flucht Schweißtropfen mit blauem Ring. Liest nur den Zustand des Modus – läuft auf allen PCs gleich.

## So lange (Sekunden Rundenzeit) zeigt der Pfeil auf den Bären
const SHOW_TIME := 6.0

@onready var mode: Node = get_parent()


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if mode == null or mode.herd == null or mode.bear_id == 0 or mode.finished:
		return
	var bear: Walrus = mode.herd.get_walrus(mode.bear_id)
	if bear == null or not bear.alive:
		return
	var t := Time.get_ticks_msec() / 1000.0
	if mode.bear_state == mode.BearState.FLEE:
		_draw_flight(bear.position, t)
	else:
		_draw_roar_progress(bear.position)
	if mode.elapsed >= SHOW_TIME:
		return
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


## Reichweite als dezenter Kreis, darüber ein Punkt je nötigem Schrei in der
## Farbe des Schreiers. Während der Pause ist alles grau.
func _draw_roar_progress(at: Vector2) -> void:
	var immune: bool = mode.bear_state == mode.BearState.IMMUNE
	var ring := Color(0.55, 0.55, 0.6, 0.25) if immune else Color(1, 0.75, 0.2, 0.3)
	draw_arc(at, float(mode.get_setting("bruell_reichweite", 420.0)), 0.0, TAU, 96, ring, 2.0, true)
	var count: int = mode.roar_needed
	for i in count:
		var dot := at + Vector2((i - (count - 1) / 2.0) * 22.0, -50.0)
		var fill := Color(1, 1, 1, 0.35)
		if immune:
			fill = Color(0.6, 0.6, 0.65, 0.6)
		elif i < mode.roar_ids.size():
			fill = Network.player_color(mode.roar_ids[i])
		draw_circle(dot, 8.0, fill)
		draw_arc(dot, 8.0, 0.0, TAU, 20, Color(0, 0, 0, 0.6), 2.0, true)


func _draw_flight(at: Vector2, t: float) -> void:
	draw_arc(at, 48.0, 0.0, TAU, 48, Color(0.3, 0.6, 1.0, 0.85), 4.0, true)
	for i in 3:
		var drop := at + Vector2((i - 1) * 26.0, -58.0 + fmod(t * 40.0 + i * 11.0, 26.0))
		var blue := Color(0.45, 0.75, 1.0, 0.95)
		draw_circle(drop, 5.0, blue)
		draw_colored_polygon(PackedVector2Array([drop + Vector2(-4.5, -2), drop + Vector2(0, -14),
			drop + Vector2(4.5, -2)]), blue)
