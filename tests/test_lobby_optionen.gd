extends SceneTree
## Automatischer Test der Lobby-Optionen (Deklaration in config/spielmodi.cfg,
## Prüfung, fertige Match-Einstellungen).
## Start: Godot_console.exe --headless --path . -s res://tests/test_lobby_optionen.gd

var _fails := 0


func _initialize() -> void:
	# Autoloads sind hier noch nicht garantiert fertig → einen Frame warten
	await process_frame
	var registry: Node = root.get_node("ModeRegistry")
	var network: Node = root.get_node("Network")

	# --- Deklaration ---
	var options: Array = registry.get_lobby_options("eisscholle")
	_check(options.size() >= 1 and options[0]["key"] == "scholle", "Eisscholle deklariert die Option „scholle“")
	_check(options.size() >= 1 and options[0]["werte"].keys() == ["klassisch", "donut", "treibeis", "zufall"],
		"Scholle: Klassisch, Donut, Treibeis, Zufall")
	_check(options.size() >= 2 and options[1]["key"] == "zufallsevents" and not options[1].has("werte"),
		"Eisscholle deklariert das Häkchen „zufallsevents“")
	_check(options.size() >= 3 and options[2]["key"] == "powerups" and not options[2].has("werte"),
		"Eisscholle deklariert das Häkchen „powerups“")
	var arena_options: Array = registry.get_lobby_options("arena")
	_check(arena_options.size() == 1 and arena_options[0]["key"] == "powerups" and not arena_options[0].has("werte"),
		"Arena deklariert das Häkchen „powerups“")
	_check(registry.get_lobby_options("gibt_es_nicht").is_empty(), "Unbekannter Modus hat keine Optionen")

	# --- Standardwerte ---
	_check(registry.default_options("eisscholle") == {"scholle": "klassisch", "zufallsevents": true, "powerups": true},
		"Standard ist der Wert aus dem Abschnitt (%s)" % registry.default_options("eisscholle"))

	_check(registry.default_options("arena") == {"powerups": true}, "Arena: Power-ups standardmäßig an")
	var arena_off: Dictionary = registry.effective_settings("arena", {"powerups": false}, "")
	_check(arena_off.get("powerups") == false and arena_off.get("powerup_pizza") == true,
		"Arena: Häkchen aus, Einzelschalter bleiben in der Config")

	# --- Prüfung ---
	_check(registry.is_valid_option("eisscholle", "scholle", "donut"), "Donut ist erlaubt")
	_check(registry.is_valid_option("eisscholle", "scholle", "zufall"), "Zufall ist erlaubt")
	_check(registry.is_valid_option("eisscholle", "scholle", "treibeis"), "Treibeis ist erlaubt")
	_check(not registry.is_valid_option("eisscholle", "scholle", "lava"), "Unbekannter Wert wird abgelehnt")
	_check(not registry.is_valid_option("eisscholle", "scholle", true), "Falscher Typ wird abgelehnt")
	_check(registry.is_valid_option("eisscholle", "zufallsevents", false), "Häkchen: false ist erlaubt")
	_check(not registry.is_valid_option("eisscholle", "zufallsevents", "nein"), "Häkchen: Text wird abgelehnt")
	_check(not registry.is_valid_option("eisscholle", "siege_fuer_match", 1), "Keine Option → abgelehnt")
	_check(not registry.is_valid_option("eisscholle", "quatsch", "donut"), "Unbekannter Schlüssel wird abgelehnt")

	# --- Effektive Einstellungen ---
	var plain: Dictionary = registry.effective_settings("eisscholle", {}, "")
	_check(not plain.has("lobby_optionen"), "Optionsliste steckt nicht in den Einstellungen")
	_check(plain.get("scholle") == "klassisch" and plain.get("siege_fuer_match") == 5,
		"Ohne Optionen gelten die Config-Werte")
	var donut: Dictionary = registry.effective_settings("eisscholle", {"scholle": "donut"}, "")
	_check(donut.get("scholle") == "donut", "Lobby-Option landet in den Einstellungen")
	var quiet: Dictionary = registry.effective_settings("eisscholle", {"zufallsevents": false}, "")
	_check(quiet.get("zufallsevents") == false and quiet.get("event_orca") == true,
		"Häkchen „Zufallsevents“ landet in den Einstellungen, Einzelschalter bleiben")
	var bad: Dictionary = registry.effective_settings("eisscholle",
		{"scholle": "lava", "siege_fuer_match": 1}, "")
	_check(bad.get("scholle") == "klassisch" and bad.get("siege_fuer_match") == 5,
		"Ungültige Optionen werden ignoriert")

	# --- Test-Überschreibungen (--mode-set) ---
	var over: Dictionary = registry.effective_settings("eisscholle", {"scholle": "klassisch"},
		"scholle:donut,siege_fuer_match:2,schrumpfen_ab:5.0")
	_check(over.get("scholle") == "donut" and over.get("scholle") is String, "Text-Override bleibt Text")
	_check(over.get("siege_fuer_match") == 2 and over.get("siege_fuer_match") is int, "Zahl-Override wird Zahl")
	_check(over.get("schrumpfen_ab") is float and is_equal_approx(over.get("schrumpfen_ab"), 5.0),
		"Kommazahl-Override wird Kommazahl")

	# --- Rennen: Umläufe, Strecke, Hindernisse ---
	var race: Array = registry.get_lobby_options("rennen")
	_check(race.size() == 3 and race[0]["key"] == "umlaeufe" and race[0]["werte"].keys() == ["2", "3", "5"],
		"Rennen deklariert die Option „umlaeufe“ (2, 3, 5)")
	_check(race.size() == 3 and race[1]["key"] == "strecke"
		and race[1]["werte"].keys() == ["gletscherring", "robbenbucht", "eisbergpass", "zufall"],
		"Rennen: Strecke Gletscherring, Robbenbucht, Eisbergpass, Zufall")
	_check(race.size() == 3 and race[2]["key"] == "hindernisse" and not race[2].has("werte"),
		"Rennen deklariert das Häkchen „hindernisse“")
	_check(registry.default_options("rennen") == {"umlaeufe": "3", "strecke": "gletscherring", "hindernisse": true},
		"Rennen: Standard 3 Umläufe, Gletscherring, Hindernisse an")
	_check(registry.is_valid_option("rennen", "umlaeufe", "5") and not registry.is_valid_option("rennen", "umlaeufe", 5),
		"Rennen: Umläufe sind Text, Zahl wird abgelehnt")
	_check(registry.is_valid_option("rennen", "strecke", "zufall") and registry.is_valid_option("rennen", "strecke", "eisbergpass")
		and not registry.is_valid_option("rennen", "strecke", "lava"), "Rennen: Strecke „zufall“ erlaubt, unbekannte abgelehnt")
	_check(registry.is_valid_option("rennen", "hindernisse", false) and not registry.is_valid_option("rennen", "hindernisse", "aus"),
		"Rennen: Hindernisse sind ein Häkchen")
	var race_fast: Dictionary = registry.effective_settings("rennen", {"umlaeufe": "2", "strecke": "robbenbucht", "hindernisse": false}, "")
	_check(race_fast.get("umlaeufe") == "2" and race_fast.get("punkte_plaetze") == [5, 3, 2, 1]
		and race_fast.get("strecke") == "robbenbucht" and race_fast.get("hindernisse") == false,
		"Rennen: Lobby-Optionen landen in den Einstellungen")
	var race_bad: Dictionary = registry.effective_settings("rennen", {"strecke": "lava"}, "")
	_check(race_bad.get("strecke") == "gletscherring" and race_bad.get("hindernisse") == true,
		"Rennen: ungültige Strecke wird ignoriert")
	_check(registry.effective_settings("rennen", {}, "umlaeufe:5").get("umlaeufe") == "5",
		"Rennen: --mode-set=umlaeufe:5 bleibt Text")

	# --- Einstellungen kommen vom Host ---
	network._start_game("eisscholle", donut)
	_check(network.match_settings == donut and network.lobby_mode_id == "eisscholle",
		"Startsignal übernimmt die Einstellungen des Hosts")
	network.in_game = false
	network.match_settings = {}

	# --- Ohne Host-Rolle lässt sich nichts verstellen ---
	network.lobby_options = {"scholle": "klassisch"}
	_check(not network.set_lobby_option("scholle", "donut") and network.lobby_options["scholle"] == "klassisch",
		"Nur der Host darf Optionen setzen")

	print("\n%s: %d Fehler" % ["OK" if _fails == 0 else "FEHLGESCHLAGEN", _fails])
	quit(1 if _fails > 0 else 0)


func _check(condition: bool, text: String) -> void:
	print(("  ✓ " if condition else "  ✗ ") + text)
	if not condition:
		_fails += 1
