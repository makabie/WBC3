"""Erzeugt die Ansager- und Erzählerstimme für Walross Battle Cry.

Liest alle Texte aus config/stimme.cfg und spricht sie mit Piper
(https://github.com/OHF-Voice/piper1-gpl, Paket „piper-tts“) ein.
Ergebnis: assets/voice/<schlüssel>.wav (mono, 16 Bit).

Einmalige Einrichtung (Stimmmodell und Werkzeug liegen AUSSERHALB des
Projekts in ~/.cache/walross-piper und kommen nicht ins Repo):

    python -m venv ~/.cache/walross-piper/venv
    ~/.cache/walross-piper/venv/Scripts/python -m pip install piper-tts==1.8.0
        (Linux: ~/.cache/walross-piper/venv/bin/python …)
    ~/.cache/walross-piper/venv/Scripts/python -m piper.download_voices \
        de_DE-thorsten-high --data-dir ~/.cache/walross-piper

Aufruf (im Projektordner, mit beliebigem Python 3):

    python tools/stimme_erzeugen.py               alle Texte neu einsprechen
    python tools/stimme_erzeugen.py --nur urschrei  nur einen Text neu
    python tools/stimme_erzeugen.py --pruefen     fehlende/überzählige Dateien
                                                  melden (ohne Piper)

Danach Godot einmal öffnen (oder --headless --import), damit die neuen
Dateien importiert werden.

Pathos ohne Zusatzpakete: Der Pegel wird normalisiert und die Abtastrate im
WAV-Kopf um rund 8 % gesenkt – dadurch klingt die Stimme tiefer und
langsamer. Ansager-Rufe werden schneller gesprochen als die Erzählung.
"""

import argparse
import array
import configparser
import os
import subprocess
import sys
import tempfile
import wave

## Mit dieser Version wurden die Dateien in assets/voice/ erzeugt.
PIPER_VERSION = "piper-tts 1.8.0"
VOICE = "de_DE-thorsten-high"

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
CONFIG = os.path.join(ROOT, "config", "stimme.cfg")
OUT = os.path.join(ROOT, "assets", "voice")
CACHE = os.path.join(os.path.expanduser("~"), ".cache", "walross-piper")

## Abschnitt, der nur den gesprochenen Text überschreibt (kein eigener Ton).
PRONUNCIATION = "aussprache"
## Sprechtempo je Abschnitt (größer = langsamer). Rufe sind knackig.
LENGTH_SCALE = {"ansager": 0.9}
LENGTH_SCALE_DEFAULT = 1.1
## Abtastrate im WAV-Kopf senken: tiefer und langsamer.
PITCH_FACTOR = 0.92
## Spitzenpegel nach dem Normalisieren (ca. -1 dBFS).
PEAK = 0.89
AUDIO_EXTENSIONS = (".wav", ".ogg")


def read_config(path=CONFIG):
    """Liefert (texte, aussprache, abschnitt_je_schlüssel)."""
    parser = configparser.ConfigParser(delimiters=("=",), interpolation=None,
                                       comment_prefixes=(";", "#"), strict=True)
    parser.optionxform = str  # Schlüssel nicht umschreiben
    with open(path, encoding="utf-8") as f:
        parser.read_file(f)
    texts, sections = {}, {}
    pronunciation = {}
    for section in parser.sections():
        for key, value in parser.items(section):
            value = value.strip()
            if len(value) >= 2 and value[0] == value[-1] == '"':
                value = value[1:-1]
            if section == PRONUNCIATION:
                pronunciation[key] = value
                continue
            if key in texts:
                raise SystemExit("Schlüssel „%s“ kommt doppelt vor (%s und %s)." % (key, sections[key], section))
            texts[key] = value
            sections[key] = section
    return texts, pronunciation, sections


def check(texts, pronunciation):
    """Meldet Lücken. Rückgabe: Anzahl der Probleme."""
    present = {}
    if os.path.isdir(OUT):
        for name in os.listdir(OUT):
            base, ext = os.path.splitext(name)
            if ext.lower() in AUDIO_EXTENSIONS:
                present[base] = name
    problems = 0
    for key in texts:
        if key not in present:
            print("FEHLT:      assets/voice/%s.wav  (%s)" % (key, texts[key]))
            problems += 1
    for key, name in sorted(present.items()):
        if key not in texts:
            print("ÜBERZÄHLIG: assets/voice/%s  (kein Text in config/stimme.cfg)" % name)
            problems += 1
    for key in pronunciation:
        if key not in texts:
            print("AUSSPRACHE OHNE TEXT: %s" % key)
            problems += 1
    if problems == 0:
        print("Alles da: %d Texte, %d Audiodateien." % (len(texts), len(present)))
    return problems


def find_piper_python():
    """Python mit installiertem Piper: zuerst die venv im Cache, sonst dieses."""
    for candidate in (os.path.join(CACHE, "venv", "Scripts", "python.exe"),
                      os.path.join(CACHE, "venv", "bin", "python")):
        if os.path.isfile(candidate):
            return candidate
    return sys.executable


def synthesize(python, model, text, length_scale, target):
    with tempfile.TemporaryDirectory() as tmp:
        text_file = os.path.join(tmp, "text.txt")
        raw_file = os.path.join(tmp, "roh.wav")
        with open(text_file, "w", encoding="utf-8") as f:
            f.write(text.replace("…", ",") + "\n")
        subprocess.run([python, "-m", "piper", "-m", model, "-i", text_file, "-f", raw_file,
                        "--length-scale", str(length_scale), "--sentence-silence", "0.35"],
                       check=True, stdout=subprocess.DEVNULL)
        with wave.open(raw_file, "rb") as w:
            if w.getsampwidth() != 2 or w.getnchannels() != 1:
                raise SystemExit("Unerwartetes Format von Piper (erwartet 16 Bit mono).")
            rate = w.getframerate()
            samples = array.array("h", w.readframes(w.getnframes()))
    if sys.byteorder != "little":
        samples.byteswap()
    peak = max(1, max(abs(s) for s in samples))
    gain = PEAK * 32767 / peak
    samples = array.array("h", (max(-32768, min(32767, int(s * gain))) for s in samples))
    if sys.byteorder != "little":
        samples.byteswap()
    with wave.open(target, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(int(round(rate * PITCH_FACTOR)))
        w.writeframes(samples.tobytes())


def main():
    parser = argparse.ArgumentParser(description="Stimme für Walross Battle Cry erzeugen (Piper).")
    parser.add_argument("--nur", metavar="SCHLÜSSEL", help="nur diesen Text neu erzeugen")
    parser.add_argument("--pruefen", action="store_true",
                        help="nur prüfen, ob zu jedem Text eine Audiodatei da ist (ohne Piper)")
    parser.add_argument("--modell", default=os.path.join(CACHE, VOICE + ".onnx"),
                        help="Pfad zum Stimmmodell (.onnx, die .onnx.json muss daneben liegen)")
    parser.add_argument("--python", default=None, help="Python-Interpreter, in dem piper-tts installiert ist")
    args = parser.parse_args()

    texts, pronunciation, sections = read_config()
    if args.pruefen:
        sys.exit(1 if check(texts, pronunciation) else 0)

    if args.nur and args.nur not in texts:
        raise SystemExit("Unbekannter Schlüssel „%s“. Vorhanden: %s" % (args.nur, ", ".join(texts)))
    if not os.path.isfile(args.modell):
        raise SystemExit("Stimmmodell fehlt: %s\nEinrichtung siehe Kopf dieses Skripts." % args.modell)
    python = args.python or find_piper_python()
    print("Piper: %s (erwartet: %s), Stimme: %s" % (python, PIPER_VERSION, VOICE))
    os.makedirs(OUT, exist_ok=True)
    for key, text in texts.items():
        if args.nur and key != args.nur:
            continue
        spoken = pronunciation.get(key, text)
        target = os.path.join(OUT, key + ".wav")
        synthesize(python, args.modell, spoken, LENGTH_SCALE.get(sections[key], LENGTH_SCALE_DEFAULT), target)
        print("geschrieben: %s  „%s“" % (os.path.relpath(target, ROOT), spoken))
    check(texts, pronunciation)


if __name__ == "__main__":
    main()
