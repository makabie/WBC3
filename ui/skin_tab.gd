class_name SkinTab
extends VBoxContainer
## Reiter „Skin“ auf der Seite „Mein Walross“: Farbe, Hut, Brille,
## Schnurrbart und Titel. Änderungen werden sofort gespeichert und 0,5 s nach
## der letzten Eingabe an die Mitspieler geschickt.
##
## Die Farbe vergibt der Host: Man äußert einen Wunsch, vergebene Farben sind
## gesperrt. Offline (Seite aus dem Hauptmenü geöffnet) ist nichts gesperrt –
## die gewählte Farbe gilt als Wunsch für die nächste Lobby.

const SWATCH_SIZE := Vector2(34, 34)

var _color_buttons: Array[Button] = []
var _hat_select: OptionButton
var _glasses_select: OptionButton
var _mustache_select: OptionButton
var _title_edit: LineEdit
var _color_label: Label


func _ready() -> void:
	name = "Skin"
	add_theme_constant_override("separation", 8)

	_color_label = _add_label(self, "")
	_color_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	var grid := GridContainer.new()
	grid.columns = 6
	add_child(grid)
	for i in Network.PLAYER_COLORS.size():
		var button := Button.new()
		button.custom_minimum_size = SWATCH_SIZE
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		for state in ["normal", "hover", "pressed", "disabled", "hover_pressed"]:
			button.add_theme_stylebox_override(state, _swatch_style(Network.PLAYER_COLORS[i], state))
		button.pressed.connect(func(): _on_color_pressed(i))
		grid.add_child(button)
		_color_buttons.append(button)

	var look := Extras.get_look(Network.my_id())
	_hat_select = _add_choice("Hut:", WalrusLook.HAT_NAMES, WalrusLook.HATS.find(look.hat))
	_glasses_select = _add_choice("Brille:", WalrusLook.GLASSES_NAMES, WalrusLook.GLASSES.find(look.glasses))
	_mustache_select = _add_choice("Schnurrbart:", WalrusLook.MUSTACHE_NAMES,
		WalrusLook.MUSTACHES.find(look.mustache))

	var row := HBoxContainer.new()
	add_child(row)
	_add_label(row, "Titel:")
	_title_edit = LineEdit.new()
	_title_edit.max_length = WalrusLook.MAX_TITLE_LENGTH
	_title_edit.placeholder_text = "z. B. der Schreckliche"
	_title_edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_title_edit.text = look.title
	_title_edit.text_changed.connect(func(_t): _save())
	row.add_child(_title_edit)

	var hint := Label.new()
	hint.text = "Der Titel steht in der Lobby, bei Rundensiegen und bei der Siegerehrung."
	hint.add_theme_color_override("font_color", Color(0.7, 0.85, 1))
	hint.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	add_child(hint)

	Network.players_changed.connect(_update_colors)
	# leave() leert die Spielerliste, ohne players_changed zu senden
	Network.session_ended.connect(_update_colors)
	_update_colors()


func _add_label(parent: Control, text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.custom_minimum_size.x = 110
	parent.add_child(label)
	return label


func _add_choice(text: String, names: Array[String], selected: int) -> OptionButton:
	var row := HBoxContainer.new()
	add_child(row)
	_add_label(row, text)
	var select := OptionButton.new()
	select.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	for item in names:
		select.add_item(item)
	select.select(maxi(selected, 0))
	select.item_selected.connect(func(_i): _save())
	row.add_child(select)
	return select


func _save() -> void:
	var look := WalrusLook.new()
	look.hat = WalrusLook.HATS[_hat_select.selected]
	look.glasses = WalrusLook.GLASSES[_glasses_select.selected]
	look.mustache = WalrusLook.MUSTACHES[_mustache_select.selected]
	look.title = WalrusLook.clean_title(_title_edit.text)
	if look.is_default():
		Extras.clear_own("skin", Extras.SEND_DELAY)
	else:
		Extras.set_own("skin", look.to_bytes(), Extras.SEND_DELAY)


func _on_color_pressed(index: int) -> void:
	Network.request_color(index)
	_update_colors()


## Eigene Farbe markieren, vergebene sperren.
func _update_colors() -> void:
	var me := Network.my_id()
	_color_label.text = "Farbe (vergebene Farben sind gesperrt):" if Network.players.has(me) 		else "Wunschfarbe (du bekommst sie, wenn sie in der Lobby noch frei ist):"
	var current := -1
	if Network.players.has(me):
		current = Network.players[me]["color"]
	else:
		current = Network.color_wish()
	for i in _color_buttons.size():
		var button := _color_buttons[i]
		button.set_pressed_no_signal(i == current)
		button.disabled = Network.in_game or Network.color_taken_by_other(i, me)
		button.tooltip_text = "Schon vergeben" if button.disabled else ""


func _swatch_style(col: Color, state: String) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = col if state != "disabled" else col.darkened(0.6)
	style.set_corner_radius_all(6)
	if state == "pressed" or state == "hover_pressed":
		style.set_border_width_all(4)
		style.border_color = Color.WHITE
	elif state == "hover":
		style.set_border_width_all(2)
		style.border_color = Color(1, 1, 1, 0.6)
	return style
