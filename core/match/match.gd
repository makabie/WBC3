extends Node
## Match-Ablauf (Szene core/match/match.tscn).
##
## Wird auf allen PCs geladen, sobald der Host in der Lobby „Start“ drückt.
## Lädt den gewählten Spielmodus als Kind „Modus“ und steuert (nur auf dem
## Host) den Ablauf:
##
##   alle PCs geladen? → Runde vorbereiten → Countdown → Runde läuft
##   → Modus meldet Sieger → Punktestand zeigen → nächste Runde / Matchende
##
## Der Ablauf kennt nur die GameMode-Schnittstelle, keinen konkreten Modus.

const LOBBY_SCENE := "res://ui/main_menu.tscn"
const CEREMONY_SCENE := "res://ui/award_ceremony.tscn"
## So lange wird nach einer Runde der Punktestand gezeigt.
const ROUND_RESULT_TIME := 4.0
## Nach so vielen Sekunden geht es vom Endbildschirm automatisch zur Lobby.
const MATCH_END_AUTO_RETURN := 45.0
## So lange wartet der Host höchstens, bis alle PCs geladen haben.
const READY_TIMEOUT := 10.0

var mode: GameMode
## Peer-ID → { "punkte": int, "siege": int }
var scores: Dictionary = {}
var round_number := 0
var match_over := false

var _ready_peers: Dictionary = {}
var _round_running := false

@onready var hud: MatchHud = $HUD


func _ready() -> void:
	# Spielmodus laden (auf allen PCs gleich, damit RPC-Pfade passen)
	var mode_id := Network.lobby_mode_id
	var scene: PackedScene = load(ModeRegistry.get_scene_path(mode_id))
	mode = scene.instantiate()
	mode.name = "Modus"
	# Einstellungen kommen vom Host (samt Lobby-Optionen und --mode-set des
	# Hosts) – so spielen alle PCs mit denselben Zahlen.
	mode.settings = Network.match_settings.duplicate(true)
	var ids: Array = Network.players.keys()
	ids.sort()
	mode.player_ids.assign(ids)
	add_child(mode)
	move_child(mode, 0) # Modus unter das HUD zeichnen
	mode.setup_mode()
	hud.setup(self, ModeRegistry.get_mode_name(mode_id))

	Network.disconnected.connect(_on_disconnected)
	Network.returned_to_lobby.connect(_on_returned_to_lobby)
	Evening.ceremony_started.connect(_on_ceremony_started)
	InputSync.clear()
	InputSync.active = true

	if multiplayer.is_server():
		for id in ids:
			scores[id] = {"punkte": 0, "siege": 0}
		Stats.reset(ids)
		mode.round_finished.connect(_on_round_finished)
		mode.team_round_finished.connect(_finish_round)
		mode.points_awarded.connect(_on_points_awarded)
		mode.announcement.connect(func(text, duration): _show_message.rpc(text, duration, ""))
		mode.callout.connect(func(key): _callout.rpc(key))
		if mode.herd: # gilt so für jeden Modus mit Herde
			mode.herd.battle_cry_performed.connect(_on_battle_cry_performed)
		Network.player_left.connect(_on_player_left)
		_ready_peers[1] = true
		for id in ids: # Bots haben keinen PC, der etwas laden müsste
			if Network.is_bot(id):
				_ready_peers[id] = true
		_wait_for_players()
	else:
		_client_loaded.rpc_id(1)


func _exit_tree() -> void:
	Announcer.stop()
	InputSync.active = false
	InputSync.clear()
	Engine.time_scale = 1.0


# ---------------------------------------------------------------------------
# Ablauf (nur Host)
# ---------------------------------------------------------------------------

func _wait_for_players() -> void:
	var waited := 0.0
	while waited < READY_TIMEOUT:
		if Network.players.keys().all(func(id): return _ready_peers.has(id)):
			break
		await get_tree().create_timer(0.1).timeout
		waited += 0.1
	_sync_scores.rpc(scores)
	_next_round()


func _next_round() -> void:
	if match_over:
		return
	round_number += 1
	_round_running = false
	_set_round.rpc(round_number)
	if round_number == 1:
		# Für den Lasttest: Dauer vom Startsignal bis zur ersten Runde
		print("[Match] Runde 1 startet (%.2f s nach Matchstart)"
			% ((Time.get_ticks_msec() - Network.game_start_msec) / 1000.0))
	else:
		print("[Match] Runde %d startet" % round_number)
	mode.prepare_round(round_number)
	var countdown: float = mode.get_setting("countdown", 3.0)
	for i in range(ceili(countdown), 0, -1):
		_show_message.rpc(str(i), 0.9, "countdown")
		await get_tree().create_timer(1.0).timeout
		if match_over:
			return
	_show_message.rpc("LOS!", 0.8, "los")
	_round_running = true
	mode.begin_round()


func _on_round_finished(winner_id: int) -> void:
	var winners: Array[int] = []
	var text := "Niemand überlebt. Das Eis gewinnt!"
	if winner_id != 0 and scores.has(winner_id):
		winners.append(winner_id)
		text = "%s gewinnt die Runde!" % Extras.full_name(winner_id)
	_finish_round(winners, text)


## Host: Runde beenden. Jede bekannte ID in winner_ids bekommt einen
## Rundensieg (leer = niemand), text erscheint bei allen.
func _finish_round(winner_ids: Array[int], text: String) -> void:
	if not _round_running:
		return
	_round_running = false
	var winners := 0
	for id in winner_ids:
		if scores.has(id):
			scores[id]["siege"] += 1
			winners += 1
	_sync_scores.rpc(scores)
	print("[Match] Runde %d: %s  Punkte: %s" % [round_number, text, scores])
	_show_message.rpc(text, ROUND_RESULT_TIME, "rundensieg" if winners > 0 else "")
	await get_tree().create_timer(ROUND_RESULT_TIME).timeout
	mode.end_round()
	if match_over:
		return
	if mode.is_match_over(_column("siege"), round_number):
		_end_match()
	else:
		_next_round()


## Host: Urschrei (Battle Cry Stufe 3) → Ansager-Ruf bei allen.
func _on_battle_cry_performed(_peer_id: int, level: int, _loudness: float) -> void:
	if level >= 3:
		_callout.rpc("urschrei")


func _on_points_awarded(peer_id: int, points: int, reason: String) -> void:
	if not scores.has(peer_id):
		return
	scores[peer_id]["punkte"] += points
	_sync_scores.rpc(scores)
	_points_popup.rpc(peer_id, points, reason)


func _on_player_left(peer_id: int) -> void:
	_ready_peers.erase(peer_id)
	if match_over:
		return
	mode.on_player_left(peer_id)
	if Network.players.size() < 2:
		_show_message.rpc("Zu wenige Walrosse übrig!", 3.0, "")
		_end_match(false)


## Host: Match vorbei. regular = false (abgebrochen): Punkte und Statistik
## zählen für den Abend, ein Matchsieg nicht.
func _end_match(regular := true) -> void:
	match_over = true
	_round_running = false
	var winner := mode.get_match_winner(_column("siege"), _column("punkte"))
	print("[Match] Matchende! Sieger: %s  Statistik: %s" % [Network.player_name(winner), Stats.data])
	_sync_scores.rpc(scores)
	Stats.broadcast()
	Evening.record_match(winner if regular else 0, scores, Stats.data)
	_show_match_end.rpc(winner)
	await get_tree().create_timer(MATCH_END_AUTO_RETURN).timeout
	if is_inside_tree():
		back_to_lobby()


## Host: alle zurück in die Lobby (Knopf auf dem Endbildschirm).
func back_to_lobby() -> void:
	if Network.is_host():
		Network.return_to_lobby()


## Host: Siegerehrung für alle starten (Knopf auf dem Endbildschirm).
func start_ceremony() -> void:
	Evening.start_ceremony()


## Eine Spalte der Punktetabelle als Dictionary (Peer-ID → Wert).
func _column(key: String) -> Dictionary:
	var result := {}
	for id in scores:
		result[id] = scores[id][key]
	return result


# ---------------------------------------------------------------------------
# RPCs
# ---------------------------------------------------------------------------

## Client → Host: „Ich habe die Match-Szene geladen.“
@rpc("any_peer", "reliable")
func _client_loaded() -> void:
	_ready_peers[multiplayer.get_remote_sender_id()] = true


@rpc("authority", "reliable", "call_local")
func _set_round(number: int) -> void:
	round_number = number
	Engine.time_scale = 1.0
	hud.set_round(number)


@rpc("authority", "reliable", "call_local")
func _sync_scores(new_scores: Dictionary) -> void:
	scores = new_scores
	hud.update_scores(scores)


@rpc("authority", "reliable", "call_local")
func _show_message(text: String, duration: float, sound: String = "") -> void:
	hud.show_message(text, duration)
	if sound != "":
		Sfx.play(sound, 0.0, 0.0)


## Ansager-Ruf: übers Netz geht nur der Schlüssel, jeder PC spricht selbst.
@rpc("authority", "reliable", "call_local")
func _callout(key: String) -> void:
	Announcer.say(key)


@rpc("authority", "reliable", "call_local")
func _points_popup(peer_id: int, points: int, reason: String) -> void:
	hud.show_points_popup(peer_id, points, reason)


@rpc("authority", "reliable", "call_local")
func _show_match_end(winner_id: int) -> void:
	match_over = true
	Engine.time_scale = 1.0
	Sfx.play("fanfare", 0.0, 0.0)
	hud.show_match_end(winner_id, scores)


# ---------------------------------------------------------------------------
# Verlassen
# ---------------------------------------------------------------------------

## Spieler verlässt das Match (Esc-Menü).
func leave_match() -> void:
	Network.leave()
	get_tree().change_scene_to_file(LOBBY_SCENE)


func _on_disconnected(_reason: String) -> void:
	get_tree().change_scene_to_file(LOBBY_SCENE)


func _on_ceremony_started() -> void:
	print("[Match] Siegerehrung")
	get_tree().change_scene_to_file(CEREMONY_SCENE)


func _on_returned_to_lobby() -> void:
	print("[Match] Zurück zur Lobby")
	get_tree().change_scene_to_file(LOBBY_SCENE)
