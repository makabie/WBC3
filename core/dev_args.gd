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
