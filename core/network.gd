extends Node
## Netzwerk-Kern (Autoload „Network“).
##
## Grundidee „host-autoritativ“:
## - Der Host (Peer-ID 1) ist der Chef. Er kennt die echte Spielerliste und
##   simuliert später die komplette Physik.
## - Clients schicken nur Wünsche (Eingaben, Brüll-Events) an den Host.
## - Der Host verteilt den gültigen Zustand an alle.
##
## Dieses Skript kümmert sich um: Host erstellen, beitreten, Spielerliste,
## Lobby-Einstellungen (Modus-Auswahl) und das Startsignal.
## Es liegt als Autoload unter /root/Network – auf allen PCs am gleichen Pfad,
## deshalb funktionieren die RPCs (Fernaufrufe) zwischen den PCs.

## Spielerliste hat sich geändert (jemand ist gekommen/gegangen).
signal players_changed
## Ein Spieler hat das Spiel verlassen (nur Peer-ID, z. B. für den Match-Ablauf).
signal player_left(peer_id: int)
## Client: Verbindung zum Host steht und wir wurden aufgenommen.
signal joined
## Verbindung fehlgeschlagen oder abgelehnt.
signal connection_failed(reason: String)
## Verbindung verloren (z. B. Host hat beendet).
signal disconnected(reason: String)
## Lobby-Einstellungen (z. B. gewählter Modus) wurden geändert.
signal lobby_changed
## Der Host hat das Spiel gestartet.
signal game_started(mode_id: String)
## Zurück in die Lobby (Match vorbei).
signal returned_to_lobby

## Spiel-Port (UDP). Muss in der Windows-Firewall erlaubt sein.
const PORT := 24680
const MAX_PLAYERS := 12
## Nur gleiche Versionen dürfen zusammen spielen.
const PROTOCOL_VERSION := "0.1"
const MAX_NAME_LENGTH := 16

## Feste Farben für bis zu 12 Walrosse (Index = Spielerfarbe).
const PLAYER_COLORS: Array[Color] = [
	Color("e6194b"), Color("3cb44b"), Color("ffe119"), Color("4363d8"),
	Color("f58231"), Color("911eb4"), Color("42d4f4"), Color("f032e6"),
	Color("bfef45"), Color("fabed4"), Color("469990"), Color("9a6324"),
]

## Peer-ID → { "name": String, "color": int }
var players: Dictionary = {}
## Name des Spielers an diesem PC.
var local_name := "Walross"
## Gewählter Spielmodus (ID aus config/spielmodi.cfg).
var lobby_mode_id := ""
## Läuft gerade ein Match? Dann nimmt der Host keine neuen Spieler auf.
var in_game := false
## Letzte Fehlermeldung (z. B. „Host weg“) – die Lobby zeigt sie an.
var last_message := ""
## Alle Spieler, die wir in dieser Sitzung gesehen haben – damit Namen und
## Farben auch nach dem Verlassen noch in Punktetafel/Statistik stehen.
var _known_players: Dictionary = {}


func _ready() -> void:
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


# ---------------------------------------------------------------------------
# Öffentliche Funktionen
# ---------------------------------------------------------------------------

## Sind wir mit einem Netzwerkspiel verbunden (als Host oder Client)?
func is_online() -> bool:
	var peer := multiplayer.multiplayer_peer
	return peer is ENetMultiplayerPeer \
		and peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED


## Sind wir der Host? (Nur sinnvoll, wenn is_online() true ist.)
func is_host() -> bool:
	return is_online() and multiplayer.is_server()


func my_id() -> int:
	return multiplayer.get_unique_id()


## Farbe eines Spielers (Weiß, falls unbekannt).
func player_color(peer_id: int) -> Color:
	var info: Dictionary = players.get(peer_id, _known_players.get(peer_id, {}))
	if info.has("color"):
		return PLAYER_COLORS[info["color"] % PLAYER_COLORS.size()]
	return Color.WHITE


func player_name(peer_id: int) -> String:
	var info: Dictionary = players.get(peer_id, _known_players.get(peer_id, {}))
	return info.get("name", "???")


## Neues Spiel hosten. Gibt OK oder einen Fehlercode zurück.
func host_game(player_name_text: String) -> Error:
	leave()
	var peer := ENetMultiplayerPeer.new()
	# Der Host zählt selbst als Spieler, daher MAX_PLAYERS - 1 Clients.
	var err := peer.create_server(PORT, MAX_PLAYERS - 1)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	local_name = _clean_name(player_name_text)
	players = {1: {"name": local_name, "color": 0}}
	_known_players = players.duplicate(true)
	in_game = false
	if not ModeRegistry.has_mode(lobby_mode_id) and not ModeRegistry.get_mode_ids().is_empty():
		lobby_mode_id = ModeRegistry.get_mode_ids()[0]
	players_changed.emit()
	LanDiscovery.start_advertising()
	print("[Netzwerk] Host gestartet auf Port %d" % PORT)
	return OK


## Einem Spiel beitreten. Das Ergebnis kommt später per Signal
## „joined“ oder „connection_failed“.
func join_game(address: String, player_name_text: String) -> Error:
	leave()
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(address.strip_edges(), PORT)
	if err != OK:
		return err
	multiplayer.multiplayer_peer = peer
	local_name = _clean_name(player_name_text)
	print("[Netzwerk] Verbinde mit %s:%d ..." % [address, PORT])
	return OK


## Verbindung trennen und alles zurücksetzen.
func leave() -> void:
	LanDiscovery.stop_advertising()
	if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	players.clear()
	_known_players.clear()
	in_game = false


## Host: Spielmodus in der Lobby auswählen (wird an alle verteilt).
func set_lobby_mode(mode_id: String) -> void:
	if is_host():
		_sync_lobby.rpc(mode_id)


## Host: Spiel starten. Alle PCs wechseln in den Modus.
func start_game() -> void:
	if not is_host():
		return
	in_game = true
	_start_game.rpc(lobby_mode_id)


## Host: Match ist vorbei, alle zurück in die Lobby.
func return_to_lobby() -> void:
	if not is_host():
		return
	in_game = false
	_return_to_lobby.rpc()


# ---------------------------------------------------------------------------
# Ereignisse von Godot
# ---------------------------------------------------------------------------

func _on_peer_connected(_peer_id: int) -> void:
	# Nichts tun: Der neue Client meldet sich gleich selbst per _register an.
	pass


func _on_peer_disconnected(peer_id: int) -> void:
	if not multiplayer.is_server():
		return
	if players.erase(peer_id):
		print("[Netzwerk] Spieler %d hat das Spiel verlassen" % peer_id)
		_sync_players.rpc(players)
		player_left.emit(peer_id)


func _on_connected_to_server() -> void:
	# Beim Host anmelden: Name und Version mitschicken.
	_register.rpc_id(1, local_name, PROTOCOL_VERSION)


func _on_connection_failed() -> void:
	leave()
	last_message = "Keine Verbindung zum Host möglich."
	connection_failed.emit(last_message)


func _on_server_disconnected() -> void:
	leave()
	last_message = "Die Verbindung zum Host wurde getrennt."
	disconnected.emit(last_message)


# ---------------------------------------------------------------------------
# RPCs (Fernaufrufe)
# ---------------------------------------------------------------------------

## Client → Host: „Ich möchte mitspielen.“
@rpc("any_peer", "reliable")
func _register(player_name_text: String, version: String) -> void:
	if not multiplayer.is_server():
		return
	var sender := multiplayer.get_remote_sender_id()
	var reason := ""
	if version != PROTOCOL_VERSION:
		reason = "Falsche Spielversion (Host: %s, du: %s)." % [PROTOCOL_VERSION, version]
	elif in_game:
		reason = "Das Match läuft bereits. Warte bis zur nächsten Lobby."
	elif players.size() >= MAX_PLAYERS:
		reason = "Das Spiel ist voll (%d Spieler)." % MAX_PLAYERS
	if reason != "":
		_rejected.rpc_id(sender, reason)
		# Kurz warten, damit die Nachricht noch ankommt, dann trennen.
		get_tree().create_timer(0.5).timeout.connect(func():
			if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
				multiplayer.multiplayer_peer.disconnect_peer(sender))
		return
	players[sender] = {"name": _clean_name(player_name_text), "color": _free_color()}
	print("[Netzwerk] %s ist beigetreten (ID %d)" % [players[sender]["name"], sender])
	_sync_players.rpc(players)
	_sync_lobby.rpc_id(sender, lobby_mode_id)
	_welcome.rpc_id(sender)


## Host → Client: Anmeldung abgelehnt.
@rpc("authority", "reliable")
func _rejected(reason: String) -> void:
	leave()
	last_message = reason
	connection_failed.emit(reason)


## Host → Client: Anmeldung angenommen.
@rpc("authority", "reliable")
func _welcome() -> void:
	joined.emit()


## Host → alle: aktuelle Spielerliste.
@rpc("authority", "reliable", "call_local")
func _sync_players(new_players: Dictionary) -> void:
	players = new_players
	_known_players.merge(new_players, true)
	players_changed.emit()


## Host → alle: Lobby-Einstellungen.
@rpc("authority", "reliable", "call_local")
func _sync_lobby(mode_id: String) -> void:
	lobby_mode_id = mode_id
	lobby_changed.emit()


## Host → alle: Los geht's!
@rpc("authority", "reliable", "call_local")
func _start_game(mode_id: String) -> void:
	in_game = true
	lobby_mode_id = mode_id
	game_started.emit(mode_id)


## Host → alle: zurück in die Lobby.
@rpc("authority", "reliable", "call_local")
func _return_to_lobby() -> void:
	in_game = false
	returned_to_lobby.emit()


# ---------------------------------------------------------------------------
# Hilfsfunktionen
# ---------------------------------------------------------------------------

func _clean_name(text: String) -> String:
	var cleaned := text.strip_edges().substr(0, MAX_NAME_LENGTH)
	return cleaned if cleaned != "" else "Walross"


## Erste Farbe, die noch niemand hat.
func _free_color() -> int:
	var used := {}
	for p in players.values():
		used[p["color"]] = true
	for i in PLAYER_COLORS.size():
		if not used.has(i):
			return i
	return 0
