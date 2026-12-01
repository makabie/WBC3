class_name FloeEvent
extends Node2D
## Basisklasse eines Zufallsevents im Modus „Eisscholle“.
##
## Ein Event ist eine reine Funktion seiner Parameter und der Zeit
## t = max(elapsed - start, 0): Jeder PC zeichnet daraus dasselbe Bild.
## Der Zufall steckt nur in make_params() (Host). Wirkung auf die Walrosse
## hat ausschließlich der Host (tick_host).
##
## Ablauf (siehe EventDirector):
##   Host:      can_start() → make_params() → RPC _start_event an alle
##   alle PCs:  setup() → on_start() → zeichnen, bis t >= duration()
##   Host:      tick_host() jeden Physik-Tick, stop_host() am Ende

## Die Ablaufsteuerung (gibt Zugriff auf Modus, Scholle und Herde)
var director: Node = null
## Parameter vom Host (z. B. Richtung, Ort)
var params: Dictionary = {}
## Startzeit (elapsed des Modus)
var start := 0.0


func setup(new_director: Node, new_params: Dictionary, new_start: float) -> void:
	director = new_director
	params = new_params
	start = new_start


## Sekunden seit dem Start (auf allen PCs aus der Host-Zeit).
func time() -> float:
	return maxf(director.mode.elapsed - start, 0.0)


# ---------------------------------------------------------------------------
# In den Events überschreiben
# ---------------------------------------------------------------------------

## Host: Kann das Event jetzt überhaupt laufen?
func can_start() -> bool:
	return true


## Host: Parameter auslosen (hier steckt der ganze Zufall, über director.rng).
func make_params() -> Dictionary:
	return {}


## Alle PCs: gerade gestartet (Sound usw.).
func on_start() -> void:
	pass


## Host: Wirkung zur Zeit t (Sekunden seit Start).
func tick_host(_t: float, _delta: float) -> void:
	pass


## Host: Wirkung beenden (Ende, Rundenende, Reset).
func stop_host() -> void:
	pass


## Gesamtdauer samt Vorwarnung (Sekunden).
func duration() -> float:
	return 0.0


func _process(_delta: float) -> void:
	queue_redraw()
