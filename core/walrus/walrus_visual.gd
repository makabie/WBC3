extends Node2D
## Grafik eines Walrosses im Match. Gezeichnet wird in WalrusPainter (dieselbe
## Zeichnung nutzt auch die Vorschau auf der Seite „Mein Walross“).
## Den Skin (Hut, Brille, Foto …) fragen wir bei jedem Zeichnen neu bei Extras ab –
## so wirken spät eingetroffene Daten sofort.
## Aktive Power-ups (Blubber-Ring, Spikes, Megafon) zeichnen wir hier dazu –
## sie gehören zum Match, nicht zum Aussehen.

const BODY_RADIUS := WalrusPainter.BODY_RADIUS
const BLUBBER_COLOR := Color(1.0, 0.82, 0.55)
const SPIKES_COLOR := Color(0.55, 0.6, 0.68)
const MEGAPHONE_COLOR := Color(1.0, 0.35, 0.25)
const BRAKED_COLOR := Color(0.55, 0.82, 1.0)

@onready var walrus: Walrus = get_parent()


func _ready() -> void:
	# Foto als Gesicht: Mipmaps gegen Flimmern, wenn die Kamera weit herauszoomt
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS


func _draw() -> void:
	if not walrus.alive:
		return
	var flags := walrus.flags
	var t := Time.get_ticks_msec() / 1000.0
	if flags & Walrus.FLAG_SPIKES:
		_draw_spikes()
	if flags & Walrus.FLAG_BRAKED:
		_draw_braked(t)
	if flags & Walrus.FLAG_BLUBBER:
		# Dicke Speckschicht: weicher, leicht pulsierender Ring unter dem Körper
		var r := BODY_RADIUS + 9.0 + sin(t * 5.0) * 1.5
		draw_circle(Vector2.ZERO, r, Color(BLUBBER_COLOR, 0.35))
		draw_arc(Vector2.ZERO, r, 0, TAU, 32, Color(BLUBBER_COLOR, 0.9), 3.0, true)
	if walrus.painter.is_valid():
		walrus.painter.call(self, walrus) # Modus zeichnet selbst (z. B. der Eisbär)
	else:
		WalrusPainter.draw_walrus(self, Transform2D.IDENTITY, walrus.color, walrus.facing, flags,
			t, Extras.get_look(walrus.peer_id))
	if flags & Walrus.FLAG_MEGAPHONE:
		_draw_megaphone(Vector2(BODY_RADIUS + 6.0, -BODY_RADIUS - 6.0), t)


## Spikes: Zacken rund um den Körper.
func _draw_spikes() -> void:
	var count := 12
	for i in count:
		var a := TAU * i / count
		var dir := Vector2.from_angle(a)
		var side := dir.orthogonal() * 5.0
		var base := dir * (BODY_RADIUS + 1.0)
		draw_colored_polygon(PackedVector2Array([base + side, base - side, dir * (BODY_RADIUS + 11.0)]), SPIKES_COLOR)


## Megafon: kleiner Trichter neben dem Kopf, mit Schallbögen.
func _draw_megaphone(at: Vector2, t: float) -> void:
	draw_colored_polygon(PackedVector2Array([at + Vector2(-7, -3), at + Vector2(-7, 3),
		at + Vector2(6, 8), at + Vector2(6, -8)]), MEGAPHONE_COLOR)
	draw_rect(Rect2(at + Vector2(-11, -2), Vector2(4, 4)), MEGAPHONE_COLOR.darkened(0.3))
	var pulse := 0.5 + 0.5 * sin(t * 8.0)
	for i in 2:
		draw_arc(at + Vector2(6, 0), 6.0 + i * 5.0, -0.8, 0.8, 8, Color(1, 1, 1, 0.5 + 0.4 * pulse), 2.0)


## Gebremst: eisblauer Ring mit Schallbögen, die nach innen zucken.
func _draw_braked(t: float) -> void:
	var r := BODY_RADIUS + 14.0
	draw_circle(Vector2.ZERO, r, Color(BRAKED_COLOR, 0.22))
	draw_arc(Vector2.ZERO, r, 0, TAU, 32, Color(BRAKED_COLOR, 0.95), 3.0, true)
	var pulse := 0.5 + 0.5 * sin(t * 12.0)
	for i in 3:
		var a := TAU * i / 3.0 + t * 2.0
		draw_arc(Vector2.ZERO, r + 6.0 + pulse * 5.0, a - 0.35, a + 0.35, 8, Color(1, 1, 1, 0.55 + 0.35 * pulse), 2.5, true)
