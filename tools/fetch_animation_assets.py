#!/usr/bin/env python3
"""Download the raw CC0 character/animation sources (kept outside the repo).

Usage: python3 -I tools/fetch_animation_assets.py <raw_dir>

Use scratchpad/raw_assets for <raw_dir> (ignored by Git, with an empty .gdignore).
Sources: Quaternius Universal Animation Library 1 and 2 (CC0), mirrored on
OpenGameArt. Downloads are skipped when the file already exists, and archives
are extracted once. Continues with tools/prepare_mannequin.py.
"""
import os
import sys
import urllib.request
import zipfile

USER_AGENT = {"User-Agent": "asset-fetch/1.0"}

SOURCES = {
    "ual1": "https://opengameart.org/sites/default/files/universal_animation_librarystandard.zip",
    "ual2": "https://opengameart.org/sites/default/files/universal_animation_library_2standard.zip",
}


def download(url: str, dest: str) -> None:
    if os.path.exists(dest) and os.path.getsize(dest) > 0:
        return
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    request = urllib.request.Request(url, headers=USER_AGENT)
    with urllib.request.urlopen(request, timeout=120) as response, open(dest + ".part", "wb") as out:
        while chunk := response.read(1 << 20):
            out.write(chunk)
    os.replace(dest + ".part", dest)


def extract(path: str, target: str) -> None:
    if os.path.isdir(target):
        return
    with zipfile.ZipFile(path) as archive:
        for member in archive.namelist():
            # Refuse absolute paths and parent traversal from the archive.
            if member.startswith("/") or ".." in member.split("/"):
                raise RuntimeError(f"unsafe path in {path}: {member}")
        archive.extractall(target)


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    raw = os.path.abspath(sys.argv[1])
    os.makedirs(raw, exist_ok=True)
    open(os.path.join(raw, ".gdignore"), "a").close()
    for name, url in SOURCES.items():
        dest = f"{raw}/animations/{name}.zip"
        download(url, dest)
        extract(dest, f"{raw}/animations/{name}")
        print(f"{name}: {dest}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
