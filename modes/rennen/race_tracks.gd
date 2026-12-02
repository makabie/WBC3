class_name RaceTracks
extends RefCounted
## Die Rennstrecken – reine Daten, kein Zufall (wie FloeLayouts).
##
## Eine Strecke ist eine geschlossene Mittellinie (Kontrollpunkte in
## Fahrtrichtung, gegen den Uhrzeigersinn auf dem Bildschirm) mit einer Breite.
## RaceTrack macht daraus die Kurve, das Bild und auf dem Host die Wände.
## Die Startlinie liegt beim ersten Kontrollpunkt (s = 0); davor liegt eine
## gerade Strecke für die Startaufstellung.

const GLETSCHERRING := "gletscherring"


## IDs aller Strecken.
static func ids() -> Array[String]:
	return [GLETSCHERRING]


## Gibt es diese Strecke?
static func has_track(id: String) -> bool:
	return ids().has(id)


## Beschreibung einer Strecke: { "id", "name", "width", "points" }.
## Unbekannte IDs liefern den Gletscherring.
static func get_def(_id: String) -> Dictionary:
	return {
		"id": GLETSCHERRING,
		"name": "Gletscherring",
		"width": 320.0,
		"points": PackedVector2Array([
			Vector2(300, 650), Vector2(900, 650), Vector2(1300, 250),
			Vector2(1250, -300), Vector2(800, -600), Vector2(200, -420),
			Vector2(-300, -620), Vector2(-900, -600), Vector2(-1300, -200),
			Vector2(-1300, 300), Vector2(-900, 650), Vector2(-300, 650),
		]),
	}
