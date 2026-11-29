extends Control
## Hauptmenü / Lobby. Wird im nächsten Schritt zur richtigen Lobby ausgebaut.
## Vorerst nur Test über Kommandozeile (siehe core/dev_args.gd).


func _ready() -> void:
	var args := DevArgs.parse()
	var player_name: String = args.get("name", "Walross")
	Network.players_changed.connect(func(): print("[Test] Spieler: ", Network.players))
	Network.joined.connect(func(): print("[Test] Beigetreten als ID ", Network.my_id()))
	Network.connection_failed.connect(func(r): print("[Test] Fehlgeschlagen: ", r))
	Network.disconnected.connect(func(r): print("[Test] Getrennt: ", r))
	LanDiscovery.hosts_changed.connect(func(): print("[Test] Gefunden: ", LanDiscovery.found_hosts.values().map(func(h): return "%s @ %s (%d/%d, %s)" % [h.name, h.ip, h.players, h.max, h.mode])))
	if args.has("host"):
		print("[Test] Host: ", error_string(Network.host_game(player_name)))
	elif args.has("join"):
		print("[Test] Join: ", error_string(Network.join_game(args["join"], player_name)))
	elif args.has("search"):
		LanDiscovery.start_search()
	if args.has("quit"):
		await get_tree().create_timer(float(args["quit"])).timeout
		Network.leave()
		await get_tree().create_timer(0.3).timeout
		get_tree().quit()
