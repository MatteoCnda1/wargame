#!/usr/bin/env python3
"""Cuts the horse sounds of the ambience out of the archive.org recordings into assets/ambience/horses/.

Usage (from the project folder):
    python3 -I tools/fetch_horses.py scratchpad/raw_horses
    python3 -I tools/prepare_horse_audio.py scratchpad/raw_horses
    python3 -I tools/build_horse_set.py          # game/data/audio/horse_sounds.tres
    godot --headless --path . --import
Writes horses/<kind>_NN.wav (mono), horses/manifest.json (clip -> source item and file, SHA-256, second of the source) and the
block of assets/LICENSES.md between its horse markers. It is the only writer of assets/ambience/horses/ (it deletes the rest).

Six kinds: snort, nicker (the soft call of a calm horse), neigh (the loud, high call of an agitated one), paw (a hoof scraping
the ground), stamp (a hoof coming down), tack (the jingle of bit and harness). Each is found in its recordings by its energy
in its own band over a rolling floor (no hand-picking), cleaned by spectral subtraction of the quiet stretch before it, faded,
and brought to -20 LUFS: the level of each kind is in game/data/audio/horse_sounds.tres, not in the files. Not auditioned by
the script: it prints numbers, and the developer's ear has the last word (REVUE_HUMAINE.md of the lot).
"""
import json
import os
import re
import sys

import numpy as np

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import prepare_ambience_audio as amb  # noqa: E402
import prepare_bird_audio as birds  # noqa: E402

base = amb.base
SR = amb.SR
OUT = os.path.join(amb.OUT_DIR, "horses")
LICENSES = "assets/LICENSES.md"
BEGIN, END = "<!-- horses:begin (written by tools/prepare_horse_audio.py) -->", "<!-- horses:end -->"

R1, R2, G38 = "Red_Library_Animals_Horses_1__", "Red_Library_Animals_Horses_2__", "GOLD_TAPE_38_Horses__"
# kind -> detection (see prepare_bird_audio.SPECIES) and the files it is looked for in.
KINDS = {
    "snort": {"band": (300, 7000), "snr": 10, "merge": 0.15, "dur": (0.25, 1.6), "count": 8, "gap": 1.5, "hp": 150,
              "files": [R1 + "R12-57-Horses_Snorting.wav", R1 + "R13-04-Horse_Snort.wav", R1 + "R13-33-Horse_Breath_and_Snort.wav",
                        G38 + "G38-16-Four_Horse_Snorts.wav", G38 + "G38-08-Horses_Snorting.wav", R1 + "R12-54-Horse_Snorts_and_Moves_Nervously.wav",
                        R2 + "R13-48-Horse_Slow_Approach_and_Loud_Snort.wav"]},
    "nicker": {"band": (400, 5000), "snr": 9, "merge": 0.3, "dur": (0.5, 2.6), "count": 5, "gap": 3.0, "hp": 200,
               "files": [R1 + "R12-55-Small_Horse_Whinnies.wav", R1 + "R12-60-Horses_Snort_and_Vocalize.wav"]},
    "neigh": {"band": (500, 6000), "snr": 10, "merge": 0.35, "dur": (0.9, 4.2), "count": 8, "gap": 3.0, "hp": 250,
              "files": [G38 + "G38-18-Agitated_Horse_Whinnies.wav", G38 + "G38-11-Frightened_Horse_Vocals.wav", R1 + "R13-02-Scared_Neighs.wav",
                        R1 + "R13-01-Scared_Horse.wav", G38 + "G38-07-Horse_Whinnies.wav", G38 + "G38-12-Horse_Whinnies.wav",
                        G38 + "G38-15-Perfect_Horse_Whinny.wav", G38 + "G38-17-Many_Horse_Whinnies.wav", R1 + "R12-58-Several_Horse_Whinnies.wav"]},
    "paw": {"band": (60, 1200), "snr": 9, "merge": 0.12, "dur": (0.08, 0.9), "count": 6, "gap": 1.2, "hp": 40,
            "files": [R1 + "R13-06-Horse_Pawing.wav", R2 + "R13-41-Horse_Pawing_and_Rustling.wav"]},
    "stamp": {"band": (50, 900), "snr": 12, "merge": 0.08, "dur": (0.06, 0.6), "count": 6, "gap": 0.8, "hp": 40,
              "files": [R1 + "R13-09-Horse_on_Ground.wav", R1 + "R13-06-Horse_Pawing.wav"]},
    "tack": {"band": (2500, 11000), "snr": 10, "merge": 0.2, "dur": (0.2, 1.8), "count": 6, "gap": 1.5, "hp": 1200,
             "files": [R1 + "R13-15-Horse_Steady_with_Tack_Jingle.wav"]},
}


def build(raw_dir: str) -> list[dict]:
    with open(os.path.join(raw_dir, "manifest.json"), encoding="utf8") as handle:
        sources = {s["file"]: s for s in json.load(handle)}
    os.makedirs(OUT, exist_ok=True)
    produced: list[dict] = []
    print(f"{'clip':16s} {'source':58s} {'at s':>6s} {'dur s':>6s} {'snr':>5s} {'LUFS':>6s} {'peak':>6s}")
    for kind, spec in KINDS.items():
        pool = []
        for file in spec["files"]:
            if file not in sources:
                print("!! missing source", file)
                continue
            x = birds.decode_file(os.path.join(raw_dir, file))
            for call in birds.pick(birds.detect(x, spec), spec["count"], spec["gap"]):
                pool.append((call, x, sources[file]))
        pool.sort(key=lambda p: p[0]["snr"] + min(p[0]["isolation"], 1.5) * 6.0, reverse=True)
        per_source = int(np.ceil(spec["count"] / max(len(spec["files"]), 1))) + 1
        taken: dict[str, int] = {}
        chosen = []
        for call, x, source in pool:
            if taken.get(source["file"], 0) >= per_source:
                continue
            taken[source["file"]] = taken.get(source["file"], 0) + 1
            chosen.append((call, x, source))
            if len(chosen) >= spec["count"]:
                break
        if not chosen:
            print(f"!! nothing found for {kind}")
        for k, (call, x, source) in enumerate(sorted(chosen, key=lambda c: c[2]["file"] + f"{c[0]['a']:08.2f}")):
            clip = birds.clip_of(x, call, spec)
            clip = clip * 10 ** (amb.loudness_gain_db(clip) / 20)
            name = f"{kind}_{k:02d}.wav"
            amb.encode_wav(clip, os.path.join(OUT, name))
            produced.append({"file": name, "kind": kind, "item": source["item"], "source_file": source["name"], "page": source["page"],
                             "source_sha256": source["sha256"], "source_at_s": round(call["a"], 2), "seconds": round(len(clip) / SR, 2)})
            print(f"{name:16s} {source['name'][:58]:58s} {call['a']:6.1f} {len(clip) / SR:6.2f} {call['snr']:5.1f} "
                  f"{base.active_lufs(clip):6.1f} {base.true_peak_db(clip):6.1f}")
    return produced


def licence_block(produced: list[dict]) -> str:
    lines = [BEGIN, "",
             "| Fichier(s) | Type | Source | Licence | Attribution requise |", "|---|---|---|---|---|"]
    by_source: dict[str, list[dict]] = {}
    for entry in produced:
        by_source.setdefault(entry["source_file"], []).append(entry)
    for source_file, entries in sorted(by_source.items()):
        first = entries[0]
        files = ", ".join(f"`{e['file']}`" for e in entries)
        lines.append(f"| `assets/ambience/horses/` : {files} | cheval ({', '.join(sorted({e['kind'] for e in entries}))}) | "
                     f"archive.org, [{first['item']}]({first['page']}), fichier « {source_file} » (« USC Optical Sound Effects Library », bibliothèques « Red » et « Gold ») : "
                     f"découpé, nettoyé, normalisé par `tools/prepare_horse_audio.py` (SHA-256 de la source `{first['source_sha256'][:12]}…`) — "
                     f"consulté le 17/12/2026 | [CC0 1.0](https://creativecommons.org/publicdomain/zero/1.0/) **à remplacer si le jeu est vendu** (CC0 déclaré par Craig Smith, "
                     f"de USC, qui a numérisé ces bruitages optiques 35 mm de studios d'Hollywood des années 1930–1950, ayants droit inconnus : "
                     f"[Freesound, compte craigsmith](https://freesound.org/people/craigsmith/), billets [2020](https://blog.freesound.org/?p=901) et "
                     f"[2023](https://blog.freesound.org/?p=1064) ; déposés sur archive.org le 19/05/2023 par le compte jscott@archive.org) | Non |")
    lines += ["", END]
    return "\n".join(lines)


def write_licences(produced: list[dict]) -> None:
    text = open(LICENSES, encoding="utf8").read()
    block = licence_block(produced)
    if BEGIN in text:
        text = re.sub(re.escape(BEGIN) + r".*?" + re.escape(END), lambda _: block, text, flags=re.S)
    else:
        text = text.rstrip("\n") + "\n\n## Chevaux d'ambiance (archive.org, 17/12/2026)\n\n" + block + "\n"
    with open(LICENSES, "w", encoding="utf8") as handle:
        handle.write(text)


def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    if len(args) != 1:
        print(__doc__)
        return 2
    produced = build(os.path.abspath(args[0]))
    with open(os.path.join(OUT, "manifest.json"), "w", encoding="utf8") as handle:
        json.dump(produced, handle, indent=1, ensure_ascii=False)
        handle.write("\n")
    write_licences(produced)
    wanted = {e["file"] for e in produced} | {"manifest.json"}
    for file in sorted(os.listdir(OUT)):
        if file.endswith((".import", ".uid")):
            if file[:file.rindex(".")] not in wanted:
                os.remove(os.path.join(OUT, file))
        elif file not in wanted:
            os.remove(os.path.join(OUT, file))
            print("removed", file)
    print(f"{len(produced)} clips")
    return 0


if __name__ == "__main__":
    sys.exit(main())
