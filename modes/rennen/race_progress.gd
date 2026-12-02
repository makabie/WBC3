class_name RaceProgress
extends RefCounted
## Reine Rennlogik ohne Szene: Weg, Umlauf, Platz und Ziel je Walross.
##
## Der Weg (dist) ist die Strecke entlang der Mittellinie in Pixel. Er startet
## negativ (Abstand bis zur Startlinie) und wächst mit jeder Änderung von s,
## kürzester Weg im Kreis. Rückwärtsfahren zieht ab – Hin und Her über die
## Linie bringt also nichts. Ziel ist bei dist ≥ Umläufe · Länge.
##
## Pro Tick: update() für jedes Walross, danach end_tick() – das vergibt die
## Plätze an alle, die in diesem Tick ins Ziel kamen (größerer Überschuss
## zuerst, dann kleinere Peer-ID).

## Länge der Strecke (Pixel) und Zahl der Umläufe
var length := 1.0
var laps := 3

## Peer-ID → { "dist": float, "s": float, "place": int (0 = noch unterwegs),
## "time": float, "fresh": bool }
var _racers: Dictionary = {}
var _places_given := 0


## Neues Rennen. starts = { Peer-ID: s der Startposition } – wer kurz vor der
## Linie steht (zweite Streckenhälfte), startet mit negativem Weg.
func setup(track_length: float, lap_count: int, starts: Dictionary) -> void:
	length = maxf(track_length, 1.0)
	laps = maxi(lap_count, 1)
	_racers.clear()
	_places_given = 0
	for id in starts:
		var s: float = starts[id]
		_racers[id] = {"dist": s - length if s > length / 2.0 else s, "s": s,
			"place": 0, "time": 0.0, "fresh": false}


func has_racer(id: int) -> bool:
	return _racers.has(id)


## Alle Peer-IDs im Rennen (sortiert).
func ids() -> Array[int]:
	var result: Array[int] = []
	for id in _racers:
		result.append(id)
	result.sort()
	return result


func count() -> int:
	return _racers.size()


## Wertung verlassen (Spieler ist gegangen).
func remove(id: int) -> void:
	_racers.erase(id)


func dist(id: int) -> float:
	return _racers[id]["dist"] if _racers.has(id) else 0.0


## Letzter bekannter Ort auf der Strecke (Suchhinweis für project()).
func last_s(id: int) -> float:
	return _racers[id]["s"] if _racers.has(id) else 0.0


## Aktueller Umlauf, 1 … Umläufe.
func lap(id: int) -> int:
	return clampi(floori(dist(id) / length) + 1, 1, laps)


func is_finished(id: int) -> bool:
	return _racers.has(id) and (_racers[id]["place"] > 0 or _racers[id]["fresh"])


## Platz im Ziel (1, 2, …), 0 = noch unterwegs.
func finish_place(id: int) -> int:
	return _racers[id]["place"] if _racers.has(id) else 0


func finish_time(id: int) -> float:
	return _racers[id]["time"] if _racers.has(id) else 0.0


## Host: neuer Ort auf der Strecke. Gibt den Weg-Zuwachs zurück.
## Wer schon im Ziel ist, zählt nicht mehr weiter.
func update(id: int, s: float) -> float:
	if not _racers.has(id) or is_finished(id):
		return 0.0
	var r: Dictionary = _racers[id]
	var delta := fposmod(s - r["s"] + length / 2.0, length) - length / 2.0
	r["dist"] += delta
	r["s"] = s
	if r["dist"] >= laps * length:
		r["fresh"] = true
	return delta


## Host: Ende des Ticks – vergibt die Plätze an alle, die jetzt im Ziel sind.
## Gibt ihre Peer-IDs in Platzreihenfolge zurück.
func end_tick(time: float) -> Array[int]:
	var fresh: Array[int] = []
	for id in _racers:
		if _racers[id]["fresh"]:
			fresh.append(id)
	fresh.sort_custom(func(a: int, b: int) -> bool:
		var over_a: float = _racers[a]["dist"]
		var over_b: float = _racers[b]["dist"]
		if not is_equal_approx(over_a, over_b):
			return over_a > over_b
		return a < b)
	for id in fresh:
		_places_given += 1
		_racers[id]["fresh"] = false
		_racers[id]["place"] = _places_given
		_racers[id]["time"] = time
	return fresh


## Client: Zustand vom Host übernehmen (Weg; Platz und Zeit kommen aus dem
## Ziel-Ereignis).
func apply_remote(id: int, new_dist: float) -> void:
	if _racers.has(id) and _racers[id]["place"] == 0:
		_racers[id]["dist"] = new_dist
		_racers[id]["s"] = fposmod(new_dist, length)


## Client: Zieleinlauf vom Host übernehmen.
func apply_finish(id: int, place: int, time: float) -> void:
	if _racers.has(id):
		_racers[id]["place"] = place
		_racers[id]["time"] = time
		_racers[id]["fresh"] = false
		_places_given = maxi(_places_given, place)


## Reihenfolge: erst die im Ziel nach Platz, dann nach Weg (gleich: Peer-ID).
func ranking() -> Array[int]:
	var result: Array[int] = []
	for id in _racers:
		result.append(id)
	result.sort_custom(func(a: int, b: int) -> bool:
		var pa: int = _racers[a]["place"]
		var pb: int = _racers[b]["place"]
		if pa > 0 or pb > 0:
			if pa > 0 and pb > 0:
				return pa < pb
			return pa > 0
		var da: float = _racers[a]["dist"]
		var db: float = _racers[b]["dist"]
		if not is_equal_approx(da, db):
			return da > db
		return a < b)
	return result


## Platz in der laufenden Wertung (1 = vorn), 0 = nicht im Rennen.
func rank_of(id: int) -> int:
	return ranking().find(id) + 1


## Sind alle (verbleibenden) Fahrer im Ziel? Ohne Fahrer: ja.
func all_finished() -> bool:
	for id in _racers:
		if _racers[id]["place"] == 0:
			return false
	return true


func any_finished() -> bool:
	for id in _racers:
		if _racers[id]["place"] > 0:
			return true
	return false


## Der Führende unter denen, die noch fahren (0 = niemand).
func leader_driving() -> int:
	for id in ranking():
		if _racers[id]["place"] == 0:
			return id
	return 0
