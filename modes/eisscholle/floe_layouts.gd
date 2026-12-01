class_name FloeLayouts
## Die Schollen des Modus „Eisscholle“ als Liste von Inseln.
##
## Eine Insel ist ein Kreis(ring) um ihren Mittelpunkt:
##   { "center": Vector2, "hole": float, "core": float, "radius": float }
##   - 0 … hole:      Wasser (Loch in der Mitte, 0 = kein Loch)
##   - hole … core:   Kern – bricht nie ab, bleibt im Sudden Death stehen
##   - core … radius: Ringsegmente, die nach und nach abbrechen
##
## Layouts enthalten keinen Zufall: Gleiche Zahlen ergeben auf jedem PC
## dieselbe Scholle. Ausgelost („zufall“) wird nur auf dem Host.

## Wählbare Schollen (in dieser Reihenfolge), ohne „zufall“.
const IDS: PackedStringArray = ["klassisch", "donut"]
const RANDOM_ID := "zufall"
const NAMES := {"klassisch": "Die Klassische", "donut": "Der Donut", "zufall": "Zufall"}

## Donut: so viel größer als die klassische Scholle, Anteil des Lochs am
## Radius und Breite des unzerstörbaren Kernrings.
const DONUT_EXTRA_RADIUS := 60.0
const DONUT_HOLE_FACTOR := 0.28
const DONUT_CORE_WIDTH := 110.0


## Layout bauen. base_radius = Radius der klassischen Scholle, core = Kern-
## radius der klassischen Scholle. Unbekannte IDs (auch „zufall“) ergeben
## die klassische Scholle.
static func create(id: String, base_radius: float, core: float) -> Dictionary:
	match id:
		"donut":
			var radius := base_radius + DONUT_EXTRA_RADIUS
			var hole := DONUT_HOLE_FACTOR * radius
			return _layout("donut", [_island(Vector2.ZERO, hole, minf(hole + DONUT_CORE_WIDTH, radius), radius)])
		_:
			return _layout("klassisch", [_island(Vector2.ZERO, 0.0, minf(core, base_radius), base_radius)])


## Zufällige Scholle (nur auf dem Host aufrufen).
static func pick_random() -> String:
	return IDS[randi() % IDS.size()]


## Anzeigename einer Scholle.
static func display_name(id: String) -> String:
	return NAMES.get(id, id)


static func _layout(id: String, islands: Array) -> Dictionary:
	return {"id": id, "name": display_name(id), "islands": islands}


static func _island(center: Vector2, hole: float, core: float, radius: float) -> Dictionary:
	return {"center": center, "hole": hole, "core": core, "radius": radius}
