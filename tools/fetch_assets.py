#!/usr/bin/env python3
"""Download the raw CC0 sources used by the project (kept outside the repo).

Usage: python3 -I tools/fetch_assets.py <raw_dir>

Use scratchpad/raw_assets for <raw_dir>: it sits in the project folder but is
ignored by Git, and gets an empty .gdignore so that Godot does not import it.

Every source listed here must also have a line in assets/LICENSES.md once a
derived file is committed. Downloads are skipped when the file already exists.
Low vegetation continues with tools/prepare_vegetation_assets.py, then
tools/extract_low_vegetation.gd (command order in its header).
"""
import concurrent.futures as cf
import json
import os
import sys
import urllib.request
import zipfile

USER_AGENT = {"User-Agent": "asset-fetch/1.0"}

# Poly Haven texture sets (CC0): asset id -> resolution.
POLYHAVEN_TEXTURES = {
    "rock_face_04": "2k",
    "muddy_tracks": "2k",
    "brown_mud_02": "2k",
    "river_small_rocks": "2k",
    "forrest_ground_01": "2k",
    "rocky_trail": "2k",
    "rocky_terrain_02": "2k",
    "aerial_rocks_02": "2k",
    "jolcham_oak_bark_01": "1k",
    "knotted_pine_bark": "1k",
    "medieval_wood": "1k",
}
POLYHAVEN_MAPS = ("Diffuse", "nor_gl", "Rough", "AO", "Displacement")

# Poly Haven models (CC0), glTF at 1k textures.
POLYHAVEN_MODELS = [
    "rock_moss_set_01",
    "rock_moss_set_02",
    "rock_face_01",
    "rock_face_02",
    "rock_07",
    "rock_09",
    "fern_02",
    "shrub_02",
    "tree_stump_01",
    "dry_branches_medium_01",
    "dead_quiver_branch_01",
]

# ambientCG leaf atlases (CC0), 1K PNG.
AMBIENTCG_LEAVES = ["LeafSet016", "LeafSet019"]
# ambientCG texture sets (CC0), 2K JPG.
AMBIENTCG_TEXTURES = ["Grass004", "Ground037"]


def download(url: str, dest: str) -> str:
    if os.path.exists(dest) and os.path.getsize(dest) > 0:
        return dest
    os.makedirs(os.path.dirname(dest), exist_ok=True)
    request = urllib.request.Request(url, headers=USER_AGENT)
    with urllib.request.urlopen(request, timeout=120) as response, open(dest + ".part", "wb") as out:
        while chunk := response.read(1 << 20):
            out.write(chunk)
    os.replace(dest + ".part", dest)
    return dest


def polyhaven_files(asset: str) -> dict:
    request = urllib.request.Request(f"https://api.polyhaven.com/files/{asset}", headers=USER_AGENT)
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    raw = os.path.abspath(sys.argv[1])
    os.makedirs(raw, exist_ok=True)
    open(os.path.join(raw, ".gdignore"), "a").close()
    jobs: list[tuple[str, str]] = []
    for asset, res in POLYHAVEN_TEXTURES.items():
        files = polyhaven_files(asset)
        for kind in POLYHAVEN_MAPS:
            if kind in files and res in files[kind]:
                url = files[kind][res]["jpg"]["url"]
                jobs.append((url, f"{raw}/textures/{asset}/{asset}_{kind}_{res}.jpg"))
    for asset in POLYHAVEN_MODELS:
        gltf = polyhaven_files(asset)["gltf"]["1k"]["gltf"]
        jobs.append((gltf["url"], f"{raw}/models/{asset}/{os.path.basename(gltf['url'])}"))
        for rel, info in gltf.get("include", {}).items():
            jobs.append((info["url"], f"{raw}/models/{asset}/{rel}"))
    zips = []
    for leaf in AMBIENTCG_LEAVES:
        dest = f"{raw}/leaves/{leaf}_1K-PNG.zip"
        jobs.append((f"https://ambientcg.com/get?file={leaf}_1K-PNG.zip", dest))
        zips.append(dest)
    for tex in AMBIENTCG_TEXTURES:
        dest = f"{raw}/textures/{tex}_2K-JPG.zip"
        jobs.append((f"https://ambientcg.com/get?file={tex}_2K-JPG.zip", dest))
        zips.append(dest)
    with cf.ThreadPoolExecutor(8) as pool:
        for future in cf.as_completed([pool.submit(download, url, dest) for url, dest in jobs]):
            future.result()
    for path in zips:
        target = path[:-4]
        if not os.path.isdir(target):
            with zipfile.ZipFile(path) as archive:
                for member in archive.namelist():
                    # Refuse absolute paths and parent traversal from the archive.
                    if member.startswith("/") or ".." in member.split("/"):
                        raise RuntimeError(f"unsafe path in {path}: {member}")
                archive.extractall(target)
    print(f"{len(jobs)} files in {raw}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
