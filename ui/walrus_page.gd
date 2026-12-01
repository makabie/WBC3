class_name WalrusPage
extends VBoxContainer
## Seite „Mein Walross“ (dritte Seite neben StartSeite und LobbySeite).
## Links die Reiter „Skin“, „Stimme“ und „Foto“, rechts die
## Live-Vorschau. Erreichbar aus dem Hauptmenü und aus der Lobby; „Fertig“
## führt dorthin zurück, wo man herkam.

## „Fertig“ wurde gedrückt.
signal done

var tabs: TabContainer
var voice_tab: VoiceTab


func _ready() -> void:
	add_theme_constant_override("separation", 10)
	var title := Label.new()
	title.text = "Mein Walross"
	title.add_theme_font_size_override("font_size", 22)
	add_child(title)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	add_child(row)
	tabs = TabContainer.new()
	tabs.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(tabs)
	tabs.add_child(SkinTab.new())
	voice_tab = VoiceTab.new()
	tabs.add_child(voice_tab)
	tabs.add_child(PhotoTab.new())
	row.add_child(WalrusPreview.new())

	var done_button := Button.new()
	done_button.text = "Fertig"
	done_button.pressed.connect(func(): done.emit())
	add_child(done_button)


## Reiter „Stimme“ nach vorn holen.
func show_voice_tab() -> void:
	tabs.current_tab = voice_tab.get_index()
