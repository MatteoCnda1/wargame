#!/usr/bin/env python3
"""Fetches recordings of European birds from xeno-canto.org for the ambience (docs/ASSET_PIPELINE.md 6.2).

Usage (from the project folder):
    python3 -I tools/fetch_birds.py --list                      # what would be taken, nothing downloaded
    python3 -I tools/fetch_birds.py scratchpad/raw_birds        # download into a new, empty folder

Why this script and not a key: the API of xeno-canto (v3) needs an account key, which this project does not hold, so it is
not used and not worked around. The public search page (explore) and the download link of each recording work without an
account; this script reads the first, picks recordings by the rules below, and downloads at most PER_SPECIES files of each
species, one request a second.

Rules of the pick (all of them, per recording):
  * quality A, recorded in France (the Western-Europe sound of the battles: Crecy, Poitiers, Azincourt), 8 to 90 s long;
    when a species has too few, the search widens in turn to Europe, then to quality B (LADDER; the manifest says which);
  * a licence among CC0, CC BY, CC BY-SA, CC BY-NC, CC BY-NC-SA. NEVER a "no derivatives" licence: the clips are cut;
  * CC0 and CC BY first, then the others; a different recordist for each file of a species when there are enough.
The downloads are untrusted data: they go to the folder given, each file is checked to be audio (WAV, MP3, FLAC or Ogg, as uploaded), hashed (SHA-256) and listed
in <folder>/manifest.json with the species, the author, the XC number, the place and the licence. prepare_bird_audio.py reads
that manifest and passes it on to assets/ambience/birds/manifest.json (the source of the lines of assets/LICENSES.md).
"""
import hashlib
import html
import json
import os
import re
import sys
import time
import urllib.parse
import urllib.request

USER_AGENT = "asset-fetch/1.0"
EXPLORE = "https://xeno-canto.org/explore?query="
DOWNLOAD = "https://xeno-canto.org/{xc}/download"
PER_SPECIES = 3
LENGTH_RANGE = (8, 90)
PAUSE_SECONDS = 1.0

# id -> (scientific name used by the search, sound type, English name). The ids are the names the game uses.
SPECIES = {
    "skylark": ("Alauda arvensis", "song", "Eurasian Skylark"),
    "yellowhammer": ("Emberiza citrinella", "song", "Yellowhammer"),
    "grey_partridge": ("Perdix perdix", "call", "Grey Partridge"),
    "blackbird": ("Turdus merula", "song", "Common Blackbird"),
    "robin": ("Erithacus rubecula", "song", "European Robin"),
    "chaffinch": ("Fringilla coelebs", "song", "Common Chaffinch"),
    "wren": ("Troglodytes troglodytes", "song", "Eurasian Wren"),
    "great_tit": ("Parus major", "song", "Great Tit"),
    "great_spotted_woodpecker": ("Dendrocopos major", "call", "Great Spotted Woodpecker"),
    "cuckoo": ("Cuculus canorus", "song", "Common Cuckoo"),
    "carrion_crow": ("Corvus corone", "call", "Carrion Crow"),
    "raven": ("Corvus corax", "call", "Common Raven"),
    "rook": ("Corvus frugilegus", "call", "Rook"),
    "jackdaw": ("Coloeus monedula", "call", "Eurasian Jackdaw"),
}
# Licence url fragment -> (short name, rank: lower is preferred, non-commercial).
LICENCES = {
    "publicdomain/zero": ("CC0", 0, False),
    "licenses/by/": ("CC BY", 1, False),
    "licenses/by-sa/": ("CC BY-SA", 2, False),
    "licenses/by-nc/": ("CC BY-NC", 3, True),
    "licenses/by-nc-sa/": ("CC BY-NC-SA", 4, True),
}


def get(url: str) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=60) as response:
        return response.read()


def audio_extension(data: bytes) -> str | None:
    """The kind of audio file by its first bytes (xeno-canto serves the file as the recordist uploaded it)."""
    if data[:4] == b"RIFF" and data[8:12] == b"WAVE":
        return "wav"
    if data[:3] == b"ID3" or (len(data) > 1 and data[0] == 0xFF and data[1] & 0xE0 == 0xE0):
        return "mp3"
    if data[:4] == b"fLaC":
        return "flac"
    if data[:4] == b"OggS":
        return "ogg"
    return None


def licence_of(url: str) -> tuple[str, int, bool] | None:
    """None for anything that is not in the allowed list (every 'nd' licence among them)."""
    for fragment, value in LICENCES.items():
        if fragment in url:
            return value
    return None


def parse_rows(page: str) -> list[dict]:
    rows = []
    for row in page.split("<tr >")[1:]:
        number = re.search(r"xeno-canto\.org/(\d+)/download", row)
        length = re.search(r"<td>\s*(\d+):(\d+)</td>", row)
        author = re.search(r"contributor/[^']*'>([^<]*)", row)
        place = re.search(r"loc=[^\"]*\">([^<]*)</a></td><td>(\d*)</td><td>([^<]*)</td>", row)
        licence = re.search(r"title=\"Creative Commons[^\"]*\"><a href=\"([^\"]*)\"", row)
        if not (number and length and author and licence):
            continue
        rows.append({
            "xc": int(number.group(1)),
            "seconds": int(length.group(1)) * 60 + int(length.group(2)),
            "recordist": html.unescape(author.group(1)).strip(),
            "place": html.unescape(place.group(1)).replace("  ", " ").strip() if place else "",
            "kind": html.unescape(place.group(3)).strip() if place else "",
            "licence_url": licence.group(1),
        })
    return rows


# The searches tried in turn until a species has enough recordings: France with quality A first, then wider.
LADDER = ("cnt:France q:A", "area:europe q:A", "cnt:France q:B", "area:europe q:B")


def candidates(species_id: str) -> list[dict]:
    scientific, kind, english = SPECIES[species_id]
    rows: list[dict] = []
    for where in LADDER:
        query = f"{scientific} type:{kind} {where} len:{LENGTH_RANGE[0]}-{LENGTH_RANGE[1]}"
        page = get(EXPLORE + urllib.parse.quote_plus(query)).decode("utf8", errors="replace")
        time.sleep(PAUSE_SECONDS)
        for row in parse_rows(page):
            licence = licence_of(row["licence_url"])
            if licence is None or not (LENGTH_RANGE[0] <= row["seconds"] <= LENGTH_RANGE[1]):
                continue
            row.update(species=species_id, scientific=scientific, english=english, licence=licence[0], rank=licence[1],
                       nc=licence[2], search=where)
            rows.append(row)
        if len({r["recordist"] for r in rows}) >= PER_SPECIES:
            break
    return rows


def pick(rows: list[dict]) -> list[dict]:
    """The best licence first, a new recordist for each file while there is one, the longer recording breaking ties."""
    ranked = sorted(rows, key=lambda r: (r["rank"], -r["seconds"]))
    chosen: list[dict] = []
    for row in ranked:
        if row["recordist"] not in {c["recordist"] for c in chosen}:
            chosen.append(row)
        if len(chosen) >= PER_SPECIES:
            return chosen
    for row in ranked:
        if row not in chosen:
            chosen.append(row)
        if len(chosen) >= PER_SPECIES:
            break
    return chosen


def main() -> int:
    args = [a for a in sys.argv[1:] if not a.startswith("--")]
    listing = "--list" in sys.argv
    if not listing and len(args) != 1:
        print(__doc__)
        return 2
    out_dir = None
    if not listing:
        out_dir = os.path.abspath(args[0])
        if os.path.exists(out_dir) and os.listdir(out_dir):
            print("refusing to write into a folder that is not empty:", out_dir)
            return 2
        os.makedirs(out_dir, exist_ok=True)
    manifest = []
    for species_id in SPECIES:
        rows = candidates(species_id)
        time.sleep(PAUSE_SECONDS)
        chosen = pick(rows)
        print(f"{species_id:26s} {len(rows):3d} candidates, {len(chosen)} taken")
        for row in chosen:
            print(f"    XC{row['xc']:<8d} {row['seconds']:3d} s  {row['licence']:12s} {row['recordist'][:24]:24s} {row['place'][:60]}")
            if listing:
                continue
            data = get(DOWNLOAD.format(xc=row["xc"]))
            time.sleep(PAUSE_SECONDS)
            extension = audio_extension(data)
            if extension is None:
                print("      not an audio file, skipped")
                continue
            name = f"XC{row['xc']}.{extension}"
            with open(os.path.join(out_dir, name), "wb") as handle:
                handle.write(data)
            manifest.append({**row, "file": name, "sha256": hashlib.sha256(data).hexdigest(), "bytes": len(data),
                             "url": f"https://xeno-canto.org/{row['xc']}"})
    if out_dir:
        with open(os.path.join(out_dir, "manifest.json"), "w", encoding="utf8") as handle:
            json.dump(manifest, handle, indent=1, ensure_ascii=False)
        print(f"{len(manifest)} files in {out_dir}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
