class_name FloeLayouts
## Die Schollen des Modus „Eisscholle“ als Liste von Inseln.
##
## Eine Insel ist ein Kreis(ring) um ihren Mittelpunkt:
##   { "center": Vector2, "hole": float, "core": float, "radius": float }
##   - 0 … hole:      Wasser (Loch in der Mitte, 0 = kein Loch)
##   - hole … core:   Kern – bricht nie ab, bleibt im Sudden Death stehen
##   - core … radius: Ringsegmente, die nach und nach abbrechen
## Optional:
##   "single": true    – statt Ringen ein einziges Vollkreis-Segment
##   "drift": Vector2  – Richtung, in die die Insel treibt (Treibeis)
##
## Das Layout selbst: { id, name, islands } und optional
##   "drift_speed" (px/s), "drift_max" (px, größte Verschiebung),
##   "jump_by_sprint" (wer sprintet, fliegt über das Wasser),
##   "spawn_per_island" (Startplätze auf die Inseln verteilt, ohne Kern-Insel).
##
## Layouts enthalten keinen Zufall: Gleiche Zahlen ergeben auf jedem PC
## dieselbe Scholle. Ausgelost („zufall“) wird nur auf dem Host.

## Wählbare Schollen (in dieser Reihenfolge), ohne „zufall“.
const IDS: PackedStringArray = ["klassisch", "donut", "treibeis"]
const RANDOM_ID := "zufall"
const NAMES := {"klassisch": "Die Klassische", "donut": "Der Donut", "treibeis": "Treibeis", "zufall": "Zufall"}

## Donut: so viel größer als die klassische Scholle, Anteil des Lochs am
## Radius und Breite des unzerstörbaren Kernrings.
const DONUT_EXTRA_RADIUS := 60.0
const DONUT_HOLE_FACTOR := 0.28
const DONUT_CORE_WIDTH := 110.0

## Treibeis: Inselradius = max(Mindestmaß, Anteil des Grundradius)
const DRIFT_MIN_RADIUS := 120.0
const DRIFT_RADIUS_FACTOR := 0.32
## Treibeis-Standardwerte (überschreibbar über options, siehe create)
const DRIFT_DEFAULTS := {"gap_start": 40.0, "drift": 2.0, "gap_max": 110.0}


## Layout bauen. base_radius = Radius der klassischen Scholle, core = Kern-
## radius der klassischen Scholle. Unbekannte IDs (auch „zufall“) ergeben
## die klassische Scholle. options (nur Treibeis): gap_start (Spalt am
## Anfang, px), drift (Wachstum des Spalts, px/s), gap_max (größter Spalt).
static func create(id: String, base_radius: float, core: float, options: Dictionary = {}) -> Dictionary:
	match id:
		"treibeis":
			return _drift_ice(base_radius, options)
		"donut":
			var radius := base_radius + DONUT_EXTRA_RADIUS
			var hole := DONUT_HOLE_FACTOR * radius
			return _layout("donut", [_island(Vector2.ZERO, hole, minf(hole + DONUT_CORE_WIDTH, radius), radius)])
		_:
			return _layout("klassisch", [_island(Vector2.ZERO, 0.0, minf(core, base_radius), base_radius)])


## Treibeis: sieben gleich große Inseln im Sechseck. Die mittlere ist ganz
## Kern, die sechs äußeren sind je ein einziges Segment und treiben nach
## außen, bis der Spalt gap_max erreicht ist.
static func _drift_ice(base_radius: float, options: Dictionary) -> Dictionary:
	var radius := maxf(DRIFT_MIN_RADIUS, DRIFT_RADIUS_FACTOR * base_radius)
	var gap_start := maxf(float(options.get("gap_start", DRIFT_DEFAULTS["gap_start"])), 0.0)
	var gap_max := maxf(float(options.get("gap_max", DRIFT_DEFAULTS["gap_max"])), gap_start)
	var islands := [_island(Vector2.ZERO, 0.0, radius, radius)]
	for k in 6:
		# Beginnend oben, im Uhrzeigersinn. Abstand der Mittelpunkte = 2r + Spalt
		# (im Sechseck auch zwischen benachbarten Außeninseln).
		var outward := Vector2.from_angle(TAU * k / 6 - PI / 2)
		var island := _island(outward * (2.0 * radius + gap_start), 0.0, 0.0, radius)
		island["single"] = true
		island["drift"] = outward
		islands.append(island)
	var layout := _layout("treibeis", islands)
	layout["drift_speed"] = maxf(float(options.get("drift", DRIFT_DEFAULTS["drift"])), 0.0)
	layout["drift_max"] = gap_max - gap_start
	layout["jump_by_sprint"] = true
	layout["spawn_per_island"] = true
	return layout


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
