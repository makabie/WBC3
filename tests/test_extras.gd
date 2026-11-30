extends SceneTree
## Automatischer Test der Extras (Skin, Stimme, Speichern, Verteilen) – ohne Netzwerk.
## Start: Godot_console.exe --headless --path . -s res://tests/test_extras.gd
##
## Die Übertragung wird ohne echte Verbindung geprüft: Statt RPCs landen
## gesendete Teile über Extras.send_hook in einer Liste, empfangene Teile
## werden direkt an _handle_chunk() übergeben.

const TEST_DIR := "user://test_extras/"

var _fails := 0
## Erst nach den Autoloads laden (das Skript nutzt Network und Settings)
var EXTRAS_SCRIPT: GDScript
## Vom Prüfling „gesendet“: [art, empfänger, argumente]
var _sent: Array = []


func _initialize() -> void:
	# Autoloads sind hier noch nicht garantiert fertig → einen Frame warten
	await process_frame
	var settings: Node = root.get_node("Settings")
	var network: Node = root.get_node("Network")
	EXTRAS_SCRIPT = load("res://core/extras/extras.gd")
	# Eigenes Verzeichnis, damit der Test nichts beim Spieler verstellt
	DirAccess.make_dir_recursive_absolute(TEST_DIR)
	settings.path = TEST_DIR + "einstellungen.cfg"
	settings.base_dir = TEST_DIR
	settings.reload()

	_test_look()
	_test_profile_names(settings)
	_test_validation()
	_test_persistence(settings)
	_test_assembly(network)
	_test_rejections(network)
	_test_delete_and_hello(network)
	_test_window(network)
	_test_cleanup(network)
	_test_colors(network)
	_test_voice_clip()
	_test_voice_persistence()
	_test_voice_transfer(network)

	network.players = {}
	network.in_game = false
	DirAccess.remove_absolute(TEST_DIR + "einstellungen.cfg")
	DirAccess.remove_absolute(TEST_DIR + "extras")
	# play_voice() hat Sounds gestartet – vor dem Beenden anhalten
	for player: AudioStreamPlayer in root.get_node("Sfx").get_children():
		player.stop()
		player.stream = null
	await create_timer(0.5).timeout # Audio-Server gibt Wiedergaben verzögert frei
	DirAccess.remove_absolute(TEST_DIR)
	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


# ---------------------------------------------------------------------------
# Skin und Titel
# ---------------------------------------------------------------------------

func _test_look() -> void:
	print("Skin und Titel")
	_check(WalrusLook.clean_title("  der\nSchreck\u0007liche  ") == "derSchreckliche",
		"Steuerzeichen werden entfernt")
	_check(WalrusLook.clean_title("x".repeat(40)).length() == WalrusLook.MAX_TITLE_LENGTH,
		"Titel wird auf 24 Zeichen gekürzt")
	_check(WalrusLook.clean_title("Böse\u202edrehen") == "Bösedrehen", "Schreibrichtungs-Zeichen werden entfernt")
	var look := WalrusLook.from_dict({"hut": "rakete", "brille": 5, "schnurrbart": "kaiser", "titel": ["x"]})
	_check(look.hat == "" and look.glasses == "" and look.mustache == "kaiser" and look.title == "",
		"Unbekannte Werte werden zu „keiner“")
	var round_trip := WalrusLook.from_bytes(_skin("krone", "der Große").to_bytes())
	_check(round_trip.hat == "krone" and round_trip.title == "der Große", "Skin übersteht JSON hin und zurück")
	_check(WalrusLook.from_bytes("kein json".to_utf8_buffer()).is_default(), "Kaputter Skin ergibt Standard")


func _test_profile_names(settings: Node) -> void:
	print("Profilnamen")
	_check(settings.is_valid_profile("horst_2-b"), "a–z, 0–9, _ und - sind erlaubt")
	for bad in ["", "Horst", "../weg", "a b", "ä", "x".repeat(40)]:
		_check(not settings.is_valid_profile(bad), "„%s“ wird abgelehnt" % bad)


func _test_validation() -> void:
	print("Prüfung")
	var extras: Node = EXTRAS_SCRIPT.new()
	_check(extras.is_valid("skin", _skin("zylinder", "").to_bytes()), "Gültiger Skin wird angenommen")
	_check(not extras.is_valid("rakete", _skin("zylinder", "").to_bytes()), "Unbekannter Schlüssel wird abgelehnt")
	_check(not extras.is_valid("skin", "[1, 2]".to_utf8_buffer()), "Skin muss ein JSON-Objekt sein")
	var big := ("{\"titel\": \"%s\"}" % "x".repeat(2000)).to_utf8_buffer()
	_check(not extras.is_valid("skin", big), "Zu großer Skin wird abgelehnt")
	extras.fill_for_test()
	var test_skin: PackedByteArray = extras.get_own("skin")
	_check(test_skin.size() == extras.LIMITS["skin"] and extras.is_valid("skin", test_skin),
		"--extras-test füllt den Skin bis zur Obergrenze (%d Byte)" % test_skin.size())
	extras.free()


func _test_persistence(settings: Node) -> void:
	print("Speichern und Neustart")
	var extras: Node = EXTRAS_SCRIPT.new()
	extras.load_own()
	_check(extras.get_look(1).is_default(), "Ohne gespeicherten Skin gilt der Standard")
	var bytes := _skin("wikingerhelm", "der Erste").to_bytes()
	_check(extras.set_own("skin", bytes), "Eigener Skin wird gesetzt")
	extras.free()

	# „Neustart“: Einstellungen neu von der Platte, neue Extras-Instanz
	settings.reload()
	var restarted: Node = EXTRAS_SCRIPT.new()
	restarted.load_own()
	_check(restarted.get_own("skin") == bytes, "Skin ist nach dem Neustart byteweise gleich")
	_check(restarted.get_look(1).hat == "wikingerhelm", "Hut ist nach dem Neustart noch da")
	restarted.clear_own("skin")
	settings.reload()
	restarted.load_own()
	_check(restarted.get_own("skin").is_empty(), "Gelöschter Skin bleibt gelöscht")

	# Beschädigte Werte und beschädigte Datei
	settings.set_values("skin", {"hut": "rakete", "brille": 42, "titel": "ok\u0001"})
	settings.reload()
	restarted.load_own()
	var look: WalrusLook = restarted.get_look(1)
	_check(look.hat == "" and look.glasses == "" and look.title == "ok", "Beschädigte Werte ergeben Standard")
	var file := FileAccess.open(settings.path, FileAccess.WRITE)
	file.store_string("[skin\nhut=\"krone")
	file.close()
	print("  (Die folgende ConfigFile-Fehlermeldung ist gewollt.)")
	settings.reload()
	restarted.load_own()
	_check(restarted.get_look(1).is_default(), "Beschädigte Datei ergibt Standard")
	restarted.free()


# ---------------------------------------------------------------------------
# Übertragung
# ---------------------------------------------------------------------------

func _new_extras() -> Node:
	_sent.clear()
	var extras: Node = EXTRAS_SCRIPT.new()
	extras.send_hook = func(kind: String, recipient: int, args: Array): _sent.append([kind, recipient, args])
	return extras


func _players(network: Node, ids: Array) -> void:
	var players := {}
	for id in ids:
		players[id] = {"name": "Spieler %d" % id, "color": ids.find(id)}
	network.players = players


## Schickt `bytes` in Teilen der Größe `part` an den Prüfling.
func _deliver(extras: Node, sender: int, as_server: bool, owner_id: int, key: String,
		bytes: PackedByteArray, part: int) -> bool:
	var all_acked := true
	var offset := 0
	while offset < bytes.size():
		var piece := bytes.slice(offset, mini(offset + part, bytes.size()))
		all_acked = extras._handle_chunk(sender, as_server, owner_id, key, bytes.size(), offset, piece) and all_acked
		offset += piece.size()
	return all_acked


func _chunks_to(recipient: int) -> Array:
	return _sent.filter(func(s): return s[0] == "chunk" and s[1] == recipient)


func _test_assembly(network: Node) -> void:
	print("Zusammensetzen")
	_players(network, [1, 2, 3])
	var extras := _new_extras()
	var changes: Array = []
	extras.changed.connect(func(id, key): changes.append([id, key]))
	var bytes := _skin("krone", "König der Scholle").to_bytes()
	# Host: Teil von Spieler 2 in drei Stücken, behauptet aber, für 3 zu liefern
	_check(_deliver(extras, 2, true, 3, "skin", bytes, 30), "Jedes Teil wird quittiert")
	_check(extras.get_data(2, "skin") == bytes, "Host setzt die Teile zusammen")
	_check(extras.get_data(3, "skin").is_empty(), "Niemand liefert für andere (Absender zählt)")
	_check(changes == [[2, "skin"]], "Signal „changed“ kommt genau einmal")
	_check(extras.full_name(2) == "Spieler 2, König der Scholle", "Name mit Titel: %s" % extras.full_name(2))
	_check(extras.get_look(2).hat == "krone", "Look enthält den Hut")

	extras._tick(100.0)
	var to_3 := _chunks_to(3)
	_check(to_3.size() == 1 and to_3[0][2][0] == 2 and to_3[0][2][4] == bytes,
		"Host reicht den Skin an Spieler 3 weiter")
	_check(_chunks_to(2).is_empty(), "Der Besitzer bekommt seinen Skin nicht zurück")
	_check(extras.pending_peers() == [3], "Bis zur Quittung zählt Spieler 3 als „lädt noch“")
	extras._handle_ack(3)
	extras._tick(100.1)
	_check(extras.pending_peers().is_empty(), "Nach der Quittung lädt niemand mehr")

	# Neustart bei Offset 0: halber alter Transfer, dann neue Fassung
	var newer := _skin("pudelmuetze", "").to_bytes()
	extras._handle_chunk(2, true, 2, "skin", bytes.size(), 0, bytes.slice(0, 20))
	_check(extras.pending_peers() == [2], "Halber Transfer zählt als „lädt noch“")
	_deliver(extras, 2, true, 2, "skin", newer, 10)
	_check(extras.get_look(2).hat == "pudelmuetze", "Teil mit Offset 0 beginnt neu")

	# Client: nimmt nur vom Host an
	var client := _new_extras()
	_check(_deliver(client, 1, false, 5, "skin", bytes, 100), "Client quittiert Teile vom Host")
	_check(client.get_look(5).title == "König der Scholle", "Client speichert unter dem Besitzer")
	extras.free()
	client.free()


func _test_rejections(network: Node) -> void:
	print("Abgelehnt")
	_players(network, [1, 2, 3])
	var extras := _new_extras()
	var bytes := _skin("krone", "").to_bytes()

	_check(not extras._handle_chunk(9, true, 9, "skin", bytes.size(), 0, bytes), "Host: Fremd-Absender wird ignoriert")
	_check(extras.get_data(9, "skin").is_empty(), "… und nichts gespeichert")
	var client := _new_extras()
	_check(not client._handle_chunk(2, false, 2, "skin", bytes.size(), 0, bytes), "Client: nur der Host darf liefern")
	_check(client.get_data(2, "skin").is_empty(), "… und nichts gespeichert")
	client.free()

	# Falscher Offset: Lücke → Transfer verworfen
	extras._handle_chunk(2, true, 2, "skin", bytes.size(), 0, bytes.slice(0, 10))
	_check(extras._handle_chunk(2, true, 2, "skin", bytes.size(), 15, bytes.slice(15)), "Falscher Offset wird quittiert")
	extras._handle_chunk(2, true, 2, "skin", bytes.size(), 10, bytes.slice(10))
	_check(extras.get_data(2, "skin").is_empty(), "Falscher Offset verwirft den Transfer")

	# Überlänge
	_check(extras._handle_chunk(2, true, 2, "skin", 5000, 0, bytes), "Überlänge wird quittiert")
	_check(extras.get_data(2, "skin").is_empty() and extras._incoming.is_empty(), "Überlänge wird verworfen")
	extras._handle_chunk(2, true, 2, "skin", 10, 0, bytes)
	_check(extras.get_data(2, "skin").is_empty(), "Teil länger als angekündigt wird verworfen")

	# Unbekannter Schlüssel
	_check(extras._handle_chunk(2, true, 2, "rakete", bytes.size(), 0, bytes), "Unbekannter Schlüssel wird quittiert")
	_check(extras._foreign.is_empty() and extras._incoming.is_empty(), "Unbekannter Schlüssel wird verworfen")

	# Vollständig, aber ungültig
	var junk := "{kein json".to_utf8_buffer()
	extras._handle_chunk(2, true, 2, "skin", junk.size(), 0, junk)
	_check(extras.get_data(2, "skin").is_empty(), "Ungültiger Inhalt wird nicht gespeichert")
	extras._tick(100.0)
	_check(_chunks_to(3).is_empty(), "Ungültiges wird nicht weitergereicht")
	extras.free()


func _test_delete_and_hello(network: Node) -> void:
	print("Löschen und Bestand für Neue")
	_players(network, [1, 2, 3])
	var extras := _new_extras()
	var bytes := _skin("krone", "").to_bytes()
	_deliver(extras, 2, true, 2, "skin", bytes, 1000)
	extras._tick(100.0)
	extras._handle_ack(3)
	_sent.clear()
	_check(extras._handle_chunk(2, true, 2, "skin", 0, 0, PackedByteArray()), "Löschen wird quittiert")
	_check(extras.get_data(2, "skin").is_empty(), "total = 0 löscht das Element")
	extras._tick(100.2)
	var to_3 := _chunks_to(3)
	_check(to_3.size() == 1 and to_3[0][2][2] == 0, "Löschen wird weitergereicht")

	# Neuer Spieler 4 sagt hallo: bekommt Host-Skin und fremde Skins, nicht den eigenen
	_deliver(extras, 2, true, 2, "skin", bytes, 1000)
	extras._own["skin"] = _skin("zylinder", "Gastgeber").to_bytes()
	_players(network, [1, 2, 3, 4])
	_deliver(extras, 4, true, 4, "skin", _skin("", "Neuling").to_bytes(), 1000)
	_sent.clear()
	extras._handle_hello(4)
	extras._tick(101.0)
	var owners := _chunks_to(4).map(func(s): return s[2][0])
	owners.sort()
	_check(owners == [1, 2], "Neuer bekommt Host- und fremde Skins, nicht den eigenen (%s)" % [owners])
	extras.free()


func _test_window(network: Node) -> void:
	print("Sendefenster")
	_players(network, [1, 2])
	network.in_game = false
	var extras := _new_extras()
	for owner_id in range(10, 17):
		extras._enqueue(2, owner_id, "skin", _skin("krone", "Nr. %d" % owner_id).to_bytes())
	extras._tick(100.0)
	_check(_chunks_to(2).size() == 4, "Lobby: höchstens 4 unquittierte Teile")
	extras._tick(100.5)
	_check(_chunks_to(2).size() == 4, "Ohne Quittung geht nichts mehr raus")
	extras._handle_ack(2)
	extras._tick(101.0)
	_check(_chunks_to(2).size() == 5, "Eine Quittung gibt genau ein Teil frei")

	# Neue Fassung ersetzt den wartenden Auftrag
	extras._enqueue(2, 16, "skin", _skin("", "neu").to_bytes())
	var queued: Array = extras._queues[2].filter(func(job): return job["owner"] == 16)
	_check(queued.size() == 1 and WalrusLook.from_bytes(queued[0]["data"]).title == "neu",
		"Neue Fassung ersetzt den alten Auftrag")

	# Im Match: 1 Teil, höchstens alle 0,1 s
	network.in_game = true
	for i in 5:
		extras._handle_ack(2)
	_sent.clear()
	extras._tick(200.0)
	extras._handle_ack(2)
	extras._tick(200.05)
	_check(_chunks_to(2).size() == 1, "Match: höchstens ein Teil alle 0,1 s")
	extras._tick(200.11)
	_check(_chunks_to(2).size() == 2, "Match: nach 0,1 s kommt das nächste Teil")
	network.in_game = false
	extras.free()


func _test_cleanup(network: Node) -> void:
	print("Aufräumen")
	_players(network, [1, 2, 3])
	var extras := _new_extras()
	extras._on_players_changed()
	var bytes := _skin("krone", "").to_bytes()
	_deliver(extras, 2, true, 2, "skin", bytes, 1000)
	_deliver(extras, 3, true, 3, "skin", bytes, 1000)
	var client_data := _skin("monokel", "").to_bytes()
	# Daten von 7 kommen (über Kanal 1) vor der Spielerliste an
	extras._handle_chunk(1, false, 7, "skin", client_data.size(), 0, client_data)

	# Spieler 2 geht mitten im Match: Aufträge enden sofort, Daten bleiben
	network.in_game = true
	_players(network, [1, 3])
	extras._on_players_changed()
	_check(not extras._queues.has(2), "Aufträge an Gegangene enden sofort")
	_check(not extras.get_data(2, "skin").is_empty(), "Im Match bleibt der Skin des Gegangenen")
	network.in_game = false
	extras._prune_departed()
	_check(extras.get_data(2, "skin").is_empty(), "In der Lobby wird er gelöscht")
	_check(not extras.get_data(7, "skin").is_empty(), "Wer nie in der Liste stand, wird nicht gelöscht")

	extras.reset_session()
	_check(extras._foreign.is_empty() and extras._queues.is_empty() and extras._inflight.is_empty()
		and extras._incoming.is_empty(), "Sitzungsende leert Fremdes, Warteschlangen und Zähler")
	extras.free()

	# Network.leave() meldet das Sitzungsende
	var autoload: Node = root.get_node("Extras")
	autoload._foreign[42] = {"skin": bytes}
	network.leave()
	_check(autoload.get_data(42, "skin").is_empty(), "Network.leave() leert fremde Extras")


func _test_colors(network: Node) -> void:
	print("Farben")
	network.in_game = false
	network.players = {1: {"name": "Host", "color": 0}, 2: {"name": "Gast", "color": 1}}
	_check(not network._apply_color_request(2, 0), "Vergebene Farbe wird nicht übernommen")
	_check(network.players[2]["color"] == 1, "… der Spieler behält seine Farbe")
	_check(network._apply_color_request(2, 5) and network.players[2]["color"] == 5, "Freie Farbe wird übernommen")
	_check(not network._apply_color_request(2, 12) and not network._apply_color_request(2, -1),
		"Farbe außerhalb des Bereichs wird abgelehnt")
	_check(not network._apply_color_request(9, 6), "Unbekannter Absender wird abgelehnt")
	network.in_game = true
	_check(not network._apply_color_request(2, 6), "Im Match ist kein Wechsel möglich")
	network.in_game = false
	_check(network._free_color(0) == 1, "Belegter Wunsch → erste freie Farbe")
	_check(network._free_color(7) == 7, "Freier Wunsch wird erfüllt")
	_check(network._free_color(-1) == 1, "Ohne Wunsch → erste freie Farbe")


# ---------------------------------------------------------------------------
# Stimme
# ---------------------------------------------------------------------------

func _test_voice_clip() -> void:
	print("Aufnahme aufbereiten")
	# 0,5 s Stille, 1 s Ton (48 kHz, halbe Lautstärke), 0,5 s Stille
	var samples := _silence(48000, 0.5)
	samples.append_array(_tone(48000, 1.0, 0.5))
	samples.append_array(_silence(48000, 0.5))
	var result := VoiceClip.process(samples, 48000.0)
	var bytes: PackedByteArray = result["bytes"]
	_check(result["error"] == "" and VoiceClip.is_valid(bytes), "Aufnahme wird angenommen")
	var seconds := VoiceClip.duration(bytes)
	_check(seconds > 0.98 and seconds < 1.1, "Stille am Rand wird abgeschnitten (%.2f s)" % seconds)
	var peak := 0
	for i in bytes.size() / 2:
		peak = maxi(peak, absi(bytes.decode_s16(i * 2)))
	var peak_db := linear_to_db(peak / 32767.0)
	_check(absf(peak_db - VoiceClip.TARGET_PEAK_DB) < 0.2, "Spitze wird auf −1 dB angehoben (%.2f dB)" % peak_db)
	_check(bytes.decode_s16(0) == 0 and bytes.decode_s16(bytes.size() - 2) == 0, "Ein- und Ausblenden (kein Knacksen)")

	var long: Dictionary = VoiceClip.process(_tone(44100, 5.0, 0.8), 44100.0)
	_check(long["bytes"].size() == VoiceClip.MAX_BYTES, "Lange Aufnahme wird auf 3 s begrenzt")
	_check(VoiceClip.resample(_tone(44100, 1.0, 0.5), 44100.0).size() == VoiceClip.RATE,
		"Abtastung auf 22 050 Hz")
	_check(VoiceClip.resample(_tone(16000, 1.0, 0.5), 16000.0).size() == VoiceClip.RATE,
		"Kleinere Quell-Rate wird hochgerechnet")
	_check(VoiceClip.process(_tone(48000, 1.0, 0.005), 48000.0)["error"] == VoiceClip.TOO_QUIET,
		"Leiser als −40 dB wird abgelehnt")
	_check(VoiceClip.process(_tone(48000, 0.1, 0.8), 48000.0)["error"] == VoiceClip.TOO_QUIET,
		"Kürzer als 0,2 s wird abgelehnt")
	_check(VoiceClip.process(PackedFloat32Array(), 48000.0)["error"] != "", "Leere Aufnahme wird abgelehnt")

	_check(not VoiceClip.is_valid(PackedByteArray([1, 2, 3])), "Ungerade Bytezahl wird abgelehnt")
	_check(not VoiceClip.is_valid(PackedByteArray()), "Leere Bytes werden abgelehnt")
	var too_long := PackedByteArray()
	too_long.resize(VoiceClip.MAX_BYTES + 2)
	_check(not VoiceClip.is_valid(too_long), "Länger als 3 s wird abgelehnt")
	var stream := VoiceClip.to_stream(bytes)
	_check(stream != null and stream.format == AudioStreamWAV.FORMAT_16_BITS and stream.mix_rate == VoiceClip.RATE
		and not stream.stereo and stream.data == bytes, "Bytes → abspielbarer Stream (16 Bit, mono, 22 050 Hz)")
	_check(VoiceClip.to_stream(too_long) == null, "Ungültige Bytes ergeben keinen Stream")


func _test_voice_persistence() -> void:
	print("Stimme speichern und Neustart")
	var extras: Node = EXTRAS_SCRIPT.new()
	extras.load_own()
	_check(extras.missing_voices().size() == 4, "Ohne Aufnahmen fehlen alle vier Sounds")
	_check(extras.get_voice(1, "schrei_2") == null, "Ohne Aufnahme gibt es keine eigene Stimme")
	_check(not extras.play_voice(1, "schrei_2"), "play_voice nimmt ohne Aufnahme den Standard-Sound")
	_check(not extras.play_voice(1, "platsch_schrei"), "Platsch-Schrei ohne Aufnahme: nichts Eigenes")
	var bytes: PackedByteArray = VoiceClip.process(_tone(48000, 1.2, 0.6), 48000.0)["bytes"]
	_check(extras.set_own("schrei_2", bytes), "Eigener Sound wird gesetzt")
	_check(not extras.set_own("schrei_3", PackedByteArray([1, 2, 3])), "Ungültiger Sound wird nicht gesetzt")
	_check(extras.play_voice(1, "schrei_2"), "play_voice nimmt die eigene Aufnahme")
	_check(FileAccess.file_exists(TEST_DIR + "extras/schrei_2.pcm")
		and not FileAccess.file_exists(TEST_DIR + "extras/schrei_2.pcm.tmp"), "Sound liegt als .pcm auf der Platte")
	extras.free()

	var restarted: Node = EXTRAS_SCRIPT.new()
	restarted.load_own()
	_check(restarted.get_own("schrei_2") == bytes, "Sound ist nach dem Neustart byteweise gleich")
	_check(restarted.missing_voices() == ["schrei_1", "schrei_3", "platsch_schrei"], "Nur die übrigen fehlen noch")
	_check(restarted.get_voice(1, "schrei_2") != null, "Nach dem Neustart erklingt die eigene Stimme")

	# Beschädigte Datei (ungerade Länge) ergibt Standard
	var file := FileAccess.open(TEST_DIR + "extras/schrei_1.pcm", FileAccess.WRITE)
	file.store_buffer(PackedByteArray([1, 2, 3]))
	file.close()
	restarted.load_own()
	_check(restarted.get_own("schrei_1").is_empty(), "Beschädigte Datei ergibt Standard")
	DirAccess.remove_absolute(TEST_DIR + "extras/schrei_1.pcm")

	restarted.clear_own("schrei_2")
	_check(not FileAccess.file_exists(TEST_DIR + "extras/schrei_2.pcm"), "„Standard“ löscht die Datei")
	_check(not restarted.play_voice(1, "schrei_2"), "Danach gilt wieder der Standard-Sound")
	restarted.load_own()
	_check(restarted.get_own("schrei_2").is_empty(), "Gelöschter Sound bleibt gelöscht")

	restarted.fill_for_test()
	var all_full := true
	for key: String in restarted.VOICE_KEYS:
		var test_bytes: PackedByteArray = restarted.get_own(key)
		all_full = all_full and test_bytes.size() == VoiceClip.MAX_BYTES and restarted.is_valid(key, test_bytes)
	_check(all_full, "--extras-test füllt alle vier Sounds bis zur Obergrenze")
	restarted.free()


func _test_voice_transfer(network: Node) -> void:
	print("Stimme verteilen")
	_players(network, [1, 2, 3])
	network.in_game = false
	var extras := _new_extras()
	var bytes := PackedByteArray()
	bytes.resize(VoiceClip.MAX_BYTES)
	for i in bytes.size():
		bytes[i] = i % 251
	_check(_deliver(extras, 2, true, 2, "schrei_3", bytes, extras.CHUNK), "Alle Teile werden quittiert")
	_check(extras.get_data(2, "schrei_3") == bytes, "Host setzt den Sound aus 16-KB-Teilen zusammen")
	var stream: AudioStreamWAV = extras.get_voice(2, "schrei_3")
	_check(stream != null and stream.data == bytes, "Mitspieler hören den Sound von Spieler 2")
	_check(extras.play_voice(2, "schrei_3") and not extras.play_voice(3, "schrei_3"),
		"play_voice: Aufnahme für Spieler 2, Standard für Spieler 3")
	var parts := ceili(float(bytes.size()) / extras.CHUNK)
	for i in parts:
		extras._tick(100.0 + i)
		for j in extras.WINDOW_LOBBY:
			extras._handle_ack(3)
	_check(_chunks_to(3).size() == parts, "Host reicht den Sound in %d Teilen weiter" % parts)
	_check(extras.is_valid("platsch_schrei", bytes) and not extras.is_valid("schrei_1", PackedByteArray([0])),
		"Prüfung der Sound-Schlüssel")
	_deliver(extras, 2, true, 2, "schrei_1", bytes.slice(0, 101), 50)
	_check(extras.get_data(2, "schrei_1").is_empty(), "Kaputter Sound wird nicht gespeichert")
	_check(extras._handle_chunk(2, true, 2, "schrei_1", VoiceClip.MAX_BYTES + 2, 0, bytes.slice(0, 10))
		and extras._incoming.is_empty(), "Überlanger Sound wird verworfen")

	# Neue Fassung ersetzt den Zwischenspeicher, Löschen führt zum Standard
	var newer := bytes.slice(0, 2000)
	_deliver(extras, 2, true, 2, "schrei_3", newer, 1000)
	_check(extras.get_voice(2, "schrei_3").data == newer, "Neue Fassung ersetzt die alte Stimme")
	extras._handle_chunk(2, true, 2, "schrei_3", 0, 0, PackedByteArray())
	_check(extras.get_voice(2, "schrei_3") == null, "Gelöschter Sound → wieder Standard")
	extras.free()


# ---------------------------------------------------------------------------
# Hilfsfunktionen
# ---------------------------------------------------------------------------

func _tone(rate: int, seconds: float, amplitude: float) -> PackedFloat32Array:
	var samples := PackedFloat32Array()
	samples.resize(int(rate * seconds))
	for i in samples.size():
		samples[i] = amplitude * sin(TAU * 220.0 * i / rate)
	return samples


func _silence(rate: int, seconds: float) -> PackedFloat32Array:
	var samples := PackedFloat32Array()
	samples.resize(int(rate * seconds))
	return samples


func _skin(hat: String, title: String) -> WalrusLook:
	var look := WalrusLook.new()
	look.hat = hat
	look.title = title
	return look


func _check(condition: bool, text: String) -> void:
	print(("  ✓ " if condition else "  ✗ ") + text)
	if not condition:
		_fails += 1
