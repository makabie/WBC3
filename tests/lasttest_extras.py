#!/usr/bin/env python3
"""Lasttest der Extras-Verteilung mit 12 Instanzen auf einem PC.

Startet 12 Instanzen ohne Fenster (--headless): einen Host und 11 Clients,
jede mit eigenem --profil. Mit --extras-test füllt jede Instanz alle
vorhandenen Extras mit Maximalgröße (ohne sie zu speichern) und meldet, wann
alle fremden Extras da sind. Gemessen wird auf dem Host die Dauer
„Match startet“ → „Runde 1 startet“.

Drei Läufe:
  basis  ohne Extras, ohne Verzögerung (Vergleichswert)
  A      mit Extras, --autostart-delay=30: alle Clients müssen VOR dem Start
         vollständig sein; Start höchstens 0,5 s langsamer als „basis“
  B      mit Extras, ohne Verzögerung: gleiche 0,5-s-Grenze, die Übertragung
         wird notfalls im Match fertig, niemand verliert die Verbindung

Aufruf (Godot-Pfad als Argument oder Umgebungsvariable GODOT):
  python tests/lasttest_extras.py --godot C:\\Tools\\Godot\\Godot_v4.7.2-stable_win64_console.exe
  python tests/lasttest_extras.py --laeufe basis,B

Die Konsolenausgaben jeder Instanz landen in build/lasttest/<lauf>/.
"""

import argparse
import os
import re
import subprocess
import sys
import time
from pathlib import Path

PROJECT = Path(__file__).resolve().parent.parent
MAX_SLOWDOWN = 0.5

RE_ROUND1 = re.compile(r"\[Match\] Runde 1 startet \(([\d.]+) s nach Matchstart\)")
RE_COMPLETE = re.compile(r"\[Extras\] Alle fremden Extras da \((\d+) Spieler, (Lobby|Match)\) nach ([\d.]+) s")
RE_LOST = re.compile(r"Die Verbindung zum Host wurde getrennt|Keine Verbindung zum Host möglich")
RE_LEFT = re.compile(r"\[Netzwerk\] Spieler \d+ hat das Spiel verlassen")

RUNS = {
    # name: (mit Extras, Autostart-Verzögerung, Laufzeit der Clients in s)
    "basis": (False, 0, 25),
    "A": (True, 30, 55),
    # B: Im Match tröpfelt der Rest gedrosselt nach (1 Teil/0,1 s = 160 KB/s je
    # Empfänger). Mit Skin, vier vollen Sounds und Foto sind das bis zu ~8 MB pro
    # Client → ~50 s.
    "B": (True, 0, 85),
}


def start_instance(godot: str, index: int, players: int, extras: bool, delay: int,
                   quit_after: int, log_path: Path) -> subprocess.Popen:
    args = [godot, "--headless", "--path", str(PROJECT), "--",
            "--profil=lasttest%02d" % index, "--name=Walross%02d" % index, "--bot"]
    if index == 1:
        args += ["--host", "--autostart=%d" % players, "--quit=%d" % (quit_after + 3)]
        if delay > 0:
            args.append("--autostart-delay=%d" % delay)
    else:
        args += ["--join=127.0.0.1", "--quit=%d" % quit_after]
    if extras:
        args.append("--extras-test")
    log = open(log_path, "wb")
    return subprocess.Popen(args, stdout=log, stderr=subprocess.STDOUT, cwd=PROJECT)


def run(godot: str, name: str, players: int) -> dict:
    extras, delay, quit_after = RUNS[name]
    log_dir = PROJECT / "build" / "lasttest" / name
    log_dir.mkdir(parents=True, exist_ok=True)
    print("Lauf %s: %d Instanzen, Extras %s, Verzögerung %d s ..." % (
        name, players, "an" if extras else "aus", delay), flush=True)
    procs = [start_instance(godot, 1, players, extras, delay, quit_after, log_dir / "01_host.log")]
    time.sleep(1.5)
    for i in range(2, players + 1):
        procs.append(start_instance(godot, i, players, extras, delay, quit_after, log_dir / ("%02d.log" % i)))
        time.sleep(0.2)
    for proc in procs:
        try:
            proc.wait(timeout=quit_after + 60)
        except subprocess.TimeoutExpired:
            proc.kill()
    logs = [(log_dir / ("01_host.log" if i == 1 else "%02d.log" % i)).read_bytes().decode("utf-8", "replace")
            for i in range(1, players + 1)]
    return {"logs": logs, "exit_codes": [p.returncode for p in procs]}


def evaluate(name: str, result: dict, players: int, baseline: float | None) -> tuple[list[str], float | None]:
    errors = []
    logs = result["logs"]
    host = logs[0]
    match = RE_ROUND1.search(host)
    round1 = float(match.group(1)) if match else None
    if round1 is None:
        errors.append("Host: Runde 1 hat nicht begonnen")
    else:
        print("  Matchstart → Runde 1: %.2f s" % round1)
    host_before_round = host[:match.start()] if match else host
    if RE_LEFT.search(host_before_round):
        errors.append("Host: Spieler haben vor Runde 1 das Spiel verlassen")
    for i, log in enumerate(logs, start=1):
        if i > 1 and "[Lobby] Match startet" not in log:
            errors.append("Instanz %d: Match nicht gestartet" % i)
        if RE_LOST.search(log):
            errors.append("Instanz %d: Verbindung verloren" % i)
        if RUNS[name][0]:
            complete = [m for m in RE_COMPLETE.finditer(log) if int(m.group(1)) == players]
            if not complete:
                errors.append("Instanz %d: nicht alle fremden Extras angekommen" % i)
            elif name == "A" and complete[0].group(2) != "Lobby":
                errors.append("Instanz %d: Extras erst im Match vollständig" % i)
            else:
                print("  Instanz %2d: alle Extras da (%s) nach %s s" % (i, complete[0].group(2), complete[0].group(3)))
    if baseline is not None and round1 is not None and round1 > baseline + MAX_SLOWDOWN:
        errors.append("Start %.2f s langsamer als ohne Extras (erlaubt: %.1f s)" % (round1 - baseline, MAX_SLOWDOWN))
    return errors, round1


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--godot", default=os.environ.get("GODOT", ""), help="Pfad zur Godot-Konsolen-EXE")
    parser.add_argument("--spieler", type=int, default=12)
    parser.add_argument("--laeufe", default="basis,A,B", help="Kommagetrennt: basis, A, B")
    args = parser.parse_args()
    if not args.godot:
        print("Bitte den Godot-Pfad angeben (--godot oder Umgebungsvariable GODOT).")
        return 2
    runs = [r.strip() for r in args.laeufe.split(",") if r.strip()]
    if any(r not in RUNS for r in runs):
        print("Unbekannter Lauf. Erlaubt: %s" % ", ".join(RUNS))
        return 2
    if "basis" in runs:
        runs.remove("basis")
        runs.insert(0, "basis")
    baseline = None
    failed = False
    for name in runs:
        errors, round1 = evaluate(name, run(args.godot, name, args.spieler), args.spieler, baseline)
        if name == "basis":
            baseline = round1
        for error in errors:
            print("  ✗ " + error)
        print("  %s\n" % ("BESTANDEN" if not errors else "FEHLGESCHLAGEN"))
        failed = failed or bool(errors)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.exit(main())
