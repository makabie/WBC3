class_name RoarPact
## Gemeinsames Brüllen: merkt sich, wer wann wie laut gebrüllt hat.
## Reine Logik ohne Szene; die Zeit ist `elapsed` des Modus. Ob ein Schreier
## nah genug am Bären war, prüft der Modus vor add().

## Ab dieser Stufe zählt ein Schrei (2 = Brüllen)
const MIN_LEVEL := 2
## Ist nur noch ein Walross frei, zählt nur diese Stufe (3 = Urschrei)
const ALONE_LEVEL := 3

## Peer-ID → { Stufe: Zeitpunkt des letzten Schreis dieser Stufe }
var _cries: Dictionary = {}


func add(peer_id: int, level: int, now: float) -> void:
	if level < MIN_LEVEL:
		return
	if not _cries.has(peer_id):
		_cries[peer_id] = {}
	_cries[peer_id][level] = now


## Wer in den letzten `window` Sekunden mindestens mit `min_level` gebrüllt
## hat – jeder nur einmal.
func roarers(now: float, window: float, min_level: int = MIN_LEVEL) -> Array[int]:
	var result: Array[int] = []
	for id: int in _cries:
		for level: int in _cries[id]:
			if level >= min_level and now - float(_cries[id][level]) <= window:
				result.append(id)
				break
	return result


## Gefangen oder gegangen.
func remove(peer_id: int) -> void:
	_cries.erase(peer_id)


func clear() -> void:
	_cries.clear()


## So viele Schreier verjagen den Bären.
static func needed(free_walruses: int) -> int:
	if free_walruses <= 1:
		return 1
	return maxi(2, ceili(free_walruses / 3.0))


## Ab dieser Stufe zählt ein Schrei bei so vielen freien Walrossen.
static func min_level(free_walruses: int) -> int:
	return ALONE_LEVEL if free_walruses <= 1 else MIN_LEVEL
