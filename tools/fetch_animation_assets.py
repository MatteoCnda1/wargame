#!/usr/bin/env python3
"""Download the raw CC0 animation sources (kept outside Git) and put them where the pipeline expects them.

Usage: python3 -I tools/fetch_animation_assets.py <raw_dir>

Use scratchpad/raw_assets for <raw_dir> (ignored by Git, with an empty .gdignore).

Sources: Quaternius Universal Animation Library 1 and 2 (CC0), mirrored on OpenGameArt.
  1. Downloads the two archives (skipped when already there) and checks their SHA-256: a mirror
     that changes the files is refused instead of silently changing the animations.
  2. Extracts them once (path traversal and links are refused).
  3. Copies the glTF files the project needs, after checking their SHA-256 as well:
       assets/animations/source/ual1.glb               (not in Git: .gitignore, rebuilt by this script)
       assets/animations/source/ual2.glb               (not in Git)
       assets/models/characters/mannequin/mannequin.glb (in Git LFS: the mannequin of library 2)
Then continue with the Godot steps of docs/ASSET_PIPELINE.md section 4
(import, tools/setup_mannequin_import.gd, import, tools/build_animation_library.gd).
"""
import hashlib
import os
import shutil
import sys
import zipfile
from urllib.request import Request, urlopen

USER_AGENT = {"User-Agent": "asset-fetch/1.0"}
PROJECT_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))

# name -> (url, SHA-256 of the archive, [(path of the glb inside the archive, SHA-256 of the glb, project destinations)])
SOURCES = {
    "ual1": (
        "https://opengameart.org/sites/default/files/universal_animation_librarystandard.zip",
        "18ff1a7215f4852b320203e8aaf02a1578b5c8eef9027fbaedfcedc7b85a3ac2",
        [(
            "Animation Library[Standard]/Godot/AnimationLibrary_Godot_Standard.glb",
            "1b7bf67866360665426bb99e4c71bd619f19b408453c24e30f0c3071601eee5c",
            ["assets/animations/source/ual1.glb"],
        )],
    ),
    "ual2": (
        "https://opengameart.org/sites/default/files/universal_animation_library_2standard.zip",
        "ec0e40d6d78fe9aaad59e322f40865a8675c22f0745e291622e54520391a9217",
        [(
            "Universal Animation Library 2 [Standard]/Unreal-Godot/UAL2_Standard.glb",
            "0815dd05531cae9bc313fc9c0ba81330bc72f8e19ec45f73738e74ddc5796a43",
            ["assets/animations/source/ual2.glb", "assets/models/characters/mannequin/mannequin.glb"],
        )],
    ),
}


def sha256(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while chunk := handle.read(1 << 20):
            digest.update(chunk)
    return digest.hexdigest()


def check(path: str, expected: str) -> None:
    actual = sha256(path)
    if actual != expected:
        raise RuntimeError(f"SHA-256 mismatch for {path}\n  expected {expected}\n  got      {actual}")


def download(url: str, dest: str, expected: str) -> None:
    if os.path.exists(dest) and os.path.getsize(dest) > 0:
        check(dest, expected)
        return
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    with urlopen(Request(url, headers=USER_AGENT), timeout=120) as response, open(dest + ".part", "wb") as out:
        while chunk := response.read(1 << 20):
            out.write(chunk)
    check(dest + ".part", expected)
    os.replace(dest + ".part", dest)


def extract(path: str, target: str) -> None:
    if os.path.isdir(target):
        return
    with zipfile.ZipFile(path) as archive:
        for info in archive.infolist():
            name = info.filename
            # Refuse absolute paths, parent traversal and symbolic links from the archive.
            if name.startswith("/") or ".." in name.split("/") or (info.external_attr >> 16) & 0o170000 == 0o120000:
                raise RuntimeError(f"unsafe path in {path}: {name}")
        archive.extractall(target)


def install(source: str, expected: str, destination: str) -> None:
    check(source, expected)
    dest = os.path.join(PROJECT_DIR, destination)
    if os.path.exists(dest) and sha256(dest) == expected:
        return
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    shutil.copyfile(source, dest)
    print(f"  copied {destination}")


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    raw = os.path.abspath(sys.argv[1])
    os.makedirs(raw, exist_ok=True)
    open(os.path.join(raw, ".gdignore"), "a").close()
    for name, (url, archive_hash, files) in SOURCES.items():
        archive = f"{raw}/animations/{name}.zip"
        download(url, archive, archive_hash)
        extract(archive, f"{raw}/animations/{name}")
        print(f"{name}: {archive}")
        for inner, file_hash, destinations in files:
            for destination in destinations:
                install(f"{raw}/animations/{name}/{inner}", file_hash, destination)
    return 0


if __name__ == "__main__":
    sys.exit(main())
