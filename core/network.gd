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
## Lobby-Einstellungen (Modus-Auswahl, Lobby-Optionen des Modus) und das
## Startsignal samt fertiger Match-Einstellungen.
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
## Die Sitzung ist vorbei (leave()): Daten anderer Spieler wegwerfen.
signal session_ended

## Spiel-Port (UDP). Muss in der Windows-Firewall erlaubt sein.
const PORT := 24680
const MAX_PLAYERS := 12
## Nur gleiche Versionen dürfen zusammen spielen.
const PROTOCOL_VERSION := "0.10"
const MAX_NAME_LENGTH := 16

## Feste Farben für bis zu 12 Walrosse (Index = Spielerfarbe).
const PLAYER_COLORS: Array[Color] = [
	Color("e6194b"), Color("3cb44b"), Color("ffe119"), Color("4363d8"),
	Color("f58231"), Color("911eb4"), Color("42d4f4"), Color("f032e6"),
	Color("bfef45"), Color("fabed4"), Color("469990"), Color("9a6324"),
]

## Wunschfarbe des Spielers liegt in den Einstellungen (Abschnitt skin, -1 = egal).
const COLOR_WISH_SECTION := "skin"
const COLOR_WISH_KEY := "farbe"

## Peer-ID → { "name": String, "color": int }
var players: Dictionary = {}
## Name des Spielers an diesem PC.
var local_name := "Walross"
## Gewählter Spielmodus (ID aus config/spielmodi.cfg).
var lobby_mode_id := ""
## Lobby-Optionen des Modus (Schlüssel → Wert), gültig für lobby_mode_id.
## Nur der Host ändert sie; alle anderen bekommen sie per _sync_lobby.
var lobby_options: Dictionary = {}
## Die Einstellungen des laufenden Matches – vom Host berechnet und an alle
## verteilt, damit jeder PC mit denselben Zahlen spielt.
var match_settings: Dictionary = {}
## Läuft gerade ein Match? Dann nimmt der Host keine neuen Spieler auf.
var in_game := false
## Letzte Fehlermeldung (z. B. „Host weg“) – die Lobby zeigt sie an.
var last_message := ""
## Zeitpunkt (Time.get_ticks_msec) des letzten Matchstarts – für Messungen.
var game_start_msec := 0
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


## Farbindex eines Spielers (auch nach dem Verlassen), -1 = unbekannt.
func player_color_index(peer_id: int) -> int:
	var info: Dictionary = players.get(peer_id, _known_players.get(peer_id, {}))
	return info.get("color", -1)


## Eindeutiger Name unter den verbundenen Spielern (ohne Groß-/Kleinschreibung):
## Das zweite „Walross“ heißt „Walross 2“. Höchstens MAX_NAME_LENGTH Zeichen –
## bei Bedarf wird der Name vor der Nummer gekürzt.
func unique_name(wanted: String) -> String:
	var taken := {}
	for info in players.values():
		taken[str(info["name"]).to_lower()] = true
	if not taken.has(wanted.to_lower()):
		return wanted
	var number := 2
	while true:
		var suffix := " %d" % number
		var candidate := wanted.substr(0, MAX_NAME_LENGTH - suffix.length()).strip_edges() + suffix
		if not taken.has(candidate.to_lower()):
			return candidate
		number += 1
	return wanted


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
	players = {1: {"name": local_name, "color": _free_color(color_wish())}}
	_known_players = players.duplicate(true)
	in_game = false
	if not ModeRegistry.has_mode(lobby_mode_id) and not ModeRegistry.get_mode_ids().is_empty():
		lobby_mode_id = ModeRegistry.get_mode_ids()[0]
	lobby_options = ModeRegistry.default_options(lobby_mode_id)
	players_changed.emit()
	lobby_changed.emit()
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
	session_ended.emit()


## Host: Spielmodus in der Lobby auswählen (wird an alle verteilt).
## Ein anderer Modus startet mit seinen Standard-Optionen.
func set_lobby_mode(mode_id: String) -> void:
	if not is_host() or not ModeRegistry.has_mode(mode_id):
		return
	var options := lobby_options if mode_id == lobby_mode_id else ModeRegistry.default_options(mode_id)
	_sync_lobby.rpc(mode_id, options)


## Host: eine Lobby-Option setzen (wird an alle verteilt). Unbekannte
## Schlüssel oder Werte werden abgelehnt. Gibt true zurück, wenn der Wert gilt.
func set_lobby_option(key: String, value: Variant) -> bool:
	if not is_host() or not ModeRegistry.is_valid_option(lobby_mode_id, key, value):
		return false
	var options := lobby_options.duplicate(true)
	options[key] = value
	_sync_lobby.rpc(lobby_mode_id, options)
	return true


## Gespeicherte Wunschfarbe (-1 = egal oder ungültig). Gilt auf diesem PC für
## jede Lobby und jeden Modus; offline zeigt die Vorschau sie direkt an.
func color_wish() -> int:
	var wish: Variant = Settings.get_value(COLOR_WISH_SECTION, COLOR_WISH_KEY, -1)
	return wish if wish is int and wish >= 0 and wish < PLAYER_COLORS.size() else -1


## Wunschfarbe speichern und (falls verbunden) beim Host anfragen. Ist die
## Farbe schon vergeben, bleibt die bisherige. Im Match geht das nicht.
func request_color(index: int) -> void:
	Settings.set_value(COLOR_WISH_SECTION, COLOR_WISH_KEY, index)
	if is_host():
		_apply_color_request(1, index)
	elif is_online():
		_request_color.rpc_id(1, index)


## Ist diese Farbe schon von einem anderen Spieler belegt?
func color_taken_by_other(index: int, peer_id: int) -> bool:
	for id in players:
		if id != peer_id and players[id]["color"] == index:
			return true
	return false


## Host: Spiel starten. Alle PCs wechseln in den Modus.
func start_game() -> void:
	if not is_host():
		return
	in_game = true
	_start_game.rpc(lobby_mode_id, ModeRegistry.effective_settings(lobby_mode_id, lobby_options))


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
	# Beim Host anmelden: Name, Version und Wunschfarbe mitschicken.
	_register.rpc_id(1, local_name, PROTOCOL_VERSION, color_wish())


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
## (wish hat einen Standardwert, damit ältere Versionen noch die Meldung
## „Falsche Spielversion“ bekommen.)
@rpc("any_peer", "reliable")
func _register(player_name_text: String, version: String, wish: int = -1) -> void:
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
	# Namen sind je Lobby eindeutig – die Abend-Wertung (Evening) zählt nach Namen.
	players[sender] = {"name": unique_name(_clean_name(player_name_text)), "color": _free_color(wish)}
	print("[Netzwerk] %s ist beigetreten (ID %d)" % [players[sender]["name"], sender])
	_sync_players.rpc(players)
	_sync_lobby.rpc_id(sender, lobby_mode_id, lobby_options)
	_welcome.rpc_id(sender)


## Client → Host: „Ich hätte gern diese Farbe.“
@rpc("any_peer", "reliable")
func _request_color(index: int) -> void:
	if multiplayer.is_server():
		_apply_color_request(multiplayer.get_remote_sender_id(), index)


## Host: Farbwunsch prüfen und ggf. übernehmen. Gibt true zurück, wenn die
## Farbe jetzt dem Spieler gehört.
func _apply_color_request(sender: int, index: int) -> bool:
	if not players.has(sender) or in_game:
		return false
	if index < 0 or index >= PLAYER_COLORS.size() or color_taken_by_other(index, sender):
		return false
	if players[sender]["color"] != index:
		players[sender]["color"] = index
		_sync_players.rpc(players)
	return true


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


## Host → alle: Lobby-Einstellungen (Modus und seine Optionen).
@rpc("authority", "reliable", "call_local")
func _sync_lobby(mode_id: String, options: Dictionary) -> void:
	lobby_mode_id = mode_id
	lobby_options = options
	lobby_changed.emit()


## Host → alle: Los geht's! new_settings sind die fertigen Einstellungen des
## Modus (Config + Lobby-Optionen + Test-Überschreibungen des Hosts).
@rpc("authority", "reliable", "call_local")
func _start_game(mode_id: String, new_settings: Dictionary) -> void:
	in_game = true
	lobby_mode_id = mode_id
	match_settings = new_settings
	game_start_msec = Time.get_ticks_msec()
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


## Die Wunschfarbe, falls frei – sonst die erste Farbe, die noch niemand hat.
func _free_color(wish: int = -1) -> int:
	var used := {}
	for p in players.values():
		used[p["color"]] = true
	if wish >= 0 and wish < PLAYER_COLORS.size() and not used.has(wish):
		return wish
	for i in PLAYER_COLORS.size():
		if not used.has(i):
			return i
	return 0
