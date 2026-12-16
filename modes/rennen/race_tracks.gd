class_name RaceTracks
extends RefCounted
## Die Rennstrecken – reine Daten, kein Zufall (wie FloeLayouts).
##
## Eine Strecke ist eine geschlossene Mittellinie (Kontrollpunkte in
## Fahrtrichtung, gegen den Uhrzeigersinn auf dem Bildschirm) mit einer Breite.
## RaceTrack macht daraus die Kurve, das Bild und auf dem Host die Wände.
## Die Startlinie liegt beim ersten Kontrollpunkt (s = 0); davor liegt eine
## gerade Strecke für die Startaufstellung.
##
## Hindernisse ("hazards") stehen mit Weg s und seitlichem Abstand lat
## (positiv = rechts, außen) in der Beschreibung:
##   icebergs  { s, lat, r }       fester Kreis, man prallt ab (r 40–80)
##   holes     { s, lat, r }       Wasserloch, Mitte darin = Sturz (r 50–90)
##   edges     { from, to, side }  offene Kante ohne Wand (side -1 innen, +1 außen)
##   ice       { from, to }        Blankeis, sehr rutschig
##   schools   { s, amp, period }  Fischschwarm, pendelt quer über die Bahn
## Bauregeln (tests/test_rennen.gd prüft sie): Länge 5000–8000 px, Kurvenradius
## mindestens 260 px, getrennte Streckenteile mindestens Breite + 140 px
## auseinander, neben jedem Eisberg und Loch auf einer Seite mindestens 130 px
## frei, 520 px gerade vor der Startlinie, dort und bis 200 px danach keine
## Hindernisse, Zielscholle auf keinem Streckenteil.

const GLETSCHERRING := "gletscherring"
const ROBBENBUCHT := "robbenbucht"
const EISBERGPASS := "eisbergpass"
## Lobby-Wert: jedes Rennen wird eine der Strecken ausgelost
const ZUFALL := "zufall"


## IDs aller Strecken.
static func ids() -> Array[String]:
	return [GLETSCHERRING, ROBBENBUCHT, EISBERGPASS]


## Gibt es diese Strecke?
static func has_track(id: String) -> bool:
	return ids().has(id)


## Lobby-Wert → Strecke: bekannte IDs bleiben, „zufall“ (und alles Unbekannte)
## wird mit `roll` ausgelost. Der Host würfelt, nicht diese Funktion.
static func resolve(value: String, roll: int) -> String:
	if has_track(value):
		return value
	return ids()[posmod(roll, ids().size())]


## Beschreibung einer Strecke: { "id", "name", "width", "points", "hazards" }.
## Unbekannte IDs liefern den Gletscherring.
static func get_def(id: String) -> Dictionary:
	match id:
		ROBBENBUCHT:
			return _robbenbucht()
		EISBERGPASS:
			return _eisbergpass()
	return _gletscherring()


## Einsteigerstrecke: ein Ring ohne Wasser, dazu 2 Eisberge und 1 Fischschwarm.
static func _gletscherring() -> Dictionary:
	return {
		"id": GLETSCHERRING,
		"name": "Gletscherring",
		"width": 320.0,
		"points": PackedVector2Array([
			Vector2(300, 650), Vector2(900, 650), Vector2(1300, 250),
			Vector2(1250, -300), Vector2(800, -600), Vector2(200, -470),
			Vector2(-300, -620), Vector2(-900, -600), Vector2(-1300, -200),
			Vector2(-1300, 300), Vector2(-900, 650), Vector2(-300, 650),
		]),
		"hazards": {
			"icebergs": [{"s": 1700.0, "lat": -70.0, "r": 55.0}, {"s": 4300.0, "lat": 75.0, "r": 55.0}],
			"schools": [{"s": 3000.0, "amp": 110.0, "period": 3.2}],
		},
	}


static func _robbenbucht() -> Dictionary:
	return {
		"id": ROBBENBUCHT,
		"name": "Robbenbucht",
		"width": 380.0,
		"points": PackedVector2Array([
			Vector2(200, 650), Vector2(800, 650), Vector2(1350, 450),
			Vector2(1500, -50), Vector2(1250, -550), Vector2(700, -700),
			Vector2(200, -600), Vector2(-300, -450), Vector2(-800, -600),
			Vector2(-1300, -500), Vector2(-1500, -100), Vector2(-1400, 350),
			Vector2(-1000, 650), Vector2(-400, 650),
		]),
		"hazards": {
			"holes": [{"s": 1900.0, "lat": -60.0, "r": 70.0}, {"s": 5900.0, "lat": 70.0, "r": 70.0}],
			"edges": [{"from": 2500.0, "to": 3200.0, "side": 1}, {"from": 4200.0, "to": 4900.0, "side": -1}],
			"schools": [{"s": 1000.0, "amp": 140.0, "period": 3.4}, {"s": 3700.0, "amp": 140.0, "period": 2.8},
				{"s": 6700.0, "amp": 130.0, "period": 3.0}],
		},
	}


static func _eisbergpass() -> Dictionary:
	return {
		"id": EISBERGPASS,
		"name": "Eisbergpass",
		"width": 280.0,
		"points": PackedVector2Array([
			Vector2(100, 700), Vector2(700, 700), Vector2(1100, 580),
			Vector2(1300, 320), Vector2(1330, 0), Vector2(1400, -450),
			Vector2(1300, -700), Vector2(1050, -800), Vector2(600, -700),
			Vector2(150, -800), Vector2(-400, -850), Vector2(-800, -780),
			Vector2(-1250, -450), Vector2(-1350, 0), Vector2(-1340, 360),
			Vector2(-1200, 560), Vector2(-900, 700), Vector2(-500, 700),
		]),
		"hazards": {
			"icebergs": [{"s": 1500.0, "lat": -55.0, "r": 50.0}, {"s": 2600.0, "lat": 55.0, "r": 50.0},
				{"s": 3600.0, "lat": -55.0, "r": 55.0}, {"s": 4700.0, "lat": 55.0, "r": 55.0},
				{"s": 5900.0, "lat": -50.0, "r": 50.0}],
			"ice": [{"from": 2000.0, "to": 2300.0}, {"from": 5000.0, "to": 5400.0}],
			"schools": [{"s": 3100.0, "amp": 90.0, "period": 3.0}],
		},
	}
