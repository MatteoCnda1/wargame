#!/usr/bin/env python3
"""Writes game/data/audio/horse_sounds.tres (the HorseSoundSet) from the files of assets/ambience/horses/.

Usage (from the project folder):  python3 -I tools/build_horse_set.py     then: godot --headless --path . --import
Like tools/build_sound_set.py it owns the lists of files and nothing else: the level, range, priority, size and pitch spread
of a role already in the .tres are kept (they are tuned by ear), and take the values of the table below only for a new role.
"""
import os
import re

OUT = "game/data/audio/horse_sounds.tres"
ROOT = "assets/ambience/horses"
IMPACT, VOICE, FOOTSTEP, FOLEY = 0, 1, 2, 3
# kind -> category, volume_db, max_distance, priority, unit_size, random_pitch, random_volume_db
KINDS = {
    "snort": (FOLEY, -6.0, 70.0, 14.0, 5.0, 1.06, 2.0),
    "nicker": (VOICE, -8.0, 120.0, 12.0, 7.0, 1.05, 2.0),
    "neigh": (VOICE, -3.0, 230.0, 28.0, 12.0, 1.05, 2.0),
    "paw": (FOLEY, -8.0, 60.0, 12.0, 5.0, 1.06, 2.0),
    "stamp": (FOLEY, -5.0, 80.0, 16.0, 6.0, 1.06, 2.0),
    "tack": (FOLEY, -12.0, 45.0, 10.0, 4.0, 1.05, 2.0),
}
FIELDS = ("volume_db", "max_distance", "priority", "unit_size")


def previous() -> dict[str, float]:
    if not os.path.exists(OUT):
        return {}
    text = open(OUT, encoding="utf8").read()
    values: dict[str, float] = {}
    for block in re.split(r"\n(?=\[sub_resource)", text):
        ident = re.search(r'id="role_(\w+)"', block)
        if ident:
            for field in FIELDS:
                m = re.search(rf"^{field} = (-?[\d.]+)", block, re.M)
                if m:
                    values[f"{ident.group(1)}.{field}"] = float(m.group(1))
        ident = re.search(r'id="rnd_(\w+)"', block)
        if ident:
            for field in ("random_pitch", "random_volume_offset_db"):
                m = re.search(rf"^{field} = (-?[\d.]+)", block, re.M)
                if m:
                    values[f"{ident.group(1)}.{field}"] = float(m.group(1))
    return values


def main() -> int:
    old = previous()
    ext: list[tuple[str, str]] = []
    blocks: list[str] = []
    for kind, (category, volume, reach, priority, size, pitch, jitter) in KINDS.items():
        files = sorted(f for f in os.listdir(ROOT) if f.startswith(kind + "_") and f.endswith(".wav"))
        if not files:
            continue
        refs = []
        for f in files:
            ident = f"s_{kind}_{len(refs):02d}"
            ext.append((ident, f"res://{ROOT}/{f}"))
            refs.append(ident)
        streams = "\n".join(f'stream_{i}/stream = ExtResource("{r}")\nstream_{i}/weight = 1.0' for i, r in enumerate(refs))
        blocks.append(f'[sub_resource type="AudioStreamRandomizer" id="rnd_{kind}"]\nplayback_mode = 1\n'
                      f'random_pitch = {old.get(f"{kind}.random_pitch", pitch)}\nrandom_volume_offset_db = {old.get(f"{kind}.random_volume_offset_db", jitter)}\n'
                      f'streams_count = {len(refs)}\n{streams}\n')
        blocks.append(f'[sub_resource type="Resource" id="role_{kind}"]\nscript = ExtResource("role_script")\nstream = SubResource("rnd_{kind}")\n'
                      f'category = {category}\nvolume_db = {old.get(f"{kind}.volume_db", volume)}\nmax_distance = {old.get(f"{kind}.max_distance", reach)}\n'
                      f'priority = {old.get(f"{kind}.priority", priority)}\nunit_size = {old.get(f"{kind}.unit_size", size)}\n')
    header = ['[gd_resource type="Resource" script_class="HorseSoundSet" format=3]', "",
              '[ext_resource type="Script" path="res://game/audio/sound_role.gd" id="role_script"]',
              '[ext_resource type="Script" path="res://game/audio/horse_sound_set.gd" id="set_script"]']
    header += [f'[ext_resource type="AudioStream" path="{path}" id="{ident}"]' for ident, path in ext]
    body = "\n".join(header) + "\n\n" + "\n".join(blocks) + '\n[resource]\nscript = ExtResource("set_script")\n'
    for kind in KINDS:
        body += f'{kind} = SubResource("role_{kind}")\n'
    with open(OUT, "w", encoding="utf8") as handle:
        handle.write(body)
    print("wrote", OUT, f"({len(ext)} clips)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
