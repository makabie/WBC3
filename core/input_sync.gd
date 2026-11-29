extends Node
## Eingaben übers Netz (Autoload „InputSync“).
##
## Jeder PC liest seine Tasten und schickt sie ~60× pro Sekunde an den Host.
## Der Host merkt sich für jeden Spieler die letzte Eingabe; die Walrosse
## lesen sie dort mit get_input(peer_id).
## Battle Cries sind Ereignisse und gehen extra (zuverlässig) an den Host.

## Nur auf dem Host: Spieler möchte brüllen. level = 1 (Grunzen),
## 2 (Brüllen), 3 (Urschrei). loudness = Pegel in dB (oder 0 bei Taste).
signal battle_cry_requested(peer_id: int, level: int, loudness: float)
## Lokal: Fortschritt beim Aufladen per Taste E (0..1), -1 = lädt nicht.
signal key_cry_charge_changed(charge: float)

## Wie lange E gehalten werden muss für Stufe 2 bzw. 3 (Sekunden).
const KEY_CRY_LEVEL2_HOLD := 0.4
const KEY_CRY_LEVEL3_HOLD := 0.9

const EMPTY_INPUT := {"dir": Vector2.ZERO, "sprint": false, "tusk": false, "anchor": false}

## Nur während eines Matches true. Sonst wird nichts gesendet.
var active := false
## Darf die Taste E einen Battle Cry auslösen? (Mikrofon-Modul schaltet das.)
var key_cry_enabled := true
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
func request_battle_cry(level: int, loudness: float = 0.0) -> void:
	if not active:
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
		_receive_input.rpc_id(1, input["dir"], _pack_buttons(input))


func _read_keyboard() -> Dictionary:
	return {
		"dir": Input.get_vector("move_left", "move_right", "move_up", "move_down"),
		"sprint": Input.is_action_pressed("sprint"),
		"tusk": Input.is_action_pressed("tusk"),
		"anchor": Input.is_action_pressed("anchor"),
	}


## Battle Cry per Taste: E halten zum Aufladen, loslassen zum Brüllen.
## Kurz = Grunzen, länger = Brüllen, ganz lang = Urschrei.
func _handle_key_cry(delta: float) -> void:
	if not key_cry_enabled:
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
	return int(input["sprint"]) | int(input["tusk"]) << 1 | int(input["anchor"]) << 2


## Client → Host: aktuelle Eingabe. „unreliable_ordered“: schnell, darf mal
## verloren gehen (kommt ja gleich die nächste), alte Pakete werden verworfen.
@rpc("any_peer", "unreliable_ordered")
func _receive_input(dir: Vector2, buttons: int) -> void:
	if not multiplayer.is_server():
		return
	_inputs[multiplayer.get_remote_sender_id()] = {
		"dir": dir.limit_length(1.0),
		"sprint": buttons & 1 != 0,
		"tusk": buttons & 2 != 0,
		"anchor": buttons & 4 != 0,
	}


## Client → Host: Battle Cry (zuverlässig, darf nicht verloren gehen).
@rpc("any_peer", "reliable")
func _receive_cry(level: int, loudness: float) -> void:
	if not multiplayer.is_server() or not active:
		return
	battle_cry_requested.emit(multiplayer.get_remote_sender_id(), clampi(level, 1, 3), loudness)
