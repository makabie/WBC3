class_name PowerUps
extends Node2D
## Power-up-Fische auf dem Eis (Knoten „PowerUps“ im Modus Eisscholle).
## Getrennt von den Fischen der Geister-Möwen.
##
## Der Host legt alle powerup_intervall Sekunden einen zufälligen Typ auf
## festes Eis (höchstens powerup_max gleichzeitig, jeder liegt höchstens
## powerup_lebensdauer Sekunden). Ein Fisch hängt an seiner Insel, treibt mit
## ihr und verschwindet, wenn unter ihm das Eis wegbricht. Wer zuerst in
## Reichweite kommt (bei mehreren: das nächste Walross), sammelt ihn ein:
##
##   H  Hering          Battle Cry sofort wieder bereit
##   B  Blubber-Schicht powerup_dauer Sekunden doppelt so schwer
##   S  Spikes          powerup_dauer Sekunden direkte Steuerung, kein Ausrutschen
##   M  Megafon         der nächste Battle Cry wird ein Urschrei
##
## Die Wirkung steckt modusneutral im Walross (Walrus.apply_powerup); übers
## Netz gehen nur _spawn_powerup und _remove_powerup, die Boni selbst mit
## den Zustands-Bits der Herde.
##
## Schalter (config/spielmodi.cfg): powerups (auch als Lobby-Häkchen)
## schaltet alle, powerup_hering / _blubber / _spikes / _megafon jeden Typ.

## Reihenfolge der Typen (für Auslosung und Tests)
const TYPES: PackedStringArray = Walrus.POWERUPS
const NAMES := {"hering": "Hering", "blubber": "Blubber-Schicht", "spikes": "Spikes", "megafon": "Megafon"}
const LETTERS := {"hering": "H", "blubber": "B", "spikes": "S", "megafon": "M"}
const COLORS := {
	"hering": Color(0.55, 0.85, 1.0),
	"blubber": Color(1.0, 0.75, 0.35),
	"spikes": Color(0.75, 0.78, 0.85),
	"megafon": Color(1.0, 0.4, 0.3),
}
## Reichweite zum Einsammeln (wie beim Möwenfisch)
const PICKUP_RANGE := 40.0
## So weit liegt ein Fisch mindestens vom Rand entfernt …
const EDGE_MARGIN := 40.0
## … und am liebsten so weit von jedem Walross
const WALRUS_DISTANCE := 120.0
## So oft sucht der Host einen Platz, dann entfällt der Fisch
const MAX_TRIES := 40
## In den letzten Sekunden blinkt ein Fisch, bevor er verfällt
const BLINK_TIME := 3.0

## Zufall nur auf dem Host (in Tests mit festem Seed)
var rng := RandomNumberGenerator.new()
## ID → { "type", "island", "local", "pos", "age" } – local relativ zum
## Inselmittelpunkt (island -1 = Weltposition)
var items: Dictionary = {}
## Test: alle Vorgänge dieses PCs als [art, id, typ, wer] („spawn“, „take“, „expire“)
var history: Array = []

var _next_id := 1
var _spawn_timer := 0.0
## Eigene Boni: Typ → Ende (Sekunden seit Programmstart) – nur für die Anzeige
var _own_until: Dictionary = {}

@onready var mode: Node = get_parent()


func _ready() -> void:
	rng.randomize()
	_spawn_timer = _interval()


## Sind Power-ups überhaupt an? (Lobby-Häkchen „Power-ups“)
func enabled() -> bool:
	return bool(mode.get_setting("powerups", true))


## Ist dieser Typ eingeschaltet? (powerup_<typ> in der Config)
func type_enabled(type: String) -> bool:
	return enabled() and bool(mode.get_setting("powerup_" + type, true))


## Wirkdauer von Blubber-Schicht und Spikes (Sekunden).
func duration() -> float:
	return float(mode.get_setting("powerup_dauer", 8.0))


func _interval() -> float:
	return maxf(float(mode.get_setting("powerup_intervall", 8.0)), 0.5)


## Alle PCs (aus _reset_round): alle Fische weg, Takt neu.
func reset() -> void:
	items.clear()
	_own_until.clear()
	_spawn_timer = _interval()
	queue_redraw()


## Alle PCs, jeden Physik-Tick: Fische altern und treiben mit ihrer Insel.
func advance(delta: float) -> void:
	var floe: IceFloe = mode.floe
	for item in items.values():
		item["age"] += delta
		var island: int = item["island"]
		if island >= 0 and island < floe.islands.size():
			item["pos"] = floe.islands[island]["center"] + item["local"]


## Host, jeden Physik-Tick vor der Sturzprüfung: einsammeln, verfallen, auslegen.
func tick(delta: float) -> void:
	advance(delta)
	if mode._finishing:
		return # Sieger steht fest – nichts mehr einsammeln
	var lifetime := float(mode.get_setting("powerup_lebensdauer", 15.0))
	var alive: Array[Walrus] = mode.herd.get_alive_walruses()
	for id in items.keys():
		var item: Dictionary = items[id]
		if item["age"] > lifetime or not mode.floe.is_on_ice(item["pos"]):
			_remove_powerup.rpc(id, 0)
			continue
		var taker: Walrus = null
		var best := PICKUP_RANGE
		for w in alive:
			var dist := w.position.distance_to(item["pos"])
			if dist < best:
				best = dist
				taker = w
		if taker:
			taker.apply_powerup(item["type"], duration())
			_remove_powerup.rpc(id, taker.peer_id)
	if not enabled():
		return
	_spawn_timer -= delta
	if _spawn_timer > 0.0:
		return
	_spawn_timer = _interval()
	if items.size() < int(mode.get_setting("powerup_max", 3)):
		_try_spawn(alive)


func _try_spawn(alive: Array[Walrus]) -> void:
	var types: Array[String] = []
	for type in TYPES:
		if type_enabled(type):
			types.append(type)
	if types.is_empty():
		return
	var type: String = types[rng.randi() % types.size()]
	# Platz suchen: festes Eis, am liebsten mit Abstand zu allen Walrossen
	var fallback := {}
	for i in MAX_TRIES:
		var spot: Dictionary = mode.floe.random_ice_point(EDGE_MARGIN, rng)
		if spot.is_empty():
			continue
		if alive.all(func(w: Walrus): return w.position.distance_to(spot["pos"]) >= WALRUS_DISTANCE):
			fallback = spot
			break
		if fallback.is_empty():
			fallback = spot
	if fallback.is_empty():
		return # kein Platz gefunden – dieser Fisch entfällt
	_spawn_powerup.rpc(_next_id, type, fallback["island"], fallback["local"])
	_next_id += 1


## Text für die Statuszeile: eigene aktive Boni (leer = keine).
func own_status_text() -> String:
	var w: Walrus = mode.herd.get_walrus(Network.my_id()) if mode.herd else null
	if w == null or not w.alive:
		return ""
	var now := Time.get_ticks_msec() / 1000.0
	var parts: PackedStringArray = []
	for entry in [["blubber", Walrus.FLAG_BLUBBER], ["spikes", Walrus.FLAG_SPIKES]]:
		if w.flags & entry[1]:
			var left := ceili(maxf(float(_own_until.get(entry[0], now)) - now, 0.0))
			parts.append("%s %d s" % [NAMES[entry[0]], left] if left > 0 else NAMES[entry[0]])
	if w.flags & Walrus.FLAG_MEGAPHONE:
		parts.append("Megafon (nächster Schrei = Urschrei)")
	return "Power-ups: " + "  ·  ".join(parts) if not parts.is_empty() else ""


# ---------------------------------------------------------------------------
# RPCs
# ---------------------------------------------------------------------------

## Host → alle: Fisch erscheint. island = Insel (-1 = Wasser), local = Lage
## relativ zu ihrem Mittelpunkt.
@rpc("authority", "reliable", "call_local")
func _spawn_powerup(id: int, type: String, island: int, local: Vector2) -> void:
	if not NAMES.has(type):
		return
	if island >= mode.floe.islands.size():
		island = -1
	items[id] = {"type": type, "island": island, "local": local, "pos": local, "age": 0.0}
	advance(0.0)
	history.append(["spawn", id, type, 0])
	print("[Power-up] #%d %s erscheint" % [id, NAMES[type]])
	queue_redraw()


## Host → alle: Fisch ist weg. taker_id = wer ihn eingesammelt hat (0 = verfallen).
@rpc("authority", "reliable", "call_local")
func _remove_powerup(id: int, taker_id: int) -> void:
	var item: Dictionary = items.get(id, {})
	if item.is_empty():
		return
	items.erase(id)
	var type: String = item["type"]
	queue_redraw()
	if taker_id == 0:
		history.append(["expire", id, type, 0])
		print("[Power-up] #%d %s verfällt" % [id, NAMES[type]])
		return
	history.append(["take", id, type, taker_id])
	print("[Power-up] #%d %s: %s" % [id, NAMES[type], Network.player_name(taker_id)])
	RingEffect.spawn(self, item["pos"], 70.0, COLORS[type], 0.5, 2, 5.0)
	Sfx.play("powerup", -2.0)
	if taker_id == Network.my_id():
		_own_until[type] = Time.get_ticks_msec() / 1000.0 + duration()


# ---------------------------------------------------------------------------
# Zeichnen (alle PCs)
# ---------------------------------------------------------------------------

func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	var t := Time.get_ticks_msec() / 1000.0
	var lifetime := float(mode.get_setting("powerup_lebensdauer", 15.0))
	var font := ThemeDB.fallback_font
	for item in items.values():
		var age: float = item["age"]
		if age > lifetime - BLINK_TIME and fmod(age, 0.3) < 0.12:
			continue # gleich weg: blinken
		var pos: Vector2 = item["pos"]
		var col: Color = COLORS[item["type"]]
		var grow := clampf(age / 0.3, 0.0, 1.0)
		# Leuchtender Rand
		var glow := 0.5 + 0.5 * sin(t * 6.0)
		draw_circle(pos, 26.0 * grow, Color(col, 0.18 + 0.12 * glow))
		draw_arc(pos, 24.0 * grow, 0, TAU, 28, Color(col.lightened(0.4), 0.6 + 0.4 * glow), 3.0, true)
		# Fisch in Typ-Farbe
		draw_set_transform(pos, sin(t * 2.5 + item["local"].x) * 0.15, Vector2(grow, grow))
		draw_colored_polygon(PackedVector2Array([Vector2(-16, 0), Vector2(-4, -9), Vector2(10, -7),
			Vector2(17, 0), Vector2(10, 7), Vector2(-4, 9)]), col)
		draw_colored_polygon(PackedVector2Array([Vector2(-14, 0), Vector2(-24, -9), Vector2(-24, 9)]), col.darkened(0.25))
		draw_circle(Vector2(11, -2), 2.0, Color.BLACK)
		# Buchstabe
		var letter: String = LETTERS[item["type"]]
		var size := font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 16)
		draw_string_outline(font, Vector2(-size.x / 2.0 - 1.0, 6.0), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, Color(0, 0, 0, 0.7))
		draw_string(font, Vector2(-size.x / 2.0 - 1.0, 6.0), letter, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color.WHITE)
		draw_set_transform(Vector2.ZERO, 0.0)
