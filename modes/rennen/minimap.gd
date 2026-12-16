class_name Minimap
extends Control
## Minikarte unten rechts: die Streckenlinie und je Walross ein farbiger Punkt,
## das eigene größer. Liegt in einem CanvasLayer; liest nur den Zustand des
## Modus – läuft auf allen PCs gleich.

## Größe der Karte (Pixel) und Abstand zum Fensterrand
const BOX := Vector2(230, 170)
const MARGIN := Vector2(16, 70)

var mode: Node = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	if mode == null or mode.track == null or mode.track.length <= 0.0:
		return
	var bounds: Rect2 = mode.track.bounds
	var scale := minf(BOX.x / bounds.size.x, BOX.y / bounds.size.y)
	var origin := size - MARGIN - BOX + (BOX - bounds.size * scale) / 2.0
	draw_rect(Rect2(size - MARGIN - BOX - Vector2(8, 8), BOX + Vector2(16, 16)), Color(0.05, 0.1, 0.18, 0.55))
	var line := PackedVector2Array()
	for p in mode.track.line_points():
		line.append(origin + (p - bounds.position) * scale)
	if line.size() > 1:
		line.append(line[0])
		draw_polyline(line, Color(0.85, 0.93, 1.0, 0.9), 4.0)
	if mode.herd == null:
		return
	var me := Network.my_id()
	for w: Walrus in mode.herd.walruses.values():
		if w.peer_id == me or not w.alive:
			continue
		draw_circle(origin + (w.position - bounds.position) * scale, 4.0, w.color)
	var mine: Walrus = mode.herd.get_walrus(me)
	if mine and mine.alive:
		var at := origin + (mine.position - bounds.position) * scale
		draw_circle(at, 8.0, Color.WHITE)
		draw_circle(at, 6.0, mine.color)
