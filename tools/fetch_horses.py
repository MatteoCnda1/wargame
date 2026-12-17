#!/usr/bin/env python3
"""Fetches the horse recordings of the ambience from archive.org (docs/ASSET_PIPELINE.md 6.2).

Usage (from the project folder):  python3 -I tools/fetch_horses.py scratchpad/raw_horses   (a new, empty folder)

Three archive.org items of the "USC Optical Sound Effects Library" (collection usc-sound-effect-archive), each declared CC0 1.0 by
the item's metadata (`licenseurl` = https://creativecommons.org/publicdomain/zero/1.0/, checked on 17/12/2026). Provenance (review
of 17/12/2026): 35 mm optical sound effects of Hollywood studios of the 1930s to 1950s (Paramount, Warner Brothers...), digitized by
Craig Smith of USC, who published them as CC0 on Freesound (account craigsmith; posts https://blog.freesound.org/?p=901 and ?p=1064)
on his own view that they were never separate intellectual properties; the studios released nothing. Uploaded to archive.org on
19/05/2023 by jscott@archive.org. To be replaced if the game is ever sold: "Red Library: Animals Horses 1 and 2",
"GOLD TAPE: 38 Horses". 23 files are taken (snorts, whinnies and neighs, pawing, hooves, tack), each pinned by its SHA-256:
a file that differs is refused. The downloads are untrusted data: they go to the folder given and are only read by
prepare_horse_audio.py. One request every 1.5 s, User-Agent asset-fetch/1.0.
"""
import hashlib
import json
import os
import sys
import time
import urllib.parse
import urllib.request

# (archive.org item, file, SHA-256)
FILES = [
    ("Red_Library_Animals_Horses_1", "R12-54-Horse Snorts and Moves Nervously.wav", "2c8a0a2390fa586da7bbe6af5f3b10c4795ad4d5989541d01914f919fc38cf9b"),
    ("Red_Library_Animals_Horses_1", "R12-55-Small Horse Whinnies.wav", "72c3f39f0c1c8ba99ac609ba83fd57cf70d642999e93e0bce8d7704cb9101193"),
    ("Red_Library_Animals_Horses_1", "R12-57-Horses Snorting.wav", "a84f5efb78fce78b6b111f859c26155d28777924bb6b1d2cfae3ea6b058b2f1f"),
    ("Red_Library_Animals_Horses_1", "R12-58-Several Horse Whinnies.wav", "b676422ea43a0d3ce18e6e43466575d306d968dd58e0984588f8a28ae4d058d0"),
    ("Red_Library_Animals_Horses_1", "R12-60-Horses Snort and Vocalize.wav", "63db9eabe03ef7d45735e9f02c85e462f00a8ed136613ba4ed508df1528721f2"),
    ("Red_Library_Animals_Horses_1", "R13-01-Scared Horse.wav", "8f6f04721c83f4e04ff7e853278e08d30824447b1f3bd4b3e69fc56910dee8c0"),
    ("Red_Library_Animals_Horses_1", "R13-02-Scared Neighs.wav", "c82d6de3f1ceccc83a9382bd90ef9acd79b0301711502c592f45035e73b23433"),
    ("Red_Library_Animals_Horses_1", "R13-04-Horse Snort.wav", "37e643784af8aae8176eeb7b037de36d6c7f0fd3587b54a33be12524bb1490ec"),
    ("Red_Library_Animals_Horses_1", "R13-05-Horse Breathing.wav", "0d237d5a4b0caf624f170641e11f88fc94f3fcac69eb45b5f97b036f8cbdce7e"),
    ("Red_Library_Animals_Horses_1", "R13-06-Horse Pawing.wav", "81511c9fe428918261de31067bd648809248af387eb030563f4ae38f54b59b4f"),
    ("Red_Library_Animals_Horses_1", "R13-09-Horse on Ground.wav", "35a65345f3844f1c4261a5c2d7ae1850d24cf0d3c082a69bba518fc261927aa4"),
    ("Red_Library_Animals_Horses_1", "R13-15-Horse Steady with Tack Jingle.wav", "40a6f509729e30bb7694949593e5e003640e81b22072349f78e99a716d43871b"),
    ("Red_Library_Animals_Horses_1", "R13-33-Horse Breath and Snort.wav", "994f2b1e57fc3c94abdbc71b1e81b6cde268dd8c3276c2c5df1c1af86a781a38"),
    ("Red_Library_Animals_Horses_2", "R13-41-Horse Pawing and Rustling.wav", "5731e6e72c319c2cc8ae18da5b046585248c51d96bc4211a9dcf7ef198ace1cd"),
    ("Red_Library_Animals_Horses_2", "R13-48-Horse Slow Approach and Loud Snort.wav", "e5793c080dd410c0f365eb0fcf5455aa54dd4b4410727532cd833a80719a38af"),
    ("GOLD_TAPE_38_Horses", "G38-07-Horse Whinnies.wav", "19b4aac73f7a1b89c8e5c5ee23e352504c1ad2381c2062ef089f1e8c7854fd96"),
    ("GOLD_TAPE_38_Horses", "G38-08-Horses Snorting.wav", "ec1bc7c1c7e7345520046fa08ed4a00ad1bbc3c12bea35433b64d7cc7b5ac4ba"),
    ("GOLD_TAPE_38_Horses", "G38-11-Frightened Horse Vocals.wav", "7f81fa411767674a2893060879f7b10061477221bb076c851149d268d3a27ec5"),
    ("GOLD_TAPE_38_Horses", "G38-12-Horse Whinnies.wav", "8ea8cbf78d869213e90aeaf4802d02442e4af51210653ce985dea11f787d8d6a"),
    ("GOLD_TAPE_38_Horses", "G38-15-Perfect Horse Whinny.wav", "f65667333d2db904d95453b1d0538d318798b7478b89aefb78b823381090c730"),
    ("GOLD_TAPE_38_Horses", "G38-16-Four Horse Snorts.wav", "9fb5fb3307722dba27e458360acef87452170e3ba954e9a11c6f7cfcc31f6695"),
    ("GOLD_TAPE_38_Horses", "G38-17-Many Horse Whinnies.wav", "f2192eb6ed440af791dc79cdaca848597f589a486b4a5aa3b8e7a38ee90ed064"),
    ("GOLD_TAPE_38_Horses", "G38-18-Agitated Horse Whinnies.wav", "af51076fa5aa98b8ff725efb95c2357da0093234f9885cc5a69f597255f4b706"),
]


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    out = os.path.abspath(sys.argv[1])
    if os.path.exists(out) and os.listdir(out):
        print("refusing to write into a folder that is not empty:", out)
        return 2
    os.makedirs(out, exist_ok=True)
    manifest = []
    for item, name, sha in FILES:
        url = "https://archive.org/download/%s/%s" % (item, urllib.parse.quote(name))
        request = urllib.request.Request(url, headers={"User-Agent": "asset-fetch/1.0"})
        data = urllib.request.urlopen(request, timeout=180).read()
        digest = hashlib.sha256(data).hexdigest()
        if digest != sha or data[:4] != b"RIFF" or data[8:12] != b"WAVE":
            print("REFUSED (hash or format differs):", name, digest)
            return 1
        file = item + "__" + name.replace(" ", "_")
        with open(os.path.join(out, file), "wb") as handle:
            handle.write(data)
        manifest.append({"item": item, "name": name, "file": file, "sha256": digest, "bytes": len(data),
                         "page": "https://archive.org/details/" + item, "url": url})
        print(name, len(data))
        time.sleep(1.5)
    with open(os.path.join(out, "manifest.json"), "w", encoding="utf8") as handle:
        json.dump(manifest, handle, indent=1)
    return 0


if __name__ == "__main__":
    sys.exit(main())
