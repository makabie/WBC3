extends Node2D
## Grafik eines Walrosses im Match. Gezeichnet wird in WalrusPainter (dieselbe
## Zeichnung nutzt auch die Vorschau auf der Seite „Mein Walross“).
## Den Skin (Hut, Brille, Foto …) fragen wir bei jedem Zeichnen neu bei Extras ab –
## so wirken spät eingetroffene Daten sofort.

const BODY_RADIUS := WalrusPainter.BODY_RADIUS

@onready var walrus: Walrus = get_parent()


func _ready() -> void:
	# Foto als Gesicht: Mipmaps gegen Flimmern, wenn die Kamera weit herauszoomt
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _draw() -> void:
	if not walrus.alive:
		return
	WalrusPainter.draw_walrus(self, Transform2D.IDENTITY, walrus.color, walrus.facing, walrus.flags,
		Time.get_ticks_msec() / 1000.0, Extras.get_look(walrus.peer_id))
