#!/usr/bin/env python3
"""Download the raw CC0 audio sources of the provisional combat sounds (kept outside the repo).

Usage: python3 -I tools/fetch_audio_assets.py <raw_dir>

Use scratchpad/raw_assets for <raw_dir> (ignored by Git, see docs/ASSET_PIPELINE.md 6).
Everything lands in <raw_dir>/audio/<source id>/ ; the archives stay in <raw_dir>/audio/_archives/.
Each download is checked against its SHA-256: a mismatch stops the script, because the source
changed and its licence must be read again before anything is kept.

Every source is CC0 or CC-BY (or NC, marked as such in the registry) and has a line in assets/LICENSES.md.
Continue with tools/prepare_audio_assets.py (needs ffmpeg, numpy, scipy, and 7z for .7z archives).

Requests carry the generic User-Agent "asset-fetch/1.0" and no personal data.
"""
import hashlib
import http.cookiejar
import json
import os
import shutil
import subprocess
import sys
import urllib.request
import zipfile

USER_AGENT = "asset-fetch/1.0"
OGA = "https://opengameart.org/sites/default/files/"

# id -> source. `kind`: kenney (signed link behind a session cookie), zip, 7z, file.
SOURCES: dict[str, dict] = {
    "kenney_impact_sounds": {
        "kind": "kenney", "slug": "impact-sounds",
        "page": "https://kenney.nl/assets/impact-sounds",
        "sha256": "029d734af1582474edf3a694d1b0cebc97c1c152f2f39fa34d4c2bafc5de77f8",
    },
    "kenney_rpg_audio": {
        "kind": "kenney", "slug": "rpg-audio",
        "page": "https://kenney.nl/assets/rpg-audio",
        "sha256": "6dbeaf8544da958d8f2adcb4a4a4b76c1ade34a05f8ab9edccd327da7375f38b",
    },
    "oga_swishes": {
        "kind": "zip", "url": OGA + "swishes.zip",
        "page": "https://opengameart.org/content/swishes-sound-pack",
        "sha256": "7980215241b739a787dcf26f660ce510bb237900968789395a86911619795693",
    },
    "oga_rpg_sound_pack": {
        "kind": "zip", "url": OGA + "rpg_sound_pack.zip",
        "page": "https://opengameart.org/content/rpg-sound-pack",
        "sha256": "f80754a9c04854e30c9da89d0186540ad097309d98b41387b6e83029e2601421",
    },
    "oga_sword_clashes": {
        "kind": "zip", "url": OGA + "sword_clash_-_starninjas_0.zip",
        "page": "https://opengameart.org/content/20-sword-sound-effects-attacks-and-clashes",
        "sha256": "f363c80ea1627548d336370750651b0d2d092978148ecfb3642717c2efb54b6b",
    },
    "oga_breaking_falling": {
        "kind": "zip", "url": OGA + "sfx_breaking_and_falling.zip",
        "page": "https://opengameart.org/content/75-cc0-breaking-falling-hit-sfx",
        "sha256": "e6ee04d91c5f4d30cfda1260d2c9d1faf96fda36319287215fbd07bcb1a80451",
    },
    "oga_fantozzi_footsteps": {
        "kind": "7z", "url": OGA + "Fantozzi-footsteps.7z",
        "page": "https://opengameart.org/content/fantozzis-footsteps-grasssand-stone",
        "sha256": "415d360e0911c1c1c5355ee94023b772e6f4044f59b9b580610e7dbffd1840fd",
    },
    "oga_wet_towel": {
        "kind": "7z", "url": OGA + "wet_towel_on_floor.7z",
        "page": "https://opengameart.org/content/12-wet-towel-hittingfallingpunching-floor-sounds",
        "sha256": "b688a703e36e282c2f7a7ddfe0175c68757b7413e9ed03f045230a691b658e26",
    },
    "oga_vocal_strain": {
        "kind": "7z", "url": OGA + "slightscreams.7z",
        "page": "https://opengameart.org/content/15-vocal-male-strainhurtpainjump-sounds",
        "sha256": "3220b234efed17305bef05fe82c5d2e2b38302ae02b0d188021af9b045499a1e",
    },
    "oga_male_yelling": {
        "kind": "zip", "url": OGA + "yelling%20sounds.zip",
        "page": "https://opengameart.org/content/male-gruntyelling-sounds",
        "sha256": "e9100a4e3b9dcd146993089970dc6097dcf9935fa4683b196040012bad65d67a",
    },
    "oga_death_pain_grunts": {
        "kind": "file", "url": OGA + "death%20pain%20grunts.wav", "name": "death_pain_grunts.wav",
        "page": "https://opengameart.org/content/grunts-male-death-and-pain",
        "sha256": "3f00fba827f20ff9ccea1bc07d2c21ab8d3a36e81b48a6005cf8459f02779586",
    },
    "oga_male_dead_voice": {
        "kind": "zip", "url": OGA + "enemy_dead_20150802.zip",
        "page": "https://opengameart.org/content/male-dead-voice",
        "sha256": "21b04b03041aac3da04f5819e007cd0bfaa2a5890a451b41886169bef7ffca61",
    },
    "oga_breathing_tired": {
        "kind": "file", "url": OGA + "breathing%20tired.wav", "name": "breathing_tired.wav",
        "page": "https://opengameart.org/content/breathing-tired",
        "sha256": "08d9c9e15426f0cd889b63867a3bc68bafd985e8d39fd57f805d4372b23aeeca",
    },
    "oga_jump_landing_1": {
        "kind": "file", "url": OGA + "Jump%201.wav", "name": "jump_landing_1.wav",
        "page": "https://opengameart.org/content/jump-landing",
        "sha256": "19a56499a8b46bdea815eb9aa7554e7aa5f4d3cd1f7f49f403c327d77fecc6c4",
    },
    "oga_jump_landing_2": {
        "kind": "file", "url": OGA + "Jump%202.wav", "name": "jump_landing_2.wav",
        "page": "https://opengameart.org/content/jump-landing",
        "sha256": "e7de86bd7f37918832849c1d4e8cff5e1db447e9e89949b0d9031cae67d6272f",
    },
    "oga_jump_landing_3": {
        "kind": "file", "url": OGA + "Jump%203.wav", "name": "jump_landing_3.wav",
        "page": "https://opengameart.org/content/jump-landing",
        "sha256": "ad900417a3c91c030acf369f60dfb9a8ea50830f66e23b9bed627f7658b08d5d",
    },
    # --- Ambience of the maps (lot `ambience`, docs/ASSET_PIPELINE.md 6.2). All CC0, checked page by page on 16/12/2026. ---
    "oga_park_birds": {
        "kind": "file", "url": OGA + "park_ambience_birds.wav", "name": "park_ambience_birds.wav",
        "page": "https://opengameart.org/content/park-ambiences",
        "sha256": "dc1a5ac34b89cab7f8f261b53a23da7c1c5e3cc895aae4cb6fb4a1a04001b2af",
    },
    "oga_park_river": {
        "kind": "file", "url": OGA + "park_ambience_river.wav", "name": "park_ambience_river.wav",
        "page": "https://opengameart.org/content/park-ambiences",
        "sha256": "da0c0c9b1249a83a1611cc116d5737b0864a8db9f45f1ae8dcc079d0f7c0bbbf",
    },
    "oga_park_wind": {
        "kind": "file", "url": OGA + "park_ambience_wind.wav", "name": "park_ambience_wind.wav",
        "page": "https://opengameart.org/content/park-ambiences",
        "sha256": "5c381856745b4706e7eba55eb9271a61a530e90c05df8126adb2db89ecfa6c5a",
    },
    "oga_storm_arwen": {
        "kind": "file", "url": OGA + "storm_arwen_2022.flac", "name": "storm_arwen_2022.flac",
        "page": "https://opengameart.org/content/storm-arwen-2022",
        "sha256": "ca24175b6ee7e180d64f393988d07c7d48e89714072cd1ffde6af768bbbab1df",
    },
    "oga_wind_synth": {
        "kind": "file", "url": OGA + "wind1.wav", "name": "wind1.wav",
        "page": "https://opengameart.org/content/wind1",
        "sha256": "a2856f794fbf77e05f8241dc4adeade7f62fa21c3c9dc49f7725b6c6218060c3",
    },
    "oga_ambient_birds": {
        "kind": "file", "url": OGA + "birds-isaiah658_0.ogg", "name": "birds-isaiah658_0.ogg",
        "page": "https://opengameart.org/content/ambient-bird-sounds",
        "sha256": "359e4e3f9da9d75aac64cede511c7e3ef8b461f9d9f8c230f8f80e44c4b3e35f",
    },
    "oga_crows": {
        "kind": "file", "url": OGA + "Crows.ogg", "name": "Crows.ogg",
        "page": "https://opengameart.org/content/crows-singing",
        "sha256": "c2ac86edfe858402a5440488ad8bfa17921e2f4831b58facb544a928f20c3cad",
    },
    "oga_crow_caw": {
        "kind": "file", "url": OGA + "crow_caw.wav", "name": "crow_caw.wav",
        "page": "https://opengameart.org/content/crow-caw",
        "sha256": "bba22883209b435905471d057160f1badae59b89a62e9a8b3199d7e327b17339",
    },
    "oga_birds_crickets": {
        "kind": "zip", "url": OGA + "birdsCrickets.zip",
        "page": "https://opengameart.org/content/birdcricketfrog-and-mosquito-sounds",
        "sha256": "9f815b60c16f9ef8052d4c6f5bd86c4f0ce56541b05400347f7032cd06947523",
    },
}


def sha256_of(path: str) -> str:
    digest = hashlib.sha256()
    with open(path, "rb") as handle:
        while chunk := handle.read(1 << 20):
            digest.update(chunk)
    return digest.hexdigest()


def download(url: str, dest: str, opener: urllib.request.OpenerDirector | None = None) -> None:
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    opener = opener or urllib.request.build_opener()
    with opener.open(request, timeout=300) as response, open(dest + ".part", "wb") as out:
        while chunk := response.read(1 << 20):
            out.write(chunk)
    os.replace(dest + ".part", dest)


def kenney_url(slug: str, page: str) -> tuple[str, urllib.request.OpenerDirector]:
    """kenney.nl hands out a short-lived signed link after the page was visited (session cookie)."""
    jar = http.cookiejar.CookieJar()
    opener = urllib.request.build_opener(urllib.request.HTTPCookieProcessor(jar))
    opener.open(urllib.request.Request(page, headers={"User-Agent": USER_AGENT}), timeout=60).read()
    ident = ("assets/" + slug).encode().hex()
    request = urllib.request.Request("https://kenney.nl/download-link/" + ident,
            headers={"User-Agent": USER_AGENT, "Referer": page})
    with opener.open(request, timeout=60) as response:
        return json.load(response)["url"], opener


def extract(kind: str, archive: str, dest: str) -> None:
    if os.path.isdir(dest):
        shutil.rmtree(dest)
    os.makedirs(dest)
    if kind in ("zip", "kenney"):
        with zipfile.ZipFile(archive) as zf:
            zf.extractall(dest)
    elif kind == "7z":
        if shutil.which("7z") is None:
            sys.exit("7z is needed to unpack " + archive)
        subprocess.run(["7z", "x", "-y", "-o" + dest, archive], check=True, stdout=subprocess.DEVNULL)
    else:
        shutil.copy(archive, dest)


def main() -> int:
    if len(sys.argv) != 2:
        print(__doc__)
        return 2
    audio = os.path.join(os.path.abspath(sys.argv[1]), "audio")
    archives = os.path.join(audio, "_archives")
    os.makedirs(archives, exist_ok=True)
    for source_id, source in SOURCES.items():
        kind = source["kind"]
        suffix = {"zip": ".zip", "kenney": ".zip", "7z": ".7z"}.get(kind, "")
        name = source.get("name", source_id + suffix)
        archive = os.path.join(archives, name)
        if not (os.path.exists(archive) and sha256_of(archive) == source["sha256"]):
            print("download", source_id)
            if kind == "kenney":
                url, opener = kenney_url(source["slug"], source["page"])
                download(url, archive, opener)
            else:
                download(source["url"], archive)
        digest = sha256_of(archive)
        if digest != source["sha256"]:
            print(f"SHA-256 mismatch for {source_id}: got {digest}, expected {source['sha256']}. "
                    f"The source changed: read its licence again ({source['page']}) before updating the hash.")
            return 1
        dest = os.path.join(audio, source_id)
        if not os.path.isdir(dest):
            extract(kind, archive, dest)
    print("audio sources ready in", audio)
    return 0


if __name__ == "__main__":
    sys.exit(main())
