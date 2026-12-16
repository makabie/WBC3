extends Node
## Eingaben übers Netz (Autoload „InputSync“).
##
## Jeder PC liest seine Tasten und schickt sie ~60× pro Sekunde an den Host.
## Der Host merkt sich für jeden Spieler die letzte Eingabe; die Walrosse
## lesen sie dort mit get_input(peer_id).
## Battle Cries sind Ereignisse und gehen extra (zuverlässig) an den Host.
##
## Zielen und Feuern (modusneutral, z. B. für die Arena): „aim“ ist der
## Zielpunkt der Maus in Weltkoordinaten, „fire“ die linke Maustaste.
## „grenade“ (rechte Maustaste) und „trap“ (Q) sind Tasten wie „fire“; der
## Modus wertet sie als Flanke aus. Modi, die das nicht brauchen, ignorieren
## alles davon einfach. Eingaben ohne
## diese Schlüssel (Bots, Tests) sind erlaubt – also immer mit
## input.get("fire", false) bzw. input.get("aim", Vector2.ZERO) lesen.
##
## Gehaltenes Brüllen (hold_roar, z. B. der Brüll-Super der Arena): Statt
## eines einzelnen Battle-Cry-Ereignisses geht die Brüllstärke laufend mit
## der Eingabe mit: „roar“ (0..1, Taste E = KEY_ROAR, Mikrofon = Mic.
## roar_strength()) und „roar_db“ (Pegel in dB, 0 = Taste). Übers Netz gehen
## nur diese Zahlen, nie Ton. Der Modus schaltet hold_roar in setup_mode an
## und in _exit_tree wieder aus; solange ruhen Taste-E-Schreie,
## request_battle_cry() und _receive_cry().

## Nur auf dem Host: Spieler möchte brüllen. level = 1 (Grunzen),
## 2 (Brüllen), 3 (Urschrei). loudness = Pegel in dB (oder 0 bei Taste).
signal battle_cry_requested(peer_id: int, level: int, loudness: float)
## Lokal: Fortschritt beim Aufladen per Taste E (0..1), -1 = lädt nicht.
signal key_cry_charge_changed(charge: float)

## Wie lange E gehalten werden muss für Stufe 2 bzw. 3 (Sekunden).
const KEY_CRY_LEVEL2_HOLD := 0.4
const KEY_CRY_LEVEL3_HOLD := 0.9

## Brüllstärke der Taste E bei hold_roar (lautes Brüllen ins Mikro lädt schneller)
const KEY_ROAR := 0.7

const EMPTY_INPUT := {"dir": Vector2.ZERO, "sprint": false, "tusk": false, "anchor": false,
	"aim": Vector2.ZERO, "fire": false, "grenade": false, "trap": false, "roar": 0.0, "roar_db": 0.0}

# Bits der Tasten im Netzwerkpaket (siehe _pack_buttons)
const BUTTON_SPRINT := 1
const BUTTON_TUSK := 2
const BUTTON_ANCHOR := 4
const BUTTON_FIRE := 8
const BUTTON_GRENADE := 16
const BUTTON_TRAP := 32

## Nur während eines Matches true. Sonst wird nichts gesendet.
var active := false
## Darf die Taste E einen Battle Cry auslösen? (Mikrofon-Modul schaltet das.)
var key_cry_enabled := true
## Brüllen wird gehalten statt als Einzelschrei gesendet (siehe oben).
## clear() setzt das NICHT zurück – match.gd ruft clear() nach setup_mode().
var hold_roar := false
## Optional: Funktion, die statt der Tastatur die Eingabe liefert (Bot-Test).
var local_input_provider: Callable

## Peer-ID → letzte Eingabe (nur auf dem Host vollständig).
var _inputs: Dictionary = {}
var _cry_hold := -1.0


## Letzte Eingabe eines Spielers (auf dem Host).
func get_input(peer_id: int) -> Dictionary:
	return _inputs.get(peer_id, EMPTY_INPUT)


## Host: Eingabe für einen Spieler direkt setzen (z. B. für Bots).
func set_input(peer_id: int, input: Dictionary) -> void:
	_inputs[peer_id] = input


## Alles zurücksetzen (Rundenende, Match vorbei).
func clear() -> void:
	_inputs.clear()
	_cry_hold = -1.0


## Lokaler Spieler möchte brüllen (von Taste, Mikrofon oder Bot).
## Bei hold_roar passiert nichts (der Modus wertet die Brüllstärke aus).
func request_battle_cry(level: int, loudness: float = 0.0) -> void:
	if not active or hold_roar:
		return
	if multiplayer.is_server():
		battle_cry_requested.emit(multiplayer.get_unique_id(), level, loudness)
	elif Network.is_online():
		_receive_cry.rpc_id(1, level, loudness)


func _physics_process(delta: float) -> void:
	if not active:
		return
	var input: Dictionary
	if local_input_provider.is_valid():
		input = local_input_provider.call()
	else:
		input = _read_keyboard()
		_handle_key_cry(delta)
	if multiplayer.is_server():
		_inputs[multiplayer.get_unique_id()] = input
	elif Network.is_online():
		_receive_input.rpc_id(1, input.get("dir", Vector2.ZERO), _pack_buttons(input),
			input.get("aim", Vector2.ZERO), float(input.get("roar", 0.0)), float(input.get("roar_db", 0.0)))


func _read_keyboard() -> Dictionary:
	return {
		"dir": Input.get_vector("move_left", "move_right", "move_up", "move_down"),
		"sprint": Input.is_action_pressed("sprint"),
		"tusk": Input.is_action_pressed("tusk"),
		"anchor": Input.is_action_pressed("anchor"),
		"aim": _mouse_world_position(),
		"fire": Input.is_action_pressed("fire"),
		"grenade": Input.is_action_pressed("grenade"),
		"trap": Input.is_action_pressed("trap"),
		"roar": _local_roar() if hold_roar else 0.0,
		"roar_db": _local_roar_db() if hold_roar else 0.0,
	}


## Brüllstärke dieses PCs (0..1): Taste E zählt KEY_ROAR, das Mikrofon je
## nach Lautstärke 0,4 … 1,0 – das Stärkere gilt.
func _local_roar() -> float:
	var key := KEY_ROAR if key_cry_enabled and Input.is_action_pressed("battle_cry") else 0.0
	return maxf(key, Mic.roar_strength())


## Pegel zur Brüllstärke: Mikrofon = Mic.current_db, Taste = 0.
func _local_roar_db() -> float:
	var mic: float = Mic.roar_strength()
	var key := KEY_ROAR if key_cry_enabled and Input.is_action_pressed("battle_cry") else 0.0
	return Mic.current_db if mic > 0.0 and mic >= key else 0.0


## Mausposition in Weltkoordinaten (berücksichtigt die Kamera des Modus).
func _mouse_world_position() -> Vector2:
	var vp := get_viewport()
	return vp.get_canvas_transform().affine_inverse() * vp.get_mouse_position()


## Battle Cry per Taste: E halten zum Aufladen, loslassen zum Brüllen.
## Kurz = Grunzen, länger = Brüllen, ganz lang = Urschrei.
func _handle_key_cry(delta: float) -> void:
	if not key_cry_enabled or hold_roar:
		if _cry_hold >= 0.0:
			_cry_hold = -1.0
			key_cry_charge_changed.emit(-1.0)
		return
	if Input.is_action_pressed("battle_cry"):
		_cry_hold = maxf(_cry_hold, 0.0) + delta
		key_cry_charge_changed.emit(minf(_cry_hold / KEY_CRY_LEVEL3_HOLD, 1.0))
	elif _cry_hold >= 0.0:
		var level := 1
		if _cry_hold >= KEY_CRY_LEVEL3_HOLD:
			level = 3
		elif _cry_hold >= KEY_CRY_LEVEL2_HOLD:
			level = 2
		_cry_hold = -1.0
		key_cry_charge_changed.emit(-1.0)
		request_battle_cry(level, 0.0)


func _pack_buttons(input: Dictionary) -> int:
	var buttons := 0
	if input.get("sprint", false): buttons |= BUTTON_SPRINT
	if input.get("tusk", false): buttons |= BUTTON_TUSK
	if input.get("anchor", false): buttons |= BUTTON_ANCHOR
	if input.get("fire", false): buttons |= BUTTON_FIRE
	if input.get("grenade", false): buttons |= BUTTON_GRENADE
	if input.get("trap", false): buttons |= BUTTON_TRAP
	return buttons


## Client → Host: aktuelle Eingabe. „unreliable_ordered“: schnell, darf mal
## verloren gehen (kommt ja gleich die nächste), alte Pakete werden verworfen.
## aim = Zielpunkt in Weltkoordinaten; Pakete mit nicht endlichen Werten
## werden verworfen (der Modus begrenzt den Punkt selbst auf sein Spielfeld).
## roar = Brüllstärke (auf 0..1 begrenzt), roar_db = Pegel (−80..0); nicht
## endliche Werte zählen als 0.
@rpc("any_peer", "unreliable_ordered")
func _receive_input(dir: Vector2, buttons: int, aim: Vector2, roar: float = 0.0, roar_db: float = 0.0) -> void:
	if not multiplayer.is_server():
		return
	if not dir.is_finite() or not aim.is_finite():
		return
	roar = clampf(roar, 0.0, 1.0) if is_finite(roar) else 0.0
	roar_db = clampf(roar_db, -80.0, 0.0) if is_finite(roar_db) else 0.0
	_inputs[multiplayer.get_remote_sender_id()] = {
		"dir": dir.limit_length(1.0),
		"sprint": buttons & BUTTON_SPRINT != 0,
		"tusk": buttons & BUTTON_TUSK != 0,
		"anchor": buttons & BUTTON_ANCHOR != 0,
		"aim": aim,
		"fire": buttons & BUTTON_FIRE != 0,
		"grenade": buttons & BUTTON_GRENADE != 0,
		"trap": buttons & BUTTON_TRAP != 0,
		"roar": roar,
		"roar_db": roar_db,
	}


## Client → Host: Battle Cry (zuverlässig, darf nicht verloren gehen).
@rpc("any_peer", "reliable")
func _receive_cry(level: int, loudness: float) -> void:
	if not multiplayer.is_server() or not active or hold_roar:
		return
	battle_cry_requested.emit(multiplayer.get_remote_sender_id(), clampi(level, 1, 3), loudness)
