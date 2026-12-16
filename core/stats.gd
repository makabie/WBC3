extends Node
## Statistik eines Matches (Autoload „Stats“).
##
## Der Host zählt mit, am Matchende bekommen alle PCs eine Kopie.
## Am Matchende addiert Evening die Werte zur Abend-Wertung (Siegerehrung).
##
## Werte pro Spieler:
##   rausschubser       – wie oft man jemanden ins Wasser befördert hat
##   selbst_platscher   – ohne fremde Hilfe ins Wasser gefallen
##   platscher          – insgesamt ins Wasser gefallen
##   battle_cries       – Anzahl Battle Cries
##   lautester_schrei   – lautester Mikrofon-Schrei in dB (-100 = nie per Mikro)
##   urschreie          – Battle Cries der Stufe 3
##   fische             – als Geister-Möwe abgeworfene Fische
##   abschuesse         – Gegner ausgeschaltet (Arena)
##   schaden            – an Gegnern verursachter Schaden (Arena)
##   rennsiege          – Rennen als Erster beendet (Rennen)
##   zieleinlaeufe      – Rennen im Ziel beendet (Rennen)
##   faenge             – Walrosse gefangen (Herde gegen Eisbär)
##   eisfische          – Fische eingesammelt (Herde gegen Eisbär)
##   verjagt            – beim Verjagen des Bären mitgebrüllt (Herde gegen Eisbär)

signal changed

const DEFAULTS := {
	"rausschubser": 0,
	"selbst_platscher": 0,
	"platscher": 0,
	"battle_cries": 0,
	"urschreie": 0,
	"lautester_schrei": -100.0,
	"fische": 0,
	"abschuesse": 0,
	"schaden": 0,
	"rennsiege": 0,
	"zieleinlaeufe": 0,
	"faenge": 0,
	"eisfische": 0,
	"verjagt": 0,
}

## Peer-ID → { Wertname: Zahl }
var data: Dictionary = {}


## Host: neues Match – alle Werte auf Anfang.
func reset(peer_ids: Array) -> void:
	data.clear()
	for id in peer_ids:
		data[id] = DEFAULTS.duplicate()
	changed.emit()


## Host: Wert erhöhen.
func add(peer_id: int, key: String, amount: int = 1) -> void:
	if data.has(peer_id):
		data[peer_id][key] = data[peer_id].get(key, 0) + amount


## Host: Höchstwert merken (z. B. lautester Schrei).
func record_max(peer_id: int, key: String, value: float) -> void:
	if data.has(peer_id) and value > data[peer_id].get(key, -INF):
		data[peer_id][key] = value


func get_value(peer_id: int, key: String) -> Variant:
	return data.get(peer_id, {}).get(key, DEFAULTS.get(key, 0))


## Host: Ein Walross ist ins Wasser gefallen.
func record_fall(victim_id: int, pusher_id: int) -> void:
	add(victim_id, "platscher")
	if pusher_id != 0 and pusher_id != victim_id:
		add(pusher_id, "rausschubser")
	else:
		add(victim_id, "selbst_platscher")


## Host: Ein Battle Cry wurde ausgeführt.
func record_battle_cry(peer_id: int, level: int, loudness_db: float) -> void:
	add(peer_id, "battle_cries")
	if level >= 3:
		add(peer_id, "urschreie")
	if loudness_db != 0.0:
		record_max(peer_id, "lautester_schrei", loudness_db)


## Host: Kopie an alle schicken.
func broadcast() -> void:
	if Network.is_host():
		_sync.rpc(data)


@rpc("authority", "reliable", "call_local")
func _sync(new_data: Dictionary) -> void:
	data = new_data
	changed.emit()
