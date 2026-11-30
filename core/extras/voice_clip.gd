class_name VoiceClip
extends RefCounted
## Eigene Brüll-Sounds: aufbereiten, prüfen, abspielbar machen.
##
## Reine Funktionen ohne Autoloads (gut testbar). Format auf der Platte und
## im Netz: rohes PCM, 16 Bit, mono, 22 050 Hz, Little Endian, höchstens 3 s.
##
## Aufbereitung einer Aufnahme (process):
##   1. Mittelwert-Abtastung auf 22 050 Hz
##   2. Stille am Anfang und Ende abschneiden
##   3. auf 3 s begrenzen
##   4. auf −1 dB Spitze anheben
##   5. 5 ms ein- und ausblenden (kein Knacksen)
## Kürzer als 0,2 s oder leiser als −40 dB Spitze wird abgelehnt.

const RATE := 22050
const MAX_SECONDS := 3.0
const MIN_SECONDS := 0.2
## Obergrenze in Byte (3 s × 22 050 Hz × 2 Byte)
const MAX_BYTES := 132300
const MIN_PEAK_DB := -40.0
const TARGET_PEAK_DB := -1.0
const FADE_SECONDS := 0.005
## Was leiser ist als dieser Anteil der Spitze, gilt am Rand als Stille.
const SILENCE_RATIO := 0.05
## So viel bleibt vor und nach dem Lauten stehen (Ein-/Ausklingen).
const EDGE_MARGIN := 0.03
const TOO_QUIET := "Das war kaum zu hören. Nochmal, LAUTER!"


## Bereitet eine Aufnahme auf. Ergebnis: {"bytes": PackedByteArray, "error": String}
## – bei Fehler sind die Bytes leer.
static func process(samples: PackedFloat32Array, source_rate: float) -> Dictionary:
	var clip := resample(samples, source_rate)
	var peak := _peak(clip)
	if peak <= 0.0 or linear_to_db(peak) < MIN_PEAK_DB:
		return {"bytes": PackedByteArray(), "error": TOO_QUIET}
	clip = trim_silence(clip, peak * SILENCE_RATIO)
	clip = clip.slice(0, int(MAX_SECONDS * RATE))
	if clip.size() < int(MIN_SECONDS * RATE):
		return {"bytes": PackedByteArray(), "error": TOO_QUIET}
	clip = _fade(_scale(clip, db_to_linear(TARGET_PEAK_DB) / _peak(clip)))
	return {"bytes": to_bytes(clip), "error": ""}


## Mittelwert-Abtastung auf RATE (bei kleinerer Quell-Rate: lineare Interpolation).
static func resample(samples: PackedFloat32Array, source_rate: float) -> PackedFloat32Array:
	var result := PackedFloat32Array()
	if samples.is_empty() or source_rate <= 0.0:
		return result
	var ratio := source_rate / RATE
	var count := int(samples.size() / ratio)
	result.resize(count)
	for i in count:
		if ratio <= 1.0:
			var pos := i * ratio
			var a := int(pos)
			var b := mini(a + 1, samples.size() - 1)
			result[i] = lerpf(samples[a], samples[b], pos - a)
		else:
			var from := int(i * ratio)
			var to := mini(maxi(int((i + 1) * ratio), from + 1), samples.size())
			var sum := 0.0
			for j in range(from, to):
				sum += samples[j]
			result[i] = sum / (to - from)
	return result


## Schneidet leise Stellen am Anfang und Ende ab (mit kleinem Rand).
static func trim_silence(clip: PackedFloat32Array, threshold: float) -> PackedFloat32Array:
	var first := -1
	var last := -1
	for i in clip.size():
		if absf(clip[i]) >= threshold:
			if first == -1:
				first = i
			last = i
	if first == -1:
		return PackedFloat32Array()
	var margin := int(EDGE_MARGIN * RATE)
	return clip.slice(maxi(first - margin, 0), mini(last + margin + 1, clip.size()))


## Float-Samples (−1..1) → 16-Bit-PCM, Little Endian.
static func to_bytes(clip: PackedFloat32Array) -> PackedByteArray:
	var bytes := PackedByteArray()
	bytes.resize(clip.size() * 2)
	for i in clip.size():
		bytes.encode_s16(i * 2, clampi(roundi(clip[i] * 32767.0), -32768, 32767))
	return bytes


## Prüft die Bytes eines Sounds (gerade Bytezahl, nicht leer, höchstens 3 s).
static func is_valid(bytes: PackedByteArray) -> bool:
	return not bytes.is_empty() and bytes.size() % 2 == 0 and bytes.size() <= MAX_BYTES


## Dauer in Sekunden.
static func duration(bytes: PackedByteArray) -> float:
	return bytes.size() / 2.0 / RATE


## Abspielbarer Stream (null bei ungültigen Bytes).
static func to_stream(bytes: PackedByteArray) -> AudioStreamWAV:
	if not is_valid(bytes):
		return null
	var stream := AudioStreamWAV.new()
	stream.format = AudioStreamWAV.FORMAT_16_BITS
	stream.mix_rate = RATE
	stream.stereo = false
	stream.data = bytes
	return stream


static func _peak(clip: PackedFloat32Array) -> float:
	var peak := 0.0
	for sample in clip:
		peak = maxf(peak, absf(sample))
	return peak


static func _scale(clip: PackedFloat32Array, factor: float) -> PackedFloat32Array:
	for i in clip.size():
		clip[i] *= factor
	return clip


static func _fade(clip: PackedFloat32Array) -> PackedFloat32Array:
	var fade := mini(int(FADE_SECONDS * RATE), clip.size() / 2)
	for i in fade:
		var gain := float(i) / fade
		clip[i] *= gain
		clip[clip.size() - 1 - i] *= gain
	return clip
