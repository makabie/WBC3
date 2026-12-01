class_name EventDirector
extends Node2D
## Ablaufsteuerung der Zufallsevents (Knoten „Ereignisse“ im Modus Eisscholle).
##
## Etwa alle event_intervall ± event_streuung Sekunden (gemessen ab dem
## Beginn des vorigen Events, das erste nach derselben Frist) lost der Host
## ein Event aus: Orca-Angriff, Schneesturm oder Robbenparade. Nie zwei
## zugleich und nicht zweimal dasselbe hintereinander, solange ein anderes
## möglich ist.
##
## Übers Netz geht nur _start_event(id, start, params). Jeder PC zeichnet das
## Event aus der Host-Zeit (elapsed des Modus) – Wirkung rechnet nur der Host.
##
## Schalter (config/spielmodi.cfg): zufallsevents (auch als Lobby-Häkchen)
## schaltet alle, event_orca / event_schneesturm / event_robben jeden Typ.

const EVENT_SCRIPTS := {
	"orca": preload("res://modes/eisscholle/events/orca_event.gd"),
	"schneesturm": preload("res://modes/eisscholle/events/storm_event.gd"),
	"robben": preload("res://modes/eisscholle/events/seal_event.gd"),
}
## Reihenfolge der Typen (für Auslosung und Tests)
const IDS: PackedStringArray = ["orca", "schneesturm", "robben"]
## Große Ansage bei allen
const ANNOUNCEMENTS := {"orca": "ORCA-ANGRIFF!", "schneesturm": "SCHNEESTURM!", "robben": "ROBBENPARADE!"}
const ANNOUNCEMENT_TIME := 2.0
## Kann gerade kein Event laufen, versucht es der Host so viel später erneut
const RETRY_DELAY := 1.0

## Zufall nur auf dem Host (in Tests mit festem Seed)
var rng := RandomNumberGenerator.new()
## Das laufende Event (null = keins)
var current: FloeEvent = null
var current_id := ""
## Host: Zeitpunkt (elapsed) für das nächste Event
var next_start := 0.0
## Test: alle gestarteten Events dieses PCs als [id, start]
var history: Array = []

var _last_id := ""

@onready var mode: Node = get_parent()


func _ready() -> void:
	rng.randomize()
	next_start = _interval()


## Scholle des Modus (für die Events).
func floe() -> IceFloe:
	return mode.floe


## Herde des Modus (für die Events).
func herd() -> WalrusHerd:
	return mode.herd


## Sind Events überhaupt an? (Lobby-Häkchen „Zufallsevents“)
func events_enabled() -> bool:
	return bool(mode.get_setting("zufallsevents", true))


## Ist dieser Typ eingeschaltet? (event_<id> in der Config)
func type_enabled(id: String) -> bool:
	return events_enabled() and bool(mode.get_setting("event_" + id, true))


## Alle PCs (aus _reset_round): laufendes Event beenden, Uhr neu stellen.
func reset() -> void:
	_end_current()
	_last_id = ""
	next_start = _interval()


## Host, jeden Physik-Tick vor der Sturzprüfung: Wirkung und Auslosung.
func tick(delta: float) -> void:
	if mode._finishing:
		# Sieger steht fest – keine Wirkung mehr
		if current:
			current.stop_host()
		return
	var now: float = mode.elapsed
	if current:
		var t := current.time()
		current.tick_host(t, delta)
		if t >= current.duration():
			_end_current()
	if current or not events_enabled() or now < next_start:
		return
	_try_start(now)


func _try_start(now: float) -> void:
	var possible: Array[String] = []
	var probes := {}
	for id in IDS:
		if not type_enabled(id):
			continue
		var probe: FloeEvent = EVENT_SCRIPTS[id].new()
		probe.setup(self, {}, now)
		probes[id] = probe
		if probe.can_start():
			possible.append(id)
	if possible.is_empty():
		next_start = now + RETRY_DELAY
	else:
		# Nicht zweimal dasselbe, solange ein anderes möglich ist
		var pool := possible.filter(func(id): return id != _last_id)
		if pool.is_empty():
			pool = possible
		var id: String = pool[rng.randi() % pool.size()]
		var params: Dictionary = probes[id].make_params()
		next_start = now + _interval()
		_start_event.rpc(id, now, params)
		mode.announcement.emit(ANNOUNCEMENTS[id], ANNOUNCEMENT_TIME)
	for probe in probes.values():
		probe.free()


## Abstand bis zum nächsten Event (Host).
func _interval() -> float:
	var interval := float(mode.get_setting("event_intervall", 20.0))
	var spread := absf(float(mode.get_setting("event_streuung", 4.0)))
	return maxf(interval + rng.randf_range(-spread, spread), 1.0)


func _end_current() -> void:
	if current == null:
		return
	if multiplayer.is_server():
		current.stop_host()
	current.queue_free()
	current = null
	current_id = ""


## Host → alle: Event starten. Anzeige und Lage folgen nur aus params und
## der Zeit seit start.
@rpc("authority", "reliable", "call_local")
func _start_event(id: String, start: float, params: Dictionary) -> void:
	if not EVENT_SCRIPTS.has(id):
		return
	_end_current()
	current = EVENT_SCRIPTS[id].new()
	current.name = id.capitalize()
	current.setup(self, params, start)
	current_id = id
	_last_id = id
	add_child(current)
	current.on_start()
	history.append([id, start])
	print("[Ereignis] %s bei %.1f s" % [id, start])


func _process(_delta: float) -> void:
	# Clients beenden das Event selbst, sobald seine Zeit um ist
	if current and not multiplayer.is_server() and current.time() >= current.duration():
		_end_current()
