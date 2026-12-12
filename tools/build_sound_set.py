#!/usr/bin/env python3
"""Updates game/data/audio/infantry_sounds.tres (a UnitSoundSet) from the files in assets/audio/.

Usage (from the project folder):  python3 -I tools/build_sound_set.py
Then: godot --headless --path . --import

Each role groups the files whose name starts with a given prefix. This script owns the LISTS OF FILES
and nothing else: when the .tres already exists, every setting in it is kept as it is (the volume,
range, priority, size and pitch spread of each role, and every other property of the set), so a mix
tuned by ear in the editor survives a rebuild. The tables below only give the starting values of a
role that is not in the .tres yet (the first build, or a new prefix): to change an existing role,
edit the .tres (or the resource in the editor).
"""
import re
import glob
import os

AUDIO = "assets/audio"
OUT = "game/data/audio/infantry_sounds.tres"
IMPACT, VOICE, FOOTSTEP, FOLEY = 0, 1, 2, 3

# field -> (file prefix, category, volume_db, max_distance, priority, random_pitch, random_volume_db, unit_size)
SIMPLE: dict[str, tuple] = {
    "step_grass": ("step/grass_", FOOTSTEP, -9.0, 28.0, 30.0, 1.10, 2.0, 5.0),
    "step_earth": ("step/earth_", FOOTSTEP, -9.0, 28.0, 30.0, 1.10, 2.0, 5.0),
    "step_stone": ("step/stone_", FOOTSTEP, -8.0, 30.0, 30.0, 1.10, 2.0, 5.0),
    "rustle_cloth": ("foley/rustle_cloth_", FOLEY, -14.0, 14.0, 15.0, 1.10, 2.0, 4.0),
    "rustle_mail": ("foley/rustle_mail_", FOLEY, -12.0, 16.0, 15.0, 1.10, 2.0, 4.0),
    "rustle_plate": ("foley/rustle_plate_", FOLEY, -12.0, 18.0, 15.0, 1.10, 2.0, 4.0),
    "swing_light": ("swing/light_", FOLEY, -9.0, 30.0, 40.0, 1.08, 2.0, 6.0),
    "swing_heavy": ("swing/heavy_", FOLEY, -6.0, 36.0, 45.0, 1.08, 2.0, 7.0),
    "kill": ("impact/kill_", IMPACT, -3.0, 55.0, 85.0, 1.06, 1.5, 10.0),
    "block_wood": ("impact/block_wood_", IMPACT, -2.0, 55.0, 75.0, 1.08, 2.0, 10.0),
    "block_metal": ("impact/block_metal_", IMPACT, -3.0, 65.0, 78.0, 1.08, 2.0, 12.0),
    "block_break": ("impact/block_break_", IMPACT, -1.0, 60.0, 80.0, 1.05, 1.5, 10.0),
    "land": ("body/land_0", FOLEY, -8.0, 28.0, 35.0, 1.08, 2.0, 6.0),
    "land_hard": ("body/land_hard_", FOLEY, -4.0, 34.0, 38.0, 1.06, 1.5, 7.0),
    "effort_light": ("voice/effort_light_", VOICE, -9.0, 32.0, 45.0, 1.06, 2.0, 6.0),
    "effort_heavy": ("voice/effort_heavy_", VOICE, -5.0, 40.0, 50.0, 1.05, 2.0, 8.0),
    "jump_voice": ("voice/jump_", VOICE, -9.0, 30.0, 40.0, 1.06, 2.0, 6.0),
    "pain": ("voice/pain_", VOICE, -3.0, 48.0, 65.0, 1.07, 2.0, 8.0),
    "death": ("voice/death_", VOICE, 0.0, 65.0, 90.0, 1.06, 2.0, 10.0),
    "breath": ("voice/breath_", VOICE, -9.0, 20.0, 25.0, 1.05, 2.0, 4.0),
}
MATERIALS = ["flesh", "cloth", "mail", "plate"]
DAMAGE = ["slash", "blunt", "pierce"]
IMPACT_ROLE = (IMPACT, -1.0, 60.0, 80.0, 1.07, 2.0, 10.0)
FALL_ROLE = (FOLEY, -3.0, 38.0, 55.0, 1.06, 1.5, 8.0)

# Role fields written by this script (the rest of the set is copied from the existing .tres).
OWNED_FIELDS = {"impacts", "fall"}
# Properties that no longer exist on UnitSoundSet (the materials now live on ArmorData and ShieldData).
OBSOLETE_FIELDS = {"armor_materials", "shield_materials"}


def split_blocks(text: str) -> list[tuple[str, list[str]]]:
    """Splits a .tres into [(header line, body lines)], header being a [section ...] line."""
    blocks: list[tuple[str, list[str]]] = []
    for line in text.splitlines():
        if line.startswith("["):
            blocks.append((line, []))
        elif blocks:
            blocks[-1][1].append(line)
    return blocks


def read_existing(path: str) -> tuple[list[dict], list[str]]:
    """Roles of the existing .tres as [{files, role: {key: value}, randomizer: {key: value}}], and the
    `[resource]` lines that are not role lists (copied verbatim, multi-line values included)."""
    if not os.path.exists(path):
        return [], []
    with open(path) as handle:
        blocks = split_blocks(handle.read())
    ext = {m.group(2): m.group(1) for line, _ in blocks if (m := re.match(r'\[ext_resource type="AudioStream" path="res://([^"]+)" id="([^"]+)"', line))}
    subs = {}
    for header, body in blocks:
        m = re.match(r'\[sub_resource type="([^"]+)" id="([^"]+)"\]', header)
        if m:
            subs[m.group(2)] = (m.group(1), {k.strip(): v.strip() for k, _, v in (l.partition("=") for l in body if "=" in l)})
    roles = []
    for _, (kind, props) in subs.items():
        if kind != "Resource" or "stream" not in props:
            continue
        rand_id = re.search(r'"([^"]+)"', props["stream"]).group(1)
        rand = subs[rand_id][1]
        files = [ext[re.search(r'"([^"]+)"', v).group(1)] for k, v in rand.items() if re.fullmatch(r"stream_\d+/stream", k)]
        roles.append({"files": files, "role": {k: v for k, v in props.items() if k not in ("script", "stream")},
                      "randomizer": {k: v for k, v in rand.items() if k in ("random_pitch", "random_volume_offset_db", "playback_mode")}})
    kept: list[str] = []
    resource = next((body for header, body in blocks if header == "[resource]"), [])
    skip = False
    depth = 0
    for line in resource:
        if depth > 0:
            depth += line.count("{") + line.count("[") - line.count("}") - line.count("]")
            if not skip:
                kept.append(line)
            continue
        key = line.split("=")[0].strip()
        if not line.strip() or key == "script":
            continue
        skip = key in OWNED_FIELDS or key in SIMPLE or key in OBSOLETE_FIELDS
        depth = max(0, line.count("{") - line.count("}"))
        if not skip:
            kept.append(line)
    return roles, kept


class Writer:
    def __init__(self, existing: list[dict]) -> None:
        self.existing = existing
        self.ext: list[str] = []
        self.sub: list[str] = []
        self._ids: dict[str, str] = {}
        self._count = 0
        self._taken: set[int] = set()

    def stream_id(self, path: str) -> str:
        if path not in self._ids:
            ident = f"s{len(self._ids):03d}"
            self._ids[path] = ident
            self.ext.append(f'[ext_resource type="AudioStream" path="res://{path}" id="{ident}"]')
        return self._ids[path]

    def role(self, prefix: str, spec: tuple) -> str:
        category, volume, max_distance, priority, pitch, rand_volume, unit_size = spec
        files = sorted(glob.glob(f"{AUDIO}/{prefix}*.wav"))
        if not files:
            raise SystemExit(f"no file for prefix {prefix}")
        self._count += 1
        rand_id, role_id = f"rnd{self._count:03d}", f"role{self._count:03d}"
        # Settings of the role already in the .tres (found by its files), else the starting values.
        # (two roles may share a prefix, e.g. cloth falls like flesh: they are taken in order.)
        old = [e for e in self.existing if id(e) not in self._taken and e["files"] and all(f.startswith(f"{AUDIO}/{prefix}") for f in e["files"])][:1]
        self._taken.update(id(e) for e in old)
        role_settings = old[0]["role"] if old else {"category": category, "volume_db": volume, "max_distance": max_distance,
                                                    "priority": priority, "unit_size": unit_size}
        rand_settings = old[0]["randomizer"] if old else {"playback_mode": 1, "random_pitch": pitch, "random_volume_offset_db": rand_volume}
        lines = [f'[sub_resource type="AudioStreamRandomizer" id="{rand_id}"]']
        lines += [f"{k} = {v}" for k, v in rand_settings.items()]
        lines += [f"streams_count = {len(files)}"]
        for i, file in enumerate(files):
            lines += [f'stream_{i}/stream = ExtResource("{self.stream_id(file)}")', f"stream_{i}/weight = 1.0"]
        self.sub.append("\n".join(lines) + "\n")
        self.sub.append("\n".join([f'[sub_resource type="Resource" id="{role_id}"]', 'script = ExtResource("role_script")',
                f'stream = SubResource("{rand_id}")'] + [f"{k} = {v}" for k, v in role_settings.items()]) + "\n")
        return role_id


def main() -> None:
    existing, kept = read_existing(OUT)
    w = Writer(existing)
    fields: dict[str, str] = {}
    for field, (prefix, *spec) in SIMPLE.items():
        fields[field] = f'SubResource("{w.role(prefix, tuple(spec))}")'
    impacts = []
    for material in MATERIALS:
        for damage in DAMAGE:
            impacts.append(f'SubResource("{w.role(f"impact/{material}_{damage}_", IMPACT_ROLE)}")')
    falls = []
    for material in ["flesh", "flesh", "mail", "plate"]:  # cloth falls like flesh
        falls.append(f'SubResource("{w.role(f"body/fall_{material}_", FALL_ROLE)}")')
    out = ['[gd_resource type="Resource" script_class="UnitSoundSet" format=3]', "",
           '[ext_resource type="Script" path="res://game/audio/sound_role.gd" id="role_script"]',
           '[ext_resource type="Script" path="res://game/audio/unit_sound_set.gd" id="set_script"]']
    # Build the body first: stream ids are allocated while roles are written.
    body = ["[resource]", 'script = ExtResource("set_script")']
    for field, value in fields.items():
        body.append(f"{field} = {value}")
    body.extend(kept)
    body.append('impacts = Array[ExtResource("role_script")]([' + ", ".join(impacts) + "])")
    body.append('fall = Array[ExtResource("role_script")]([' + ", ".join(falls) + "])")
    text = "\n".join(out + w.ext) + "\n\n" + "\n".join(w.sub) + "\n" + "\n".join(body) + "\n"
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", newline="\n") as handle:
        handle.write(text)
    print(f"{OUT}: {len(w.ext)} streams, {len(fields) + len(impacts) + len(falls)} roles")


if __name__ == "__main__":
    main()
