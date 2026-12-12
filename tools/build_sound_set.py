#!/usr/bin/env python3
"""Writes game/data/audio/infantry_sounds.tres (a UnitSoundSet) from the files in assets/audio/.

Usage (from the project folder):  python3 -I tools/build_sound_set.py
Then: godot --headless --path . --import

Each role groups the files whose name starts with a given prefix. Levels, ranges and priorities
are the balance of the sound mix: edit them here (or in the .tres) and rebuild.
"""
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

ARMOR_MATERIALS = {
    "res://game/data/combat/gambeson.tres": 1,
    "res://game/data/combat/mail.tres": 2,
    "res://game/data/combat/plate_partial.tres": 3,
    "res://game/data/combat/plate_full.tres": 3,
}
SHIELD_MATERIALS = {"res://game/data/combat/round_shield.tres": 0}


class Writer:
    def __init__(self) -> None:
        self.ext: list[str] = []
        self.sub: list[str] = []
        self._ids: dict[str, str] = {}
        self._count = 0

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
        lines = [f'[sub_resource type="AudioStreamRandomizer" id="{rand_id}"]',
                 "playback_mode = 1", f"random_pitch = {pitch}", f"random_volume_offset_db = {rand_volume}",
                 f"streams_count = {len(files)}"]
        for i, file in enumerate(files):
            lines += [f'stream_{i}/stream = ExtResource("{self.stream_id(file)}")', f"stream_{i}/weight = 1.0"]
        self.sub.append("\n".join(lines) + "\n")
        self.sub.append("\n".join([f'[sub_resource type="Resource" id="{role_id}"]', 'script = ExtResource("role_script")',
                f'stream = SubResource("{rand_id}")', f"category = {category}", f"volume_db = {volume}",
                f"max_distance = {max_distance}", f"priority = {priority}", f"unit_size = {unit_size}"]) + "\n")
        return role_id


def main() -> None:
    w = Writer()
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
    body.append('impacts = Array[ExtResource("role_script")]([' + ", ".join(impacts) + "])")
    body.append('fall = Array[ExtResource("role_script")]([' + ", ".join(falls) + "])")
    body.append("armor_materials = {\n" + ",\n".join(f'"{k}": {v}' for k, v in ARMOR_MATERIALS.items()) + "\n}")
    body.append("shield_materials = {\n" + ",\n".join(f'"{k}": {v}' for k, v in SHIELD_MATERIALS.items()) + "\n}")
    text = "\n".join(out + w.ext) + "\n\n" + "\n".join(w.sub) + "\n" + "\n".join(body) + "\n"
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", newline="\n") as handle:
        handle.write(text)
    print(f"{OUT}: {len(w.ext)} streams, {len(fields) + len(impacts) + len(falls)} roles")


if __name__ == "__main__":
    main()
