#!/usr/bin/env python3
"""Cuts the calls of the European birds out of the xeno-canto recordings into assets/ambience/birds/ (docs/ASSET_PIPELINE.md 6.2).

Usage (from the project folder):
    python3 -I tools/fetch_birds.py scratchpad/raw_birds       # once (it writes the manifest of the sources)
    python3 -I tools/prepare_bird_audio.py scratchpad/raw_birds
    python3 -I tools/build_ambience_set.py                     # the species table of game/data/audio/ambience_sounds.tres
    godot --headless --path . --import
Writes birds/<species>_NN.wav (mono), birds/manifest.json (one entry per clip: species, author, XC number, place, licence,
SHA-256 of the source, second of the source it was cut from) and the block of assets/LICENSES.md between its birds markers.
Everything else in assets/ambience/birds/ that this tool did not produce is deleted (it is the only writer of that folder).

Each species has its own detection (band, shortest and longest call, silence that merges two notes): a wren trills for four
seconds, a woodpecker taps for a tenth of a second. The calls are found by their energy over a rolling floor (no hand-picking),
cleaned by spectral subtraction of the quiet stretch before them, faded, and brought to -20 LUFS: the level of every species
is in game/data/audio/ambience_sounds.tres, not in the files. A continuous singer (the skylark never stops for a minute) is
cut in fixed windows around its richest stretches. This was not auditioned by the script: it prints numbers, and the
developer's ear has the last word (REVUE_HUMAINE.md of the lot).
"""
import json
import os
import re
import subprocess
import sys

import numpy as np
from scipy import signal

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import prepare_ambience_audio as amb  # noqa: E402  (detection, filters, loudness)

base = amb.base
SR = amb.SR
OUT = os.path.join(amb.OUT_DIR, "birds")
LICENSES = "assets/LICENSES.md"
BEGIN, END = "<!-- birds:begin (written by tools/prepare_bird_audio.py) -->", "<!-- birds:end -->"

# id -> detection. band: Hz where the call lives; snr: dB over the rolling floor; merge: s of silence inside one call;
# dur: shortest and longest call (s); count: clips kept; gap: s between two kept clips of one recording; hp: high-pass of
# the clip (Hz); window: for a continuous singer, the length (s) of the slice cut instead of detecting calls.
SPECIES = {
    "skylark": {"band": (2000, 8500), "window": 5.0, "count": 4, "gap": 8.0, "hp": 1200},
    "yellowhammer": {"band": (2000, 8000), "snr": 11, "merge": 0.30, "dur": (0.7, 3.2), "count": 4, "gap": 2.0, "hp": 1200},
    "grey_partridge": {"band": (800, 5000), "snr": 11, "merge": 0.15, "dur": (0.25, 1.4), "count": 4, "gap": 2.0, "hp": 500},
    "blackbird": {"band": (1500, 7500), "snr": 12, "merge": 0.40, "dur": (0.8, 4.5), "count": 5, "gap": 3.0, "hp": 900},
    "robin": {"band": (2000, 9000), "snr": 12, "merge": 0.35, "dur": (0.8, 3.5), "count": 5, "gap": 3.0, "hp": 1200},
    "chaffinch": {"band": (2000, 8000), "snr": 12, "merge": 0.25, "dur": (0.8, 3.2), "count": 4, "gap": 3.0, "hp": 1200},
    "wren": {"band": (2500, 9500), "snr": 12, "merge": 0.30, "dur": (1.0, 5.0), "count": 4, "gap": 3.0, "hp": 1500},
    "great_tit": {"band": (2000, 8000), "snr": 12, "merge": 0.45, "dur": (0.5, 3.0), "count": 5, "gap": 2.0, "hp": 1200},
    "great_spotted_woodpecker": {"band": (1200, 8000), "snr": 12, "merge": 0.10, "dur": (0.08, 0.9), "count": 4, "gap": 1.5, "hp": 600},
    "cuckoo": {"band": (400, 1800), "snr": 12, "merge": 0.25, "dur": (0.4, 1.6), "count": 4, "gap": 2.0, "hp": 250},
    "carrion_crow": {"band": (400, 3500), "snr": 9, "merge": 0.20, "dur": (0.25, 1.4), "count": 5, "gap": 1.0, "hp": 250},
    "raven": {"band": (200, 3000), "snr": 9, "merge": 0.20, "dur": (0.25, 1.6), "count": 4, "gap": 1.0, "hp": 150},
    "rook": {"band": (500, 4000), "snr": 9, "merge": 0.15, "dur": (0.15, 1.2), "count": 4, "gap": 1.0, "hp": 300},
    "jackdaw": {"band": (800, 5000), "snr": 9, "merge": 0.12, "dur": (0.08, 0.8), "count": 4, "gap": 1.0, "hp": 400},
}


def decode_file(path: str) -> np.ndarray:
    raw = subprocess.run(["ffmpeg", "-v", "error", "-i", path, "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, dtype=np.float32).astype(np.float64)


def detect(x: np.ndarray, spec: dict) -> list[dict]:
    """The calls of one recording, with the species' own limits (the module-level ones of the beds are for the songbirds)."""
    saved = (amb.MERGE_GAP, amb.MIN_DUR, amb.MAX_DUR)
    amb.MERGE_GAP = spec["merge"]
    amb.MIN_DUR, amb.MAX_DUR = spec["dur"]
    try:
        return amb.detect_calls(x, spec["band"], spec["snr"])
    finally:
        amb.MERGE_GAP, amb.MIN_DUR, amb.MAX_DUR = saved


def richest_windows(x: np.ndarray, spec: dict) -> list[dict]:
    """A continuous singer: windows (non-overlapping) ranked by the energy in the band over their own floor."""
    filtered = amb.band_filter(x, spec["band"][0], spec["band"][1], 4)
    hop = int(0.05 * SR)
    frames = len(filtered) // hop
    env = np.sqrt((filtered[:frames * hop].reshape(frames, hop) ** 2).mean(axis=1))
    db = 20 * np.log10(env + 1e-9)
    size = int(spec["window"] / 0.05)
    out = []
    for start in range(0, frames - size, size // 2):
        seg = db[start:start + size]
        # a steady stretch well above the quietest frames of the recording: loud and without a hole
        out.append({"a": start * 0.05, "b": (start + size) * 0.05, "dur": spec["window"],
                    "snr": float(np.percentile(seg, 20) - np.percentile(db, 10)), "isolation": 1.0})
    return out


def clip_of(x: np.ndarray, call: dict, spec: dict) -> np.ndarray:
    """The call with a little silence around it, cleaned: the quiet stretch before it gives the noise profile."""
    pre, post = (0.0, 0.0) if "window" in spec else (amb.PRE, amb.POST)
    a = max(int((call["a"] - pre) * SR), 0)
    b = min(int((call["b"] + post) * SR), len(x))
    clip = x[a:b].copy()
    noise_end = int((call["a"] - 0.05) * SR)
    noise_start = noise_end - int(0.45 * SR)
    if noise_start >= 0 and noise_end - noise_start > int(0.3 * SR) and "window" not in spec:
        clip = base.reduce_noise(x, x[noise_start:noise_end])[a:b].copy()
    clip = amb.band_filter(clip, spec["hp"], None, 2)
    n_in, n_out = int(0.008 * SR), int((0.25 if "window" in spec else 0.06) * SR)
    n_in = int(0.25 * SR) if "window" in spec else n_in
    clip[:n_in] *= np.linspace(0.0, 1.0, n_in)
    clip[-n_out:] *= np.linspace(1.0, 0.0, n_out)
    return clip


def pick(calls: list[dict], count: int, gap: float) -> list[dict]:
    return amb.pick_calls(calls, count, gap)


# Clips rejected after a review: (xeno-canto number, start in the source in s). XC904390 is tagged "airplane": its first clip
# (0.04 s) carries a broadband low rumble under the cuckoo (spectrogram, review of 17/12/2026).
REJECTED: set[tuple[int, float]] = {(904390, 0.04)}


def build(raw_dir: str) -> list[dict]:
    with open(os.path.join(raw_dir, "manifest.json"), encoding="utf8") as handle:
        sources = json.load(handle)
    os.makedirs(OUT, exist_ok=True)
    produced: list[dict] = []
    print(f"{'clip':34s} {'source':12s} {'at s':>6s} {'dur s':>6s} {'snr':>5s} {'LUFS':>6s} {'peak':>6s}")
    for species_id, spec in SPECIES.items():
        pool: list[tuple[dict, np.ndarray, dict]] = []  # (call, samples, source)
        mine = [s for s in sources if s["species"] == species_id]
        for source in mine:
            x = decode_file(os.path.join(raw_dir, source["file"]))
            found = richest_windows(x, spec) if "window" in spec else detect(x, spec)
            for call in pick([c for c in found if (source["xc"], round(c["a"], 2)) not in REJECTED], spec["count"], spec["gap"]):
                pool.append((call, x, source))
        # the clearest calls of the whole species, spread over its recordings: at most ceil(count / recordings) + 1 of one
        per_source = int(np.ceil(spec["count"] * 1.0 / max(len(mine), 1))) + 1
        pool.sort(key=lambda p: p[0]["snr"] + min(p[0]["isolation"], 1.5) * 6.0, reverse=True)
        taken: dict[int, int] = {}
        chosen = []
        for call, x, source in pool:
            if taken.get(source["xc"], 0) >= per_source:
                continue
            taken[source["xc"]] = taken.get(source["xc"], 0) + 1
            chosen.append((call, x, source))
            if len(chosen) >= spec["count"] * 2:
                break
        chosen = chosen[:spec["count"] * 2] if "window" not in spec else chosen[:spec["count"]]
        if not chosen:
            print(f"!! no call found for {species_id}")
        for k, (call, x, source) in enumerate(chosen):
            clip = clip_of(x, call, spec)
            clip = clip * 10 ** (amb.loudness_gain_db(clip) / 20)
            name = f"{species_id}_{k:02d}.wav"
            amb.encode_wav(clip, os.path.join(OUT, name))
            produced.append({"file": name, "species": species_id, "scientific": source["scientific"], "english": source["english"],
                             "xc": source["xc"], "recordist": source["recordist"], "place": source["place"],
                             "type": source["kind"], "licence": source["licence"], "licence_url": source["licence_url"],
                             "nc": source["nc"], "source_url": source["url"], "source_sha256": source["sha256"],
                             "source_at_s": round(call["a"], 2), "seconds": round(len(clip) / SR, 2)})
            print(f"{name:34s} XC{source['xc']:<10d} {call['a']:6.1f} {len(clip) / SR:6.2f} {call['snr']:5.1f} "
                  f"{base.active_lufs(clip):6.1f} {base.true_peak_db(clip):6.1f}")
    return produced


def licence_block(produced: list[dict]) -> str:
    lines = [BEGIN, "",
             "| Fichier(s) | Espèce | Source (xeno-canto) | Auteur | Licence | Attribution requise |", "|---|---|---|---|---|---|"]
    by_source: dict[int, list[dict]] = {}
    for entry in produced:
        by_source.setdefault(entry["xc"], []).append(entry)
    for xc, entries in sorted(by_source.items(), key=lambda kv: (kv[1][0]["species"], kv[0])):
        first = entries[0]
        files = ", ".join(f"`{e['file']}`" for e in entries)
        licence = first["licence"] + (" — **NC**" if first["nc"] else "")
        place = first["place"] or "lieu non indiqué"
        lines.append(f"| `assets/ambience/birds/` : {files} | {first['english']} (*{first['scientific']}*), {first['type'] or 'son'} | "
                     f"[XC{xc}]({first['source_url']}), {place} — découpé, nettoyé, normalisé par `tools/prepare_bird_audio.py` "
                     f"(SHA-256 de la source `{first['source_sha256'][:12]}…`) — consulté le 17/12/2026 | {first['recordist']} | "
                     f"[{licence}]({first['licence_url']}) | Oui : {first['recordist']}, xeno-canto XC{xc} |")
    lines += ["", END]
    return "\n".join(lines)


def write_licences(produced: list[dict]) -> None:
    text = open(LICENSES, encoding="utf8").read()
    block = licence_block(produced)
    if BEGIN in text:
        text = re.sub(re.escape(BEGIN) + r".*?" + re.escape(END), lambda _: block, text, flags=re.S)
    else:
        text = text.rstrip("\n") + "\n\n## Oiseaux d'ambiance (xeno-canto, 17/12/2026)\n\n" + block + "\n"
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
        if file not in wanted and not file.endswith((".import", ".uid")):
            os.remove(os.path.join(OUT, file))
            print("removed", file)
        elif file.endswith(".import") and file[:-7] not in wanted:
            os.remove(os.path.join(OUT, file))
    print(f"{len(produced)} clips, {len({e['xc'] for e in produced})} recordings")
    return 0


if __name__ == "__main__":
    sys.exit(main())
