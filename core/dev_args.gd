class_name DevArgs
## Test-Hilfe: Argumente beim Start auswerten.
##
## Beispiel (alles nach dem einzelnen „--“ gehört dem Spiel):
##   Godot.exe --path . -- --name=Horst --host
##   Godot.exe --path . -- --name=Erna --join=127.0.0.1
##   Godot.exe --path . -- --search
## Siehe README, Abschnitt „Mit mehreren Instanzen testen“.


## Gibt die Argumente als Dictionary zurück: „--name=Horst“ → {"name": "Horst"},
## „--host“ → {"host": ""}.
static func parse() -> Dictionary:
	var result := {}
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("--"):
			continue
		var text := arg.substr(2)
		var eq := text.find("=")
		if eq == -1:
			result[text] = ""
		else:
			result[text.substr(0, eq)] = text.substr(eq + 1)
	return result


## --quit=SEK: nach SEK Sekunden Verbindung trennen und beenden. Läuft über
## einen Timer des SceneTree weiter, auch wenn die Szene wechselt (z. B. ins Match).
static func quit_if_requested(tree: SceneTree) -> void:
	var args := parse()
	if args.has("quit"):
		tree.create_timer(float(args["quit"])).timeout.connect(_quit_now.bind(tree))


static func _quit_now(tree: SceneTree) -> void:
	print("[Test] Beenden (--quit)")
	Network.leave()
	await tree.create_timer(0.3).timeout
	tree.quit()


## --screenshot=PFAD: speichert ein Bildschirmfoto (nach --screenshot-delay=SEK, Standard 2)
## (nur mit Fenster, nicht mit --headless).
static func screenshot_if_requested(node: Node) -> void:
	var args := parse()
	if not args.has("screenshot"):
		return
	var tree := node.get_tree()
	await tree.create_timer(float(args.get("screenshot-delay", "2.0"))).timeout
	var image := tree.root.get_texture().get_image()
	if image:
		image.save_png(args["screenshot"])
