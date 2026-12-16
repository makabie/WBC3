extends Node
## Spiele im LAN finden (Autoload „LanDiscovery“).
##
## So funktioniert es:
## - Der Host lauscht auf DISCOVERY_PORT (UDP).
## - Ein suchender Spieler ruft jede Sekunde per Broadcast „Ist hier ein
##   Walross-Spiel?“ ins Netz (an alle PCs im LAN und an sich selbst).
## - Jeder Host antwortet direkt mit Name, Spielerzahl usw.
##
## Dadurch kann man auch mehrere Spiel-Instanzen auf einem PC testen:
## Nur der Host belegt den festen Port, Suchende nehmen einen beliebigen.

## Liste der gefundenen Spiele hat sich geändert.
signal hosts_changed

const DISCOVERY_PORT := 24681
const QUERY := "WALROSS_SUCHE"
const REPLY_PREFIX := "WALROSS_HIER:"
## Nach so vielen Sekunden ohne Antwort verschwindet ein Spiel aus der Liste.
const HOST_TIMEOUT := 3.5
const QUERY_INTERVAL := 1.0

## Host-ID → { "ip", "name", "players", "max", "mode", "in_game", "last_seen" }
var found_hosts: Dictionary = {}

var _host_socket: PacketPeerUDP = null
var _search_socket: PacketPeerUDP = null
var _query_timer := 0.0
## Zufällige ID, damit derselbe Host nicht doppelt auftaucht (z. B. über
## 127.0.0.1 und seine LAN-Adresse).
var _host_id := ""


# ---------------------------------------------------------------------------
# Host-Seite
# ---------------------------------------------------------------------------

func start_advertising() -> void:
	stop_advertising()
	_host_id = str(randi())
	_host_socket = PacketPeerUDP.new()
	var err := _host_socket.bind(DISCOVERY_PORT)
	if err != OK:
		push_warning("LAN-Suche: Port %d ist belegt. Andere finden dieses Spiel nur per IP." % DISCOVERY_PORT)
		_host_socket = null


func stop_advertising() -> void:
	if _host_socket:
		_host_socket.close()
		_host_socket = null


# ---------------------------------------------------------------------------
# Such-Seite
# ---------------------------------------------------------------------------

func start_search() -> void:
	stop_search()
	_search_socket = PacketPeerUDP.new()
	_search_socket.set_broadcast_enabled(true)
	var err := _search_socket.bind(0) # beliebiger freier Port
	if err != OK:
		push_warning("LAN-Suche konnte nicht gestartet werden (Fehler %d)." % err)
		_search_socket = null
		return
	_query_timer = 0.0 # sofort fragen


func stop_search() -> void:
	if _search_socket:
		_search_socket.close()
		_search_socket = null
	if not found_hosts.is_empty():
		found_hosts.clear()
		hosts_changed.emit()


func is_searching() -> bool:
	return _search_socket != null


# ---------------------------------------------------------------------------
# Ablauf (jeden Frame)
# ---------------------------------------------------------------------------

func _process(delta: float) -> void:
	if _host_socket:
		_answer_queries()
	if _search_socket:
		_query_timer -= delta
		if _query_timer <= 0.0:
			_query_timer = QUERY_INTERVAL
			_send_query()
		_read_replies()
		_remove_old_hosts()


func _answer_queries() -> void:
	while _host_socket.get_available_packet_count() > 0:
		var text := _host_socket.get_packet().get_string_from_utf8()
		var ip := _host_socket.get_packet_ip()
		var port := _host_socket.get_packet_port()
		if text != QUERY:
			continue
		var info := {
			"id": _host_id,
			"name": Network.local_name,
			"players": Network.players.size() - Network.fill_bot_count(),
			"max": Network.MAX_PLAYERS,
			"mode": ModeRegistry.get_mode_name(Network.lobby_mode_id),
			"in_game": Network.in_game,
			"version": Network.PROTOCOL_VERSION,
		}
		_host_socket.set_dest_address(ip, port)
		_host_socket.put_packet((REPLY_PREFIX + JSON.stringify(info)).to_utf8_buffer())


func _send_query() -> void:
	var packet := QUERY.to_utf8_buffer()
	for address in _broadcast_addresses():
		_search_socket.set_dest_address(address, DISCOVERY_PORT)
		_search_socket.put_packet(packet)


func _read_replies() -> void:
	var changed := false
	while _search_socket.get_available_packet_count() > 0:
		var text := _search_socket.get_packet().get_string_from_utf8()
		var ip := _search_socket.get_packet_ip()
		if not text.begins_with(REPLY_PREFIX):
			continue
		var info = JSON.parse_string(text.substr(REPLY_PREFIX.length()))
		if not info is Dictionary or not info.has("id"):
			continue
		if info.get("version", "") != Network.PROTOCOL_VERSION:
			continue # andere Spielversion → nicht anzeigen
		var id: String = info["id"]
		# Lieber die echte LAN-Adresse anzeigen als 127.0.0.1.
		if found_hosts.has(id) and ip.begins_with("127.") \
				and not found_hosts[id]["ip"].begins_with("127."):
			ip = found_hosts[id]["ip"]
		if not found_hosts.has(id) or found_hosts[id]["ip"] != ip \
				or found_hosts[id]["players"] != info.get("players") \
				or found_hosts[id]["in_game"] != info.get("in_game"):
			changed = true
		info["ip"] = ip
		info["last_seen"] = Time.get_ticks_msec() / 1000.0
		found_hosts[id] = info
	if changed:
		hosts_changed.emit()


func _remove_old_hosts() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var changed := false
	for id in found_hosts.keys():
		if now - found_hosts[id]["last_seen"] > HOST_TIMEOUT:
			found_hosts.erase(id)
			changed = true
	if changed:
		hosts_changed.emit()


## Wohin wir die Suchanfrage schicken:
## - 255.255.255.255 (ganzes LAN)
## - x.y.z.255 für jede eigene Netzwerkkarte (hilft bei mehreren Netzwerken)
## - 127.0.0.1 (für Tests mit mehreren Instanzen auf einem PC)
func _broadcast_addresses() -> PackedStringArray:
	var result := PackedStringArray(["255.255.255.255", "127.0.0.1"])
	for address in IP.get_local_addresses():
		var parts := address.split(".")
		if parts.size() == 4 and not address.begins_with("127.") \
				and not address.begins_with("169.254."):
			var bc := "%s.%s.%s.255" % [parts[0], parts[1], parts[2]]
			if not bc in result:
				result.append(bc)
	return result
