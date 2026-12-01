class_name PlayerPortrait
extends Control
## Porträt eines Spielers (Siegerehrung) – die einzige Stelle außerhalb von
## Match und Vorschau, die Gesichter zeichnet.
##
## Ist der Spieler noch verbunden (Peer-ID und Name passen), zeigt es sein
## Walross mit Foto und Zubehör aus den Extras. Sonst ein gezeichnetes Walross
## in seiner Spielerfarbe.

## Farbe des Hintergrund-Kreises.
const BACKGROUND := Color(0.9, 0.96, 1.0)

var peer_id := 0
var player_name := ""
var color_index := 0


## Porträt für eine Zeile der Abend-Wertung (siehe Evening.ranking()).
static func for_row(row: Dictionary, side: float) -> PlayerPortrait:
	var portrait := PlayerPortrait.new()
	portrait.peer_id = int(row.get("peer_id", 0))
	portrait.player_name = str(row.get("name", ""))
	portrait.color_index = int(row.get("color", 0))
	portrait.custom_minimum_size = Vector2(side, side)
	return portrait


func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## Ist der Spieler noch da? Nur dann gibt es Foto und Zubehör.
func is_connected_player() -> bool:
	return Network.players.has(peer_id) \
		and str(Network.players[peer_id]["name"]).to_lower() == player_name.to_lower()


func get_look() -> WalrusLook:
	return Extras.get_look(peer_id) if is_connected_player() else null


func get_color() -> Color:
	return Network.PLAYER_COLORS[posmod(color_index, Network.PLAYER_COLORS.size())]


func _draw() -> void:
	var side := minf(size.x, size.y)
	draw_circle(size / 2, side / 2 - 2, BACKGROUND)
	draw_arc(size / 2, side / 2 - 2, 0, TAU, 48, get_color(), 4.0, true)
	# Das Walross ist ~85 px groß (ohne Stoßzähne), Blick nach oben.
	var zoom := side / 85.0
	var base := Transform2D(0.0, Vector2(zoom, zoom), 0.0, size / 2 + Vector2(0, side * 0.1))
	WalrusPainter.draw_walrus(self, base, get_color(), -PI / 2, Walrus.FLAG_ALIVE, 0.0, get_look())
