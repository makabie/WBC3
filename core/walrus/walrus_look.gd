class_name WalrusLook
extends RefCounted
## Aussehen eines Walrosses über die Spielerfarbe hinaus: Hut, Brille,
## Schnurrbart, Titel und das Foto als Gesicht.
##
## Übers Netz und für Extras geht der Skin als kleines JSON-Objekt:
##   {"hut": "krone", "brille": "monokel", "schnurrbart": "kaiser", "titel": "der Schreckliche"}
## Unbekannte Werte werden zu „keiner“, der Titel wird bereinigt. So kann ein
## kaputter oder manipulierter Skin nie etwas anderes als „Standard“ ergeben.
##
## Das Foto ist ein eigenes Element (siehe FacePhoto); Extras.get_look() hängt
## es als Textur an.

const HATS: Array[String] = ["", "zylinder", "wikingerhelm", "krone", "pudelmuetze"]
const HAT_NAMES: Array[String] = ["keiner", "Zylinder", "Wikingerhelm", "Krone", "Pudelmütze"]
const GLASSES: Array[String] = ["", "sonnenbrille", "nerdbrille", "monokel"]
const GLASSES_NAMES: Array[String] = ["keine", "Sonnenbrille", "Nerdbrille", "Monokel"]
const MUSTACHES: Array[String] = ["", "kaiser", "buschig", "duenn"]
const MUSTACHE_NAMES: Array[String] = ["keiner", "Kaiser", "Buschig", "Dünn"]
const MAX_TITLE_LENGTH := 24

var hat := ""
var glasses := ""
var mustache := ""
var title := ""
## Foto als Gesicht (null = gezeichnetes Gesicht)
var photo: Texture2D = null
## Kleines rundes Symbol des Fotos für die Lobbyliste (null = keins)
var photo_icon: Texture2D = null


## Liest einen Skin aus einem Dictionary (Werte werden geprüft).
static func from_dict(data: Dictionary) -> WalrusLook:
	var look := WalrusLook.new()
	look.hat = _known(data.get("hut", ""), HATS)
	look.glasses = _known(data.get("brille", ""), GLASSES)
	look.mustache = _known(data.get("schnurrbart", ""), MUSTACHES)
	var raw_title: Variant = data.get("titel", "")
	look.title = clean_title(raw_title) if raw_title is String else ""
	return look


## Liest einen Skin aus JSON-Bytes. Kaputte Daten ergeben den Standard.
static func from_bytes(bytes: PackedByteArray) -> WalrusLook:
	var parsed: Variant = parse_skin(bytes)
	return from_dict(parsed) if parsed is Dictionary else WalrusLook.new()


## JSON-Bytes → Dictionary, sonst null.
static func parse_skin(bytes: PackedByteArray) -> Variant:
	if bytes.is_empty():
		return null
	var json := JSON.new()
	if json.parse(bytes.get_string_from_utf8()) != OK:
		return null
	return json.data if json.data is Dictionary else null


func to_dict() -> Dictionary:
	return {"hut": hat, "brille": glasses, "schnurrbart": mustache, "titel": title}


func to_bytes() -> PackedByteArray:
	return JSON.stringify(to_dict()).to_utf8_buffer()


## Sieht das Walross aus wie ohne Skin und ohne Foto?
func is_default() -> bool:
	return hat == "" and glasses == "" and mustache == "" and title == "" and photo == null


## Titel bereinigen: keine Steuerzeichen (auch keine unsichtbaren
## Schreibrichtungs-Zeichen), Leerzeichen am Rand weg, höchstens 24 Zeichen.
static func clean_title(text: String) -> String:
	var result := ""
	for i in text.length():
		var code := text.unicode_at(i)
		if code < 0x20 or (code >= 0x7F and code <= 0x9F) or (code >= 0x200B and code <= 0x200F) \
				or (code >= 0x2028 and code <= 0x202E) or (code >= 0x2066 and code <= 0x2069) \
				or code == 0xFEFF:
			continue
		result += text[i]
	return result.strip_edges().substr(0, MAX_TITLE_LENGTH).strip_edges()


static func _known(value: Variant, allowed: Array[String]) -> String:
	if value is String and value in allowed:
		return value
	return ""
