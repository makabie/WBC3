"""Erzeugt alberne Platzhalter-Sounds für Walross Battle Cry.

Aufruf (im Projektordner):  python tools/platzhalter_sounds.py
Ergebnis: WAV-Dateien in assets/sounds/

Die Sounds sind absichtlich simpel (Sinus, Sägezahn, Rauschen). Echte
Sounds einfach unter dem gleichen Dateinamen in assets/sounds/ ablegen.
Braucht nur Python 3, keine Zusatzpakete.
"""

import math
import os
import random
import struct
import wave

RATE = 22050
OUT = os.path.join(os.path.dirname(__file__), "..", "assets", "sounds")
random.seed(42)


def save(name, samples):
    path = os.path.join(OUT, name + ".wav")
    peak = max(1e-9, max(abs(s) for s in samples))
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(RATE)
        w.writeframes(b"".join(struct.pack("<h", int(s / peak * 0.85 * 32767)) for s in samples))
    print("geschrieben:", os.path.normpath(path))


def env(i, n, attack=0.01, release=0.3):
    t = i / RATE
    total = n / RATE
    a = min(1.0, t / attack) if attack > 0 else 1.0
    r = min(1.0, (total - t) / release) if release > 0 else 1.0
    return max(0.0, a * r)


def tone(freq_fn, seconds, wave_fn=math.sin, attack=0.01, release=0.2, vibrato=0.0):
    n = int(seconds * RATE)
    out, phase = [], 0.0
    for i in range(n):
        t = i / RATE
        f = freq_fn(t) * (1 + vibrato * math.sin(2 * math.pi * 7 * t))
        phase += 2 * math.pi * f / RATE
        out.append(wave_fn(phase) * env(i, n, attack, release))
    return out


def saw(p):
    return (p / math.pi) % 2 - 1


def noise(seconds, attack=0.005, release=0.3, lowpass=0.5):
    n = int(seconds * RATE)
    out, last = [], 0.0
    for i in range(n):
        last = last + lowpass * (random.uniform(-1, 1) - last)
        out.append(last * env(i, n, attack, release))
    return out


def mix(*tracks):
    n = max(len(t) for t in tracks)
    return [sum(t[i] for t in tracks if i < len(t)) for i in range(n)]


def roar(base, seconds, rough):
    """Walross-Gebrüll: Sägezahn mit Vibrato + Rauschen."""
    voice = tone(lambda t: base * (1 + 0.15 * math.sin(t * 9)), seconds, saw, 0.05, 0.25, vibrato=0.03)
    grit = noise(seconds, 0.05, 0.25, 0.3)
    return mix(voice, [g * rough for g in grit])


os.makedirs(OUT, exist_ok=True)

save("schrei_1", roar(95, 0.45, 0.5))           # Grunzen
save("schrei_2", roar(120, 0.8, 0.9))           # Brüllen
save("schrei_3", mix(roar(150, 1.3, 1.5), roar(75, 1.3, 1.0)))  # Urschrei
save("platsch", mix(noise(0.7, 0.002, 0.6, 0.6),
                    tone(lambda t: 400 * math.exp(-t * 6) + 80, 0.4, math.sin, 0.002, 0.3)))
save("hieb", mix(noise(0.12, 0.001, 0.1, 0.9), tone(lambda t: 900 - t * 3000, 0.12, math.sin, 0.001, 0.08)))
save("sprint", tone(lambda t: 150 + t * 900, 0.35, saw, 0.01, 0.15))
save("anker", tone(lambda t: 70, 0.3, saw, 0.005, 0.2))
save("rutschen", tone(lambda t: 600 + 300 * math.sin(t * 40), 0.6, math.sin, 0.01, 0.3))
save("riss", noise(0.25, 0.001, 0.2, 0.95))
save("bruch", mix(noise(0.6, 0.002, 0.5, 0.4), tone(lambda t: 120 - t * 80, 0.5, saw, 0.002, 0.4)))
save("fisch", tone(lambda t: 1200 - t * 1500, 0.3, math.sin, 0.005, 0.1))
save("countdown", tone(lambda t: 660, 0.15, math.sin, 0.005, 0.05))
save("los", tone(lambda t: 990, 0.4, math.sin, 0.005, 0.2))
save("rundensieg", sum((tone(lambda t, f=f: f, 0.18, saw, 0.005, 0.08) for f in (523, 659, 784, 1046)), []))
save("fanfare", sum((tone(lambda t, f=f: f, d, saw, 0.01, 0.1, 0.01) for f, d in
                     ((392, 0.2), (392, 0.2), (392, 0.2), (523, 0.6), (659, 0.3), (784, 0.9))), []))
# Zufallsevents (neue Sounds immer hier unten anhängen – der feste Seed lässt
# die bisherigen Dateien dann unverändert)
save("orca", mix(tone(lambda t: 220 + 180 * math.sin(t * 6), 1.0, math.sin, 0.05, 0.4, vibrato=0.02),
                 noise(1.0, 0.3, 0.5, 0.15)))   # Orca-Pfiff über Wellenrauschen
save("sturm", noise(1.6, 0.5, 0.8, 0.08))       # Windböe
save("robbe", sum((tone(lambda t, f=f: f * (1 - t), 0.16, saw, 0.005, 0.06) + [0.0] * 1500
                   for f in (520, 460, 560)), []))  # „Ork! Ork! Ork!“
# Power-ups
save("powerup", sum((tone(lambda t, f=f: f, 0.09, math.sin, 0.003, 0.05) for f in (660, 880, 1175, 1568)), []))  # „Pling-pling!“
# Battle-Cry-Arena
save("kanone", mix(tone(lambda t: 300 - t * 900, 0.14, saw, 0.002, 0.1),
                   noise(0.1, 0.001, 0.08, 0.7)))   # „Plopp!“ der Fisch-Kanone
save("treffer", mix(noise(0.12, 0.001, 0.1, 0.5),
                    tone(lambda t: 220 - t * 600, 0.12, math.sin, 0.001, 0.1)))  # nasses Klatschen
save("ko", sum((tone(lambda t, f=f: f * (1 - 0.4 * t), 0.22, saw, 0.005, 0.12) for f in (440, 330, 220)), []))  # „Wäh-wäh-wääh“
save("laden", tone(lambda t: 90 + t * 260, 0.5, saw, 0.05, 0.15, vibrato=0.04))  # anschwellendes Grollen beim Super-Laden
# Robben-Granate und Eiszapfen-Falle
save("explosion", mix(noise(0.6, 0.002, 0.5, 0.5),
                      tone(lambda t: 140 * math.exp(-t * 4) + 40, 0.5, saw, 0.002, 0.4)))  # dumpfer Knall
save("falle", sum((tone(lambda t, f=f: f - t * 600, 0.07, math.sin, 0.002, 0.04) for f in (1800, 2400)), []))  # „Klirr!“ der Eiszapfen
# Arena-Power-ups
save("bonus", sum((tone(lambda t, f=f: f, 0.07, math.sin, 0.003, 0.04) for f in (523, 659, 784, 1047)), []))  # „Ding-ding!“ beim Aufheben
save("netzteil", mix(noise(0.45, 0.01, 0.3, 0.9),
                     tone(lambda t: 3000 - t * 2500, 0.4, saw, 0.002, 0.3)))  # Surren und Knistern des Netzteils
save("feuer", mix(noise(0.5, 0.05, 0.4, 0.25),
                  tone(lambda t: 120 + t * 60, 0.5, saw, 0.05, 0.3, vibrato=0.1)))  # Fauchen der scharfen Pizza
save("blubbern", sum((tone(lambda t, f=f: f + t * 300, 0.1, math.sin, 0.01, 0.07) + [0.0] * 800
                      for f in (180, 240, 210)), []))  # Blubbern der Wasserpfeife
# Rennen: Schrei-Bremse
save("bremse", mix(noise(0.35, 0.002, 0.3, 0.3),
                   tone(lambda t: 700 - t * 1500, 0.35, saw, 0.002, 0.25)))  # „Fwuuuu“: Schallwelle bremst ab
# Herde gegen Eisbär
save("mampf", sum((tone(lambda t, f=f: f * (1 - 0.5 * t), 0.1, saw, 0.003, 0.05) + [0.0] * 800
                   for f in (180, 150, 120)), []))  # „Mampf-mampf-mampf!“ beim Fangen
save("baer_flucht", sum((tone(lambda t, f=f: f + t * 500, 0.14, saw, 0.005, 0.07, vibrato=0.06)
                         for f in (320, 430, 560)), []))  # „Huiiii!“: der Bär nimmt Reißaus
