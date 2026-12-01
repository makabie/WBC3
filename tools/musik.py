"""Erzeugt die (synthetische) Musik für Walross Battle Cry.

Aufruf (im Projektordner):  python tools/musik.py
Ergebnis: assets/music/intro.wav (45 s) und assets/music/siegerehrung.wav
(30 s, nahtlose Schleife).

Nach dem Muster von tools/platzhalter_sounds.py: nur Python 3, keine
Zusatzpakete, reproduzierbar. Zutaten: tiefe Pauken, Bläser (gefilterter
Sägezahn) und Chorflächen (leicht verstimmte Sinus-Obertöne mit Vibrato).

Schöneres Stück gefunden? Einfach als assets/music/intro.ogg (oder
siegerehrung.ogg) ablegen – .ogg geht vor .wav – und die Quelle im README
unter „Quellen und Lizenzen“ ergänzen.
"""

import math
import os
import random
import struct
import wave

RATE = 22050
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "music")
random.seed(7)

# Notennamen → Frequenz (A4 = 440 Hz)
_NAMES = {"C": -9, "C#": -8, "D": -7, "D#": -6, "Eb": -6, "E": -5, "F": -4, "F#": -3,
          "G": -2, "G#": -1, "Ab": -1, "A": 0, "Bb": 1, "B": 2}


def note(name):
    pitch, octave = name[:-1], int(name[-1])
    return 440.0 * 2 ** ((_NAMES[pitch] + 12 * (octave - 4)) / 12)


class Track:
    def __init__(self, seconds):
        self.buf = [0.0] * int(seconds * RATE)

    def add(self, start, samples, gain=1.0):
        i0 = int(start * RATE)
        buf = self.buf
        end = min(len(buf), i0 + len(samples))
        for i in range(max(0, i0), end):
            buf[i] += samples[i - i0] * gain

    def add_wrapped(self, start, samples, gain=1.0):
        """Wie add, aber was hinten übersteht, landet vorne (für Schleifen)."""
        n = len(self.buf)
        i0 = int(start * RATE)
        for j, s in enumerate(samples):
            self.buf[(i0 + j) % n] += s * gain


def envelope(n, attack, release):
    a = max(1, int(attack * RATE))
    r = max(1, int(release * RATE))
    return [min(1.0, i / a, (n - i) / r) for i in range(n)]


def timpani(freq, seconds=1.6):
    """Pauke: tiefer Sinus mit leichtem Tonhöhen-Abfall, Fellrauschen, Ausklang."""
    n = int(seconds * RATE)
    out, phase, low = [], 0.0, 0.0
    for i in range(n):
        t = i / RATE
        f = freq * (1 + 0.12 * math.exp(-t * 18))
        phase += 2 * math.pi * f / RATE
        decay = math.exp(-t * 2.6)
        low += 0.15 * (random.uniform(-1, 1) - low)
        body = math.sin(phase) + 0.35 * math.sin(phase * 1.5) * math.exp(-t * 5)
        out.append((body * decay + low * 2.5 * math.exp(-t * 30)) * min(1.0, t * 400))
    return out


def brass(freq, seconds, attack=0.08, release=0.25, bright=0.18):
    """Blechbläser: zwei leicht verstimmte Sägezähne durch einen Tiefpass."""
    n = int(seconds * RATE)
    env = envelope(n, attack, release)
    out, p1, p2, low = [], 0.0, 0.0, 0.0
    for i in range(n):
        t = i / RATE
        vib = 1 + 0.004 * math.sin(2 * math.pi * 5.5 * t) * min(1.0, t * 2)
        p1 = (p1 + freq * vib / RATE) % 1.0
        p2 = (p2 + freq * 1.003 * vib / RATE) % 1.0
        raw = (2 * p1 - 1) + (2 * p2 - 1)
        # Filter öffnet sich beim Anblasen (typisch für Blech)
        cutoff = bright * (0.4 + 0.6 * env[i])
        low += cutoff * (raw - low)
        out.append(low * env[i] * 0.5)
    return out


def choir(freq, seconds, attack=1.2, release=1.5):
    """Chorfläche: drei verstimmte Stimmen mit „Aah“-Obertönen und Vibrato."""
    n = int(seconds * RATE)
    env = envelope(n, attack, release)
    voices = [(0.997, 0.0), (1.0, 1.3), (1.004, 2.1)]
    harmonics = [(1, 1.0), (2, 0.5), (3, 0.28), (4, 0.12), (5, 0.08)]
    phases = [0.0] * len(voices)
    out = []
    for i in range(n):
        t = i / RATE
        s = 0.0
        for v, (detune, offset) in enumerate(voices):
            f = freq * detune * (1 + 0.006 * math.sin(2 * math.pi * 4.8 * t + offset))
            phases[v] += 2 * math.pi * f / RATE
            ph = phases[v]
            for h, amp in harmonics:
                s += amp * math.sin(ph * h)
        out.append(s * env[i] / 6.0)
    return out


def chord(fn, names, seconds, **kw):
    parts = [fn(note(nm), seconds, **kw) for nm in names]
    return [sum(p[i] for p in parts) / len(parts) for i in range(len(parts[0]))]


def save(name, buf, fade_in=0.0, fade_out=0.0):
    n = len(buf)
    fi, fo = int(fade_in * RATE), int(fade_out * RATE)
    for i in range(fi):
        buf[i] *= i / fi
    for i in range(fo):
        buf[n - 1 - i] *= i / fo
    peak = max(1e-9, max(abs(s) for s in buf))
    os.makedirs(OUT, exist_ok=True)
    path = os.path.join(OUT, name + ".wav")
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(s / peak * 0.85 * 32767)) for s in buf))
    print("geschrieben:", os.path.normpath(path), "(%.1f s)" % (n / RATE))


def intro():
    """45 s, d-Moll: leise Chorflächen → Paukenpuls → Bläser → großes Finale."""
    track = Track(45.0)
    # Akkordfolge, je 5 s: Dm Bb F C | Dm Bb Gm A | Dm
    progression = [("D3", "F3", "A3"), ("Bb2", "D3", "F3"), ("F3", "A3", "C4"), ("C3", "E3", "G3"),
                   ("D3", "F3", "A3"), ("Bb2", "D3", "F3"), ("G2", "Bb2", "D3"), ("A2", "C#3", "E3"),
                   ("D3", "F3", "A3")]
    for k, names in enumerate(progression):
        start = k * 5.0
        length = 5.6 if k < len(progression) - 1 else 5.0
        track.add(start, chord(choir, names, length), 0.55 + 0.05 * k)
        # Bass-Chor eine Oktave tiefer
        track.add(start, choir(note(names[0]) / 2, length), 0.35)
    # Pauken: ab 10 s halbe Noten, ab 25 s Viertel, Wirbel vor dem Finale
    t = 10.0
    while t < 40.0:
        step = 1.0 if t < 25.0 else 0.5
        track.add(t, timpani(note("D2") if int(t / 2.5) % 2 == 0 else note("A1")), 0.9 if step == 1.0 else 0.75)
        t += step
    for i in range(16):  # Wirbel 38–40 s, lauter werdend
        track.add(38.0 + i * 0.125, timpani(note("A1"), 0.5), 0.3 + 0.04 * i)
    # Bläser ab 20 s: heroisches Motiv
    motif = [("D4", 1.0), ("A3", 0.5), ("D4", 0.5), ("F4", 1.5), ("E4", 0.5), ("D4", 1.0)]
    for start in (20.0, 30.0):
        t = start
        for nm, dur in motif:
            track.add(t, brass(note(nm), dur * 1.05), 0.55)
            track.add(t, brass(note(nm) / 2, dur * 1.05), 0.35)
            t += dur
    # Bläser-Akkorde zur Steigerung
    for k, names in enumerate([("Bb2", "D3", "F3"), ("G2", "Bb2", "D3"), ("A2", "C#3", "E3")]):
        track.add(25.0 + k * 5.0, chord(brass, names, 4.8, attack=0.6, release=0.8, bright=0.12), 0.5)
    # Finale bei 40 s: Schlag, voller Akkord, langer Ausklang
    track.add(40.0, timpani(note("D2"), 4.5), 1.4)
    track.add(40.0, chord(brass, ("D3", "A3", "D4", "F4"), 4.8, attack=0.05, release=2.5, bright=0.22), 0.9)
    save("intro", track.buf, fade_in=1.5, fade_out=2.0)


def siegerehrung():
    """30 s Schleife in C-Dur, 128 BPM (16 Takte à 1,875 s): Fanfare über Chor und Pauken."""
    beat = 60.0 / 128.0
    bar = 4 * beat
    track = Track(16 * bar)
    progression = [("C3", "E3", "G3"), ("G2", "B2", "D3"), ("A2", "C3", "E3"), ("F2", "A2", "C3")]
    for b in range(16):
        names = progression[b % 4]
        # Überlappung wird nach vorne gefaltet → nahtlose Schleife
        track.add_wrapped(b * bar, chord(choir, names, bar + 0.6, attack=0.3, release=0.6), 0.5)
        for q in range(4):
            freq = note("C2") if q % 2 == 0 else note("G1")
            track.add_wrapped(b * bar + q * beat, timpani(freq, 1.0), 0.8 if q == 0 else 0.45)
    fanfare = [("G4", 0.5), ("G4", 0.5), ("G4", 0.5), ("C5", 1.5), ("G4", 1.0), ("C5", 0.5), ("E5", 3.5),
               ("D5", 1.0), ("C5", 1.0), ("B4", 1.0), ("C5", 1.0), ("D5", 4.0)]
    for phrase_start in (0, 8):
        t = phrase_start * bar
        for nm, beats in fanfare:
            track.add_wrapped(t, brass(note(nm), beats * beat * 0.95, attack=0.03, release=0.12, bright=0.25), 0.5)
            track.add_wrapped(t, brass(note(nm) / 2, beats * beat * 0.95, attack=0.03, release=0.12), 0.3)
            t += beats * beat
    save("siegerehrung", track.buf)


intro()
siegerehrung()
