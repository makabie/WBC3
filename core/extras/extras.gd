extends Node
## Extras pro Spieler (Autoload „Extras“): Skin, eigene Brüll-Sounds und das
## Foto als Walross-Gesicht.
##
## - Lädt die eigenen Extras von der Platte (Skin: Einstellungen, Abschnitt
##   „skin“; Sounds: <Einstellungs-Verzeichnis>/extras/<name>.pcm;
##   Foto: <Einstellungs-Verzeichnis>/extras/foto.png).
## - Verteilt sie in der Lobby über den Host an alle Mitspieler: in Teilen zu
##   höchstens 16 KB, mit Quittung. Pro Empfänger sind höchstens 4 Teile
##   unquittiert unterwegs (im Match nur 1 Teil, höchstens alle 0,1 s) – so
##   bleibt die Leitung frei für Startsignal und Spielzustand.
## - Prüft alles, was ankommt (Host und Client): nur bekannte Schlüssel,
##   Größenlimit, lückenlose Teile, Format-Prüfung des Typs.
## - Liefert dem Spiel zu einer Peer-ID das Aussehen samt Foto (get_look), den Namen
##   samt Titel (full_name) und die Stimme (play_voice). Fehlt etwas, gilt der
##   Standard.
##
## Fremde Extras liegen nur im Arbeitsspeicher und verschwinden mit der Sitzung.
##
## Ablauf: Nach dem Beitreten schickt der Client _hello und seine eigenen
## Extras an den Host. Der Host prüft, speichert und reicht sie an alle
## anderen weiter; Neuen schickt er nach _hello den ganzen Bestand.
##
## Test-Hilfe: --extras-test füllt alle Elementtypen mit Maximalgrößen (ohne
## zu speichern) und meldet in der Konsole, wann alle fremden Extras da sind.

## Ein Element eines Spielers hat sich geändert (neu, ersetzt oder gelöscht).
signal changed(peer_id: int, key: String)
## Die Zahl der Spieler, bei denen noch übertragen wird, hat sich geändert.
signal transfer_changed

## Größe eines Teils in Byte.
const CHUNK := 16384
## Unquittierte Teile pro Empfänger in der Lobby.
const WINDOW_LOBBY := 4
## Im Match: 1 Teil, höchstens alle 0,1 s.
const MATCH_INTERVAL := 0.1
## Eigene Änderungen werden so lange nach der letzten Eingabe verschickt.
const SEND_DELAY := 0.5
## Eigene Sounds: Schlüssel (= Name des Standard-Sounds) in Anzeige-Reihenfolge.
const VOICE_KEYS: Array[String] = ["schrei_1", "schrei_2", "schrei_3", "platsch_schrei"]
const VOICE_NAMES: Array[String] = ["Grunzen", "Brüllen", "Urschrei", "Platsch-Schrei"]
## Bekannte Schlüssel → Obergrenze in Byte.
const LIMITS := {
	"skin": 1024,
	"schrei_1": VoiceClip.MAX_BYTES,
	"schrei_2": VoiceClip.MAX_BYTES,
	"schrei_3": VoiceClip.MAX_BYTES,
	"platsch_schrei": VoiceClip.MAX_BYTES,
	"foto": FacePhoto.MAX_BYTES,
}
## Unterordner (im Einstellungs-Verzeichnis) für eigene Sounds und das Foto
const EXTRAS_DIR := "extras/"

## Test-Hilfe: statt RPCs wird diese Funktion aufgerufen:
## send_hook.call(art, empfänger, argumente: Array) mit art = "chunk", "ack" oder "hello".
var send_hook := Callable()

## Eigene Extras: Schlüssel → Bytes
var _own: Dictionary = {}
var _own_look: WalrusLook = null
## Fremde Extras (nur im Arbeitsspeicher): Peer-ID → { Schlüssel → Bytes }
var _foreign: Dictionary = {}
## Peer-ID → WalrusLook (Zwischenspeicher)
var _looks: Dictionary = {}
## "peer/key" (eigene: nur "key") → AudioStreamWAV oder null (Zwischenspeicher)
var _voices: Dictionary = {}
## Empfänger → Array von Aufträgen {owner, key, data, offset}
var _queues: Dictionary = {}
## Empfänger → unquittierte Teile
var _inflight: Dictionary = {}
## Empfänger → Zeitpunkt (s) des letzten Teils
var _last_send: Dictionary = {}
## "owner/key" → {"total": int, "data": PackedByteArray}
var _incoming: Dictionary = {}
## Peer-IDs, die schon einmal in der Spielerliste standen
var _seen: Dictionary = {}
## Schlüssel → Zeitpunkt (s), ab dem das eigene Element verschickt wird
var _publish_at: Dictionary = {}
var _pending_count := 0
var _test_mode := false
## Bei wie vielen Spielern zuletzt „alles da“ gemeldet wurde (Test-Hilfe)
var _complete_logged := 0
var _session_start := 0.0


func _ready() -> void:
	Network.joined.connect(_on_joined)
	Network.players_changed.connect(_on_players_changed)
	Network.returned_to_lobby.connect(_prune_departed)
	Network.session_ended.connect(reset_session)
	if DevArgs.parse().has("extras-test"):
		_test_mode = true
		fill_for_test()
	else:
		load_own()


func _process(_delta: float) -> void:
	_tick(_now())


# ---------------------------------------------------------------------------
# Zugriff
# ---------------------------------------------------------------------------

## Aussehen eines Spielers (die eigene ID liest den lokalen Bestand – so
## wirkt der Skin auch offline im Übungsplatz).
func get_look(peer_id: int) -> WalrusLook:
	if peer_id == _my_id():
		if _own_look == null:
			_own_look = _make_look(peer_id)
		return _own_look
	if not _looks.has(peer_id):
		_looks[peer_id] = _make_look(peer_id)
	return _looks[peer_id]


func _make_look(peer_id: int) -> WalrusLook:
	var look := WalrusLook.from_bytes(get_data(peer_id, "skin"))
	var photo := get_data(peer_id, "foto")
	if not photo.is_empty():
		look.photo = FacePhoto.to_texture(photo)
		look.photo_icon = FacePhoto.to_icon(photo)
	return look


## Name mit Titel, z. B. „Horst, der Schreckliche“.
func full_name(peer_id: int) -> String:
	var player_name := Network.player_name(peer_id)
	var title := get_look(peer_id).title
	return "%s, %s" % [player_name, title] if title != "" else player_name


## Bytes eines Elements (leer, wenn nicht vorhanden).
func get_data(peer_id: int, key: String) -> PackedByteArray:
	if peer_id == _my_id():
		return _own.get(key, PackedByteArray())
	return _foreign.get(peer_id, {}).get(key, PackedByteArray())


func get_own(key: String) -> PackedByteArray:
	return _own.get(key, PackedByteArray())


## Eigener Sound eines Spielers als Stream (null = keiner, Standard gilt).
func get_voice(peer_id: int, key: String) -> AudioStreamWAV:
	if not key in VOICE_KEYS:
		return null
	# Die eigene ID hat einen eigenen Zwischenspeicher (offline ist sie 1 –
	# wie die des Hosts, sobald man beitritt).
	var slot := key if peer_id == _my_id() else "%d/%s" % [peer_id, key]
	if not _voices.has(slot):
		_voices[slot] = VoiceClip.to_stream(get_data(peer_id, key))
	return _voices[slot]


## Spielt die Stimme eines Spielers: seine Aufnahme, sonst den Standard-Sound
## gleichen Namens (für „platsch_schrei“ gibt es keinen – dann passiert nichts).
## Gibt true zurück, wenn die eigene Aufnahme lief.
func play_voice(peer_id: int, key: String, volume_db: float = 0.0) -> bool:
	var stream := get_voice(peer_id, key)
	if stream:
		Sfx.play_stream(stream, volume_db)
		return true
	Sfx.play(key, volume_db)
	return false


## Welche eigenen Sounds fehlen noch?
func missing_voices() -> Array[String]:
	var result: Array[String] = []
	for key in VOICE_KEYS:
		if not _own.has(key):
			result.append(key)
	return result


## Eigenes Element setzen: prüfen, speichern, nach `send_delay` Sekunden an
## die Mitspieler schicken. Gibt false zurück, wenn die Daten ungültig sind.
func set_own(key: String, bytes: PackedByteArray, send_delay: float = 0.0) -> bool:
	if not is_valid(key, bytes):
		return false
	_own[key] = bytes
	if not _test_mode:
		_save_own(key, bytes)
	_own_changed(key, send_delay)
	return true


## Eigenes Element löschen (Standard gilt wieder).
func clear_own(key: String, send_delay: float = 0.0) -> void:
	if not LIMITS.has(key):
		return
	_own.erase(key)
	if not _test_mode:
		_delete_own(key)
	_own_changed(key, send_delay)


## Spieler, mit denen gerade noch Extras ausgetauscht werden.
func pending_peers() -> Array[int]:
	var result: Array[int] = []
	for recipient: int in _queues:
		if not _queues[recipient].is_empty() or _inflight.get(recipient, 0) > 0:
			result.append(recipient)
	for slot: String in _incoming:
		var owner_id := int(slot.get_slice("/", 0))
		if not owner_id in result:
			result.append(owner_id)
	return result


## Prüft ein Element nach Schlüssel, Größe und Format.
func is_valid(key: String, bytes: PackedByteArray) -> bool:
	if not LIMITS.has(key) or bytes.is_empty() or bytes.size() > LIMITS[key]:
		return false
	if key in VOICE_KEYS:
		return VoiceClip.is_valid(bytes)
	match key:
		"skin":
			return WalrusLook.parse_skin(bytes) is Dictionary
		"foto":
			return FacePhoto.is_valid(bytes)
	return false


# ---------------------------------------------------------------------------
# Laden und Speichern
# ---------------------------------------------------------------------------

## Eigene Extras von der Platte laden. Ungültiges wird ignoriert (Standard).
func load_own() -> void:
	_own.clear()
	_own_look = null
	var skin := WalrusLook.from_dict({
		"hut": Settings.get_value("skin", "hut", ""),
		"brille": Settings.get_value("skin", "brille", ""),
		"schnurrbart": Settings.get_value("skin", "schnurrbart", ""),
		"titel": Settings.get_value("skin", "titel", ""),
	})
	if not skin.is_default():
		_own["skin"] = skin.to_bytes()
	_voices.clear()
	for key: String in LIMITS:
		if key == "skin":
			continue
		var path := _file_path(key)
		if not FileAccess.file_exists(path):
			continue
		# Größe vor dem Lesen prüfen – eine riesige Datei wird gar nicht erst geladen
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null or file.get_length() > LIMITS[key]:
			continue
		var bytes := file.get_buffer(file.get_length())
		if is_valid(key, bytes):
			_own[key] = bytes


## Speicherort eines eigenen Elements, das als Datei liegt (Sounds, Foto).
func _file_path(key: String) -> String:
	if key == "foto":
		return Settings.base_dir + EXTRAS_DIR + "foto.png"
	return Settings.base_dir + EXTRAS_DIR + key + ".pcm"


func _save_own(key: String, bytes: PackedByteArray) -> void:
	if key in VOICE_KEYS or key == "foto":
		# Erst in eine Nebendatei schreiben, dann umbenennen – ein Abbruch
		# mitten im Schreiben hinterlässt so keine halbe Datei.
		var path := _file_path(key)
		DirAccess.make_dir_recursive_absolute(path.get_base_dir())
		var file := FileAccess.open(path + ".tmp", FileAccess.WRITE)
		if file == null:
			push_warning("„%s“ konnte nicht gespeichert werden." % key)
			return
		file.store_buffer(bytes)
		file.close()
		if DirAccess.rename_absolute(path + ".tmp", path) != OK:
			push_warning("„%s“ konnte nicht gespeichert werden." % key)
		return
	match key:
		"skin":
			var look := WalrusLook.from_bytes(bytes)
			Settings.set_values("skin", {"hut": look.hat, "brille": look.glasses,
				"schnurrbart": look.mustache, "titel": look.title})


func _delete_own(key: String) -> void:
	if key in VOICE_KEYS or key == "foto":
		if FileAccess.file_exists(_file_path(key)):
			DirAccess.remove_absolute(_file_path(key))
		return
	match key:
		"skin":
			Settings.set_values("skin", {"hut": "", "brille": "", "schnurrbart": "", "titel": ""})


## Test-Hilfe (--extras-test): alle Elementtypen mit Maximalgröße füllen.
func fill_for_test() -> void:
	var look := WalrusLook.new()
	look.hat = "krone"
	look.glasses = "monokel"
	look.mustache = "kaiser"
	look.title = "Lasttest-Walross Nr. %d" % (OS.get_process_id() % 100)
	var skin := look.to_dict()
	var base_size := JSON.stringify(skin).to_utf8_buffer().size()
	# Füllfeld so wählen, dass das JSON genau LIMITS["skin"] Byte groß ist
	skin["fuellung"] = "x".repeat(LIMITS["skin"] - base_size - 14)
	_own["skin"] = JSON.stringify(skin).to_utf8_buffer()
	assert(_own["skin"].size() == LIMITS["skin"])
	for i in VOICE_KEYS.size():
		var clip := PackedFloat32Array()
		clip.resize(VoiceClip.MAX_BYTES / 2)
		for j in clip.size():
			clip[j] = 0.5 * sin(TAU * (150.0 + 50.0 * i) * j / VoiceClip.RATE)
		_own[VOICE_KEYS[i]] = VoiceClip.to_bytes(clip)
	_own["foto"] = FacePhoto.make_test_photo(OS.get_process_id())
	_own_look = null
	_voices.clear()


func _own_changed(key: String, send_delay: float) -> void:
	_own_look = null
	_voices.erase(key)
	changed.emit(_my_id(), key)
	if send_delay <= 0.0:
		_publish_at.erase(key)
		_publish_own(key)
	else:
		_publish_at[key] = _now() + send_delay


# ---------------------------------------------------------------------------
# Verteilen (Senderseite)
# ---------------------------------------------------------------------------

## Eigenes Element an alle schicken (Client: an den Host; Host: an alle).
func _publish_own(key: String) -> void:
	if not Network.is_online():
		return
	var data: PackedByteArray = _own.get(key, PackedByteArray())
	if Network.is_host():
		for id: int in Network.players:
			if id != 1 and not Network.is_bot(id):
				_enqueue(id, 1, key, data)
	else:
		_enqueue(1, _my_id(), key, data)


## Auftrag einreihen. Eine neue Fassung ersetzt den alten Auftrag desselben
## Elements (und beginnt wieder bei Offset 0). Leere Daten = „gelöscht“.
func _enqueue(recipient: int, owner_id: int, key: String, data: PackedByteArray) -> void:
	var queue: Array = _queues.get(recipient, [])
	var job := {"owner": owner_id, "key": key, "data": data, "offset": 0}
	for i in queue.size():
		if queue[i]["owner"] == owner_id and queue[i]["key"] == key:
			queue[i] = job
			return
	queue.append(job)
	_queues[recipient] = queue


## Ein Schritt: verzögerte eigene Änderungen verschicken, Teile senden.
func _tick(now: float) -> void:
	for key: String in _publish_at.keys():
		if now >= _publish_at[key]:
			_publish_at.erase(key)
			_publish_own(key)
	for recipient: int in _queues.keys():
		_pump(recipient, now)
	var count := pending_peers().size()
	if count != _pending_count:
		_pending_count = count
		transfer_changed.emit()
	if _test_mode:
		_log_completion()


## Sendet an einen Empfänger so viele Teile, wie das Fenster erlaubt.
func _pump(recipient: int, now: float) -> void:
	var queue: Array = _queues.get(recipient, [])
	var window := 1 if Network.in_game else WINDOW_LOBBY
	while not queue.is_empty() and _inflight.get(recipient, 0) < window:
		if Network.in_game and now - _last_send.get(recipient, -1000.0) < MATCH_INTERVAL:
			break
		var job: Dictionary = queue[0]
		var data: PackedByteArray = job["data"]
		var offset: int = job["offset"]
		var part := data.slice(offset, mini(offset + CHUNK, data.size()))
		_send("chunk", recipient, [job["owner"], job["key"], data.size(), offset, part])
		_inflight[recipient] = _inflight.get(recipient, 0) + 1
		_last_send[recipient] = now
		job["offset"] = offset + part.size()
		if job["offset"] >= data.size():
			queue.pop_front()


## Quittung von `sender` erhalten.
func _handle_ack(sender: int) -> void:
	if _inflight.has(sender):
		_inflight[sender] = maxi(0, _inflight[sender] - 1)


## Host: Ein Neuer möchte den ganzen Bestand.
func _handle_hello(sender: int) -> void:
	if not Network.players.has(sender):
		return
	for key: String in _own:
		_enqueue(sender, 1, key, _own[key])
	for owner_id: int in _foreign:
		if owner_id == sender:
			continue
		for key: String in _foreign[owner_id]:
			_enqueue(sender, owner_id, key, _foreign[owner_id][key])


# ---------------------------------------------------------------------------
# Empfangen
# ---------------------------------------------------------------------------

## Ein Teil ist angekommen. Gibt true zurück, wenn quittiert werden muss
## (auch bei ungültigen Daten, sonst hängt der Sender).
func _handle_chunk(sender: int, as_server: bool, owner_id: int, key: String, total: int,
		offset: int, data: PackedByteArray) -> bool:
	if as_server:
		if not Network.players.has(sender):
			return false
		owner_id = sender # niemand liefert für andere
	elif sender != 1:
		return false
	if owner_id == _my_id() or not LIMITS.has(key):
		return true
	var slot := "%d/%s" % [owner_id, key]
	if total < 0 or total > LIMITS[key] or data.size() > CHUNK:
		_incoming.erase(slot)
		return true
	if offset == 0:
		_incoming.erase(slot)
		if total == 0:
			_remove_foreign(owner_id, key, as_server)
			return true
		_incoming[slot] = {"total": total, "data": PackedByteArray()}
	var transfer: Dictionary = _incoming.get(slot, {})
	if transfer.is_empty() or transfer["total"] != total or transfer["data"].size() != offset \
			or data.is_empty() or offset + data.size() > total:
		_incoming.erase(slot)
		return true
	transfer["data"].append_array(data)
	if transfer["data"].size() < total:
		return true
	_incoming.erase(slot)
	if is_valid(key, transfer["data"]):
		_store_foreign(owner_id, key, transfer["data"], as_server)
	return true


func _store_foreign(owner_id: int, key: String, bytes: PackedByteArray, as_server: bool) -> void:
	if not _foreign.has(owner_id):
		_foreign[owner_id] = {}
	_foreign[owner_id][key] = bytes
	_looks.erase(owner_id)
	_voices.erase("%d/%s" % [owner_id, key])
	changed.emit(owner_id, key)
	if as_server:
		_relay(owner_id, key, bytes)


func _remove_foreign(owner_id: int, key: String, as_server: bool) -> void:
	if _foreign.has(owner_id) and _foreign[owner_id].erase(key):
		if _foreign[owner_id].is_empty():
			_foreign.erase(owner_id)
		_looks.erase(owner_id)
		_voices.erase("%d/%s" % [owner_id, key])
		changed.emit(owner_id, key)
	if as_server:
		_relay(owner_id, key, PackedByteArray())


## Host: an alle anderen Clients weiterreichen.
func _relay(owner_id: int, key: String, bytes: PackedByteArray) -> void:
	for id: int in Network.players:
		if id != 1 and id != owner_id and not Network.is_bot(id):
			_enqueue(id, owner_id, key, bytes)


# ---------------------------------------------------------------------------
# Spieler kommen und gehen
# ---------------------------------------------------------------------------

func _on_joined() -> void:
	_session_start = _now()
	_complete_logged = 0
	_send("hello", 1, [])
	for key: String in _own:
		_enqueue(1, _my_id(), key, _own[key])


func _on_players_changed() -> void:
	if _session_start == 0.0:
		_session_start = _now()
	for id: int in Network.players:
		_seen[id] = true
	# Wer weg ist: Aufträge an ihn und für ihn enden sofort.
	for recipient: int in _queues.keys():
		if _seen.has(recipient) and not Network.players.has(recipient):
			_drop_recipient(recipient)
	for recipient: int in _queues:
		_queues[recipient] = _queues[recipient].filter(func(job: Dictionary) -> bool:
			return not (_seen.has(job["owner"]) and not Network.players.has(job["owner"])))
	for slot: String in _incoming.keys():
		var owner_id := int(slot.get_slice("/", 0))
		if _seen.has(owner_id) and not Network.players.has(owner_id):
			_incoming.erase(slot)
	_prune_departed()


## Daten von Spielern, die gegangen sind, löschen – aber erst in der Lobby,
## denn im Match ist ihr Walross noch zu sehen. Gelöscht wird nur, wer vorher
## in der Liste stand (Kanal 1 kann die Spielerliste auf Kanal 0 überholen).
func _prune_departed() -> void:
	if Network.in_game:
		return
	for owner_id: int in _foreign.keys():
		if _seen.has(owner_id) and not Network.players.has(owner_id):
			var keys: Array = _foreign[owner_id].keys()
			_foreign.erase(owner_id)
			_looks.erase(owner_id)
			for key: String in keys:
				_voices.erase("%d/%s" % [owner_id, key])
				changed.emit(owner_id, key)


func _drop_recipient(recipient: int) -> void:
	_queues.erase(recipient)
	_inflight.erase(recipient)
	_last_send.erase(recipient)


## Sitzung vorbei: alles Fremde, alle Warteschlangen und Zähler weg.
func reset_session() -> void:
	var removed: Array = _foreign.keys()
	_foreign.clear()
	_looks.clear()
	_voices.clear()
	_queues.clear()
	_inflight.clear()
	_last_send.clear()
	_incoming.clear()
	_seen.clear()
	_publish_at.clear()
	_session_start = 0.0
	_complete_logged = 0
	for owner_id: int in removed:
		changed.emit(owner_id, "")
	if _pending_count != 0:
		_pending_count = 0
		transfer_changed.emit()


# ---------------------------------------------------------------------------
# Netzwerk
# ---------------------------------------------------------------------------

func _send(kind: String, recipient: int, args: Array) -> void:
	if send_hook.is_valid():
		send_hook.call(kind, recipient, args)
		return
	if not Network.is_online():
		return
	match kind:
		"chunk":
			_chunk.rpc_id(recipient, args[0], args[1], args[2], args[3], args[4])
		"ack":
			_ack.rpc_id(recipient)
		"hello":
			_hello.rpc_id(recipient)


## Client → Host: „Schick mir alles.“
@rpc("any_peer", "call_remote", "reliable", 1)
func _hello() -> void:
	if multiplayer.is_server():
		_handle_hello(multiplayer.get_remote_sender_id())


## Ein Teil eines Elements (Client → Host oder Host → Client).
@rpc("any_peer", "call_remote", "reliable", 1)
func _chunk(owner_id: int, key: String, total: int, offset: int, data: PackedByteArray) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if _handle_chunk(sender, multiplayer.is_server(), owner_id, key, total, offset, data):
		_send("ack", sender, [])


## Quittung für ein Teil.
@rpc("any_peer", "call_remote", "reliable", 1)
func _ack() -> void:
	_handle_ack(multiplayer.get_remote_sender_id())


# ---------------------------------------------------------------------------
# Hilfsfunktionen
# ---------------------------------------------------------------------------

func _my_id() -> int:
	return Network.my_id()


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


## Test-Hilfe: meldet, wann alle fremden Extras da sind (je Spielerzahl einmal).
func _log_completion() -> void:
	if _complete_logged == Network.players.size() or not Network.is_online() or Network.players.size() < 2:
		return
	for id: int in Network.players:
		if id == _my_id() or Network.is_bot(id):
			continue
		for key: String in LIMITS:
			if get_data(id, key).is_empty():
				return
	_complete_logged = Network.players.size()
	print("[Extras] Alle fremden Extras da (%d Spieler, %s) nach %.2f s" % [
		Network.players.size(), "Match" if Network.in_game else "Lobby", _now() - _session_start])
