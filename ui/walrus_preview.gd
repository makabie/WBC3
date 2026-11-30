class_name WalrusPreview
extends Control
## Live-Vorschau des eigenen Walrosses (Seite „Mein Walross“).
## Zeichnet mit WalrusPainter – also genau wie im Match, nur größer.

const ZOOM := 2.6


func _ready() -> void:
	custom_minimum_size = Vector2(240, 240)
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	Extras.changed.connect(func(_id, _key): queue_redraw())
	Network.players_changed.connect(queue_redraw)


func _process(_delta: float) -> void:
	# Leicht hin und her drehen, damit man Hut und Brille von allen Seiten sieht
	if is_visible_in_tree():
		queue_redraw()


func _draw() -> void:
	draw_circle(size / 2, minf(size.x, size.y) / 2 - 4, Color(0.9, 0.96, 1.0))
	var t := Time.get_ticks_msec() / 1000.0
	var facing := -PI / 2 + sin(t * 0.8) * 0.5
	var base := Transform2D(0.0, Vector2(ZOOM, ZOOM), 0.0, size / 2 - Vector2(0, 6))
	WalrusPainter.draw_walrus(self, base, own_color(), facing, Walrus.FLAG_ALIVE, t,
		Extras.get_look(Network.my_id()))


## Eigene Farbe: im Netz die vom Host vergebene, sonst die Wunschfarbe.
static func own_color() -> Color:
	if Network.players.has(Network.my_id()):
		return Network.player_color(Network.my_id())
	var wish := Network.color_wish()
	return Network.PLAYER_COLORS[wish if wish >= 0 else 0]
