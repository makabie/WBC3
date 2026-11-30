class_name FacePhoto
extends RefCounted
## Eigenes Foto als Walross-Gesicht: Bild laden, zuschneiden, prüfen,
## als Textur bereitstellen.
##
## Reine Funktionen ohne Autoloads (gut testbar).
##
## Format auf der Platte und im Netz: PNG, genau 256×256 Pixel, RGB (8 Bit),
## höchstens 200 000 Byte. Gespeichert wird ein Quadrat – rund wird es erst
## beim Zeichnen. Der Ausschnitt wird immer neu kodiert, Metadaten des
## Originals (z. B. Aufnahmeort) gehen dabei verloren.
##
## Der Validator liest vor dem Dekodieren den PNG-Kopf an fester Stelle
## (Signatur, IHDR, Maße exakt 256×256, RGB mit 8 Bit). So kann ein
## manipuliertes Bild keinen riesigen Speicher anfordern.

## Kantenlänge des gespeicherten Fotos in Pixel
const SIZE := 256
## Obergrenze des gespeicherten Fotos in Byte
const MAX_BYTES := 200000
## Ausgangsbild: höchstens so groß (Datei) …
const MAX_SOURCE_BYTES := 20 * 1024 * 1024
## … und höchstens so viele Pixel je Seite (sonst braucht das Dekodieren zu viel Speicher)
const MAX_SOURCE_SIDE := 12000
## Zum Bearbeiten wird das Ausgangsbild auf höchstens so viele Pixel verkleinert.
const MAX_EDIT_SIDE := 1024
## Stärkster Zoom beim Zuschneiden
const MAX_ZOOM := 8.0
## Kantenlänge des Symbols in der Lobbyliste
const ICON_SIZE := 28

const PNG_SIGNATURE := [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
const ERROR_FORMAT := "Das ist kein PNG- oder JPG-Bild."
const ERROR_TOO_BIG := "Das Bild ist zu groß (höchstens 20 MB und 12 000 Pixel je Seite)."
const ERROR_BROKEN := "Das Bild konnte nicht gelesen werden – vielleicht ist die Datei beschädigt."


## Bildformat nach den ersten Bytes (nicht nach der Endung): "png", "jpg" oder "".
static func detect_format(bytes: PackedByteArray) -> String:
	if bytes.size() >= 8 and _starts_with(bytes, PNG_SIGNATURE):
		return "png"
	if bytes.size() >= 3 and bytes[0] == 0xFF and bytes[1] == 0xD8 and bytes[2] == 0xFF:
		return "jpg"
	return ""


## Maße eines PNG/JPG aus dem Dateikopf, ohne zu dekodieren (Vector2i.ZERO = unbekannt).
static func read_dimensions(bytes: PackedByteArray) -> Vector2i:
	match detect_format(bytes):
		"png":
			if bytes.size() >= 24 and _read_ascii(bytes, 12, 4) == "IHDR":
				return Vector2i(_read_u32_be(bytes, 16), _read_u32_be(bytes, 20))
		"jpg":
			return _jpg_dimensions(bytes)
	return Vector2i.ZERO


## Ausgangsbild laden (PNG oder JPG) und zum Bearbeiten verkleinern.
## Ergebnis: {"image": Image oder null, "error": String}
static func load_source(bytes: PackedByteArray) -> Dictionary:
	var format := detect_format(bytes)
	if format == "":
		return _fail(ERROR_FORMAT)
	if bytes.size() > MAX_SOURCE_BYTES:
		return _fail(ERROR_TOO_BIG)
	var dims := read_dimensions(bytes)
	if dims.x <= 0 or dims.y <= 0:
		return _fail(ERROR_BROKEN)
	if dims.x > MAX_SOURCE_SIDE or dims.y > MAX_SOURCE_SIDE:
		return _fail(ERROR_TOO_BIG)
	var image := Image.new()
	var err := image.load_png_from_buffer(bytes) if format == "png" else image.load_jpg_from_buffer(bytes)
	if err != OK or image.is_empty():
		return _fail(ERROR_BROKEN)
	if image.is_compressed():
		return _fail(ERROR_BROKEN)
	image.convert(Image.FORMAT_RGBA8)
	var longest := maxi(image.get_width(), image.get_height())
	if longest > MAX_EDIT_SIDE:
		var factor := float(MAX_EDIT_SIDE) / longest
		image.resize(maxi(1, roundi(image.get_width() * factor)), maxi(1, roundi(image.get_height() * factor)),
			Image.INTERPOLATE_CUBIC)
	return {"image": image, "error": ""}


# ---------------------------------------------------------------------------
# Zuschneiden: Ein Quadrat (Kantenlänge = kürzere Bildseite / Zoom) um einen
# Mittelpunkt in Bildpixeln. Der Ausschnitt bleibt immer im Bild.
# ---------------------------------------------------------------------------

## Kantenlänge des Ausschnitts in Bildpixeln.
static func crop_side(image_size: Vector2i, zoom: float) -> float:
	return mini(image_size.x, image_size.y) / clampf(zoom, 1.0, MAX_ZOOM)


## Mittelpunkt so verschieben, dass der Ausschnitt im Bild bleibt.
static func clamp_center(image_size: Vector2i, zoom: float, center: Vector2) -> Vector2:
	var half := crop_side(image_size, zoom) / 2.0
	return Vector2(clampf(center.x, half, image_size.x - half), clampf(center.y, half, image_size.y - half))


## Ausschnitt in Bildpixeln.
static func crop_rect(image_size: Vector2i, zoom: float, center: Vector2) -> Rect2i:
	var side := maxi(1, roundi(crop_side(image_size, zoom)))
	var c := clamp_center(image_size, zoom, center)
	var pos := Vector2i(roundi(c.x - side / 2.0), roundi(c.y - side / 2.0))
	pos = pos.clamp(Vector2i.ZERO, image_size - Vector2i(side, side))
	return Rect2i(pos, Vector2i(side, side))


## Ausschnitt → 256×256 RGB8.
static func crop(image: Image, zoom: float, center: Vector2) -> Image:
	var region := image.get_region(crop_rect(image.get_size(), zoom, center))
	region.convert(Image.FORMAT_RGBA8)
	region.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	# Durchsichtiges auf Weiß legen, dann RGB
	var white := Image.create_empty(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	white.fill(Color.WHITE)
	white.blend_rect(region, Rect2i(0, 0, SIZE, SIZE), Vector2i.ZERO)
	white.convert(Image.FORMAT_RGB8)
	return white


## Bild um 90° im Uhrzeigersinn drehen (Handyfotos kommen oft quer an, weil
## der EXIF-Drehhinweis nicht ausgewertet wird). Gibt das gedrehte Bild zurück.
static func rotate_clockwise(image: Image) -> Image:
	var rotated := image.duplicate() as Image
	rotated.rotate_90(CLOCKWISE)
	return rotated


## Mittelpunkt passend zur Drehung im Uhrzeigersinn umrechnen.
static func rotate_center_clockwise(image_size: Vector2i, center: Vector2) -> Vector2:
	return Vector2(image_size.y - center.y, center.x)


## Fertiges Foto (256×256) → PNG-Bytes, leer bei Fehler.
static func encode(image: Image) -> PackedByteArray:
	if image == null or image.get_size() != Vector2i(SIZE, SIZE):
		return PackedByteArray()
	var copy := image.duplicate() as Image
	copy.convert(Image.FORMAT_RGB8)
	var bytes := copy.save_png_to_buffer()
	return bytes if is_valid(bytes) else PackedByteArray()


# ---------------------------------------------------------------------------
# Prüfen und Anzeigen
# ---------------------------------------------------------------------------

## Erfüllt der PNG-Kopf das Format? (ohne zu dekodieren)
static func is_valid_header(bytes: PackedByteArray) -> bool:
	if bytes.size() < 33 or bytes.size() > MAX_BYTES or not _starts_with(bytes, PNG_SIGNATURE):
		return false
	# Erster Block: Länge 13, Typ IHDR, Breite, Höhe, Bittiefe 8, Farbtyp 2 (RGB)
	return _read_u32_be(bytes, 8) == 13 and _read_ascii(bytes, 12, 4) == "IHDR" \
		and _read_u32_be(bytes, 16) == SIZE and _read_u32_be(bytes, 20) == SIZE \
		and bytes[24] == 8 and bytes[25] == 2


## Prüft ein Foto vollständig: Kopf, dann Dekodieren und Maße.
static func is_valid(bytes: PackedByteArray) -> bool:
	return decode(bytes) != null


## Foto-Bytes → Image (null bei ungültigen Bytes).
static func decode(bytes: PackedByteArray) -> Image:
	if not is_valid_header(bytes):
		return null
	var image := Image.new()
	if image.load_png_from_buffer(bytes) != OK or image.get_size() != Vector2i(SIZE, SIZE):
		return null
	return image


## Textur fürs Zeichnen im Match (mit Mipmaps gegen Flimmern beim Verkleinern).
static func to_texture(bytes: PackedByteArray) -> ImageTexture:
	var image := decode(bytes)
	if image == null:
		return null
	image.convert(Image.FORMAT_RGBA8)
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)


## Kleines rundes Symbol für die Lobbyliste (null bei ungültigen Bytes).
static func to_icon(bytes: PackedByteArray, side: int = ICON_SIZE) -> ImageTexture:
	var image := decode(bytes)
	if image == null:
		return null
	image.convert(Image.FORMAT_RGBA8)
	image.resize(side, side, Image.INTERPOLATE_LANCZOS)
	var radius := side / 2.0
	for y in side:
		for x in side:
			var dist := Vector2(x + 0.5 - radius, y + 0.5 - radius).length()
			var alpha := clampf(radius - dist, 0.0, 1.0) # weicher Rand
			var col := image.get_pixel(x, y)
			col.a = alpha
			image.set_pixel(x, y, col)
	return ImageTexture.create_from_image(image)


## Test-Hilfe (--extras-test): gültiges Foto knapp unter der Obergrenze
## (Rauschen lässt sich kaum komprimieren).
static func make_test_photo(seed_value: int) -> PackedByteArray:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var data := PackedByteArray()
	data.resize(SIZE * SIZE * 3)
	for i in data.size():
		data[i] = rng.randi() & 0xFF
	return encode(Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGB8, data))


# ---------------------------------------------------------------------------
# Hilfsfunktionen
# ---------------------------------------------------------------------------

static func _fail(text: String) -> Dictionary:
	return {"image": null, "error": text}


static func _starts_with(bytes: PackedByteArray, prefix: Array) -> bool:
	if bytes.size() < prefix.size():
		return false
	for i in prefix.size():
		if bytes[i] != prefix[i]:
			return false
	return true


static func _read_u32_be(bytes: PackedByteArray, offset: int) -> int:
	return (bytes[offset] << 24) | (bytes[offset + 1] << 16) | (bytes[offset + 2] << 8) | bytes[offset + 3]


static func _read_ascii(bytes: PackedByteArray, offset: int, length: int) -> String:
	return bytes.slice(offset, offset + length).get_string_from_ascii()


## Maße eines JPG: Blöcke bis zum ersten SOF-Block durchgehen.
static func _jpg_dimensions(bytes: PackedByteArray) -> Vector2i:
	var pos := 2
	while pos + 9 <= bytes.size():
		if bytes[pos] != 0xFF:
			return Vector2i.ZERO
		var marker := bytes[pos + 1]
		if marker == 0xFF: # Füllbyte
			pos += 1
			continue
		if marker == 0xD8 or marker == 0x01 or (marker >= 0xD0 and marker <= 0xD7):
			pos += 2
			continue
		var length := (bytes[pos + 2] << 8) | bytes[pos + 3]
		# SOF0..SOF15 außer DHT (C4), JPG (C8) und DAC (CC)
		if marker >= 0xC0 and marker <= 0xCF and marker != 0xC4 and marker != 0xC8 and marker != 0xCC:
			var height := (bytes[pos + 5] << 8) | bytes[pos + 6]
			var width := (bytes[pos + 7] << 8) | bytes[pos + 8]
			return Vector2i(width, height)
		if length < 2:
			return Vector2i.ZERO
		pos += 2 + length
	return Vector2i.ZERO
