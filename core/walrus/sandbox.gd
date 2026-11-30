extends Node2D
## Übungsplatz: Walross-Steuerung ausprobieren.
##
## Allein (ohne Netzwerk): im Godot-Editor diese Szene öffnen und F6 drücken.
## Du spielst gegen 3 Bots. Fällt nur noch einer übrig, geht es neu los.
##
## Übers Netzwerk (Test der Synchronisation):
##   Godot.exe --path . res://core/walrus/sandbox.tscn -- --host --autostart=3
##   Godot.exe --path . res://core/walrus/sandbox.tscn -- --join=127.0.0.1
## Mit --bot steuert ein Bot das eigene Walross.

const ICE_RADIUS := 380.0

var _restarting := false
var _started := false

@onready var herd: WalrusHerd = $Herde


func _ready() -> void:
	var args := DevArgs.parse()
	herd.bot_safe_radius = ICE_RADIUS * 0.6
	InputSync.active = true
	DevArgs.screenshot_if_requested(self)
	if args.has("host"):
		Network.host_game(args.get("name", "Host"))
		Network.players_changed.connect(func():
			if not _started and Network.players.size() >= int(args.get("autostart", "2")):
				_start_round())
	elif args.has("join"):
		Network.join_game(args["join"], args.get("name", "Gast"))
	else:
		# „Du“ bekommt die Wunschfarbe aus „Mein Walross“, die Bots die nächsten.
		var mine := maxi(Network.color_wish(), 0)
		var n := Network.PLAYER_COLORS.size()
		Network.players = {
			1: {"name": "Du", "color": mine},
			2: {"name": "Bot Bernd", "color": (mine + 1) % n},
			3: {"name": "Bot Berta", "color": (mine + 2) % n},
			4: {"name": "Bot Bruno", "color": (mine + 3) % n},
		}
		_start_round()
	if args.has("quit"):
		await get_tree().create_timer(float(args["quit"])).timeout
		Network.leave()
		await get_tree().create_timer(0.3).timeout
		get_tree().quit()


func _exit_tree() -> void:
	InputSync.active = false
	InputSync.clear()


func _start_round() -> void:
	_started = true
	var ids: Array = Network.players.keys()
	var starts := {}
	for i in ids.size():
		starts[ids[i]] = Vector2.from_angle(TAU * i / ids.size()) * ICE_RADIUS * 0.7
	herd.spawn_walruses(starts)
	if not Network.is_online():
		for id in ids:
			if id != 1:
				herd.add_bot(id)
	herd.set_controls_enabled(true)
	_restarting = false


func _physics_process(_delta: float) -> void:
	if not multiplayer.is_server() or not _started:
		return
	for w in herd.get_alive_walruses():
		if w.position.length() > ICE_RADIUS:
			var pusher := w.get_recent_pusher()
			print("[Übungsplatz] %s ist ins Wasser gefallen (geschubst von: %s)"
				% [w.display_name, Network.player_name(pusher) if pusher else "niemand"])
			w.fall_into_water()
	if not _restarting and herd.get_alive_walruses().size() <= 1:
		_restarting = true
		await get_tree().create_timer(2.0).timeout
		_start_round()


func _draw() -> void:
	draw_rect(Rect2(-2000, -2000, 4000, 4000), Color(0.05, 0.2, 0.4))
	draw_circle(Vector2.ZERO, ICE_RADIUS + 6, Color(0.75, 0.88, 0.95))
	draw_circle(Vector2.ZERO, ICE_RADIUS, Color(0.9, 0.96, 1.0))
