#!/usr/bin/env python3
"""Writes game/data/audio/ambience_sounds.tres (the AmbienceSoundSet) from the files of assets/ambience/.

Usage (from the project folder):  python3 -I tools/build_ambience_set.py
Then: godot --headless --path . --import

Like tools/build_sound_set.py it only rewrites what depends on the files: the lists of bird clips and the stream paths.
The level, pitch, habitat and range of every species, and the trims of the beds, are kept when the .tres already exists
(they are tuned by ear), and take the values of the tables below only for a species or a field that is new.
"""
import os
import re

OUT = "game/data/audio/ambience_sounds.tres"
ROOT = "assets/ambience"

# Starting values of the species (their files are birds/<id>_NN.wav, made by tools/prepare_bird_audio.py).
# affinity = (open ground, forest edge, deep forest, river bank); perch = calls from one perch (min, max);
# alarm: heard when the birds take off; scavenger: gathers on the dead after a fight.
def _bird(volume_db, affinity, weight, height, unit_size, max_distance, perch, alarm=False, scavenger=False, pitch=(0.97, 1.03)):
    return {"alarm": alarm, "scavenger": scavenger, "volume_db": volume_db, "pitch": pitch, "affinity": affinity, "weight": weight,
            "height": height, "unit_size": unit_size, "max_distance": max_distance, "perch": perch}


SPECIES = {
    # open ground and hedges
    "skylark": _bird(-9.0, (1.0, 0.25, 0.0, 0.10), 0.9, (25.0, 60.0), 9.0, 170.0, (1, 1)),
    "yellowhammer": _bird(-8.0, (0.50, 1.0, 0.10, 0.20), 0.8, (2.5, 6.0), 5.0, 110.0, (4, 9)),
    "grey_partridge": _bird(-7.0, (1.0, 0.30, 0.0, 0.10), 0.5, (0.3, 0.8), 5.0, 110.0, (2, 4)),
    # edge and forest
    "blackbird": _bird(-5.0, (0.20, 1.0, 0.80, 0.40), 1.3, (3.0, 10.0), 7.0, 150.0, (3, 6)),
    "robin": _bird(-9.0, (0.10, 0.80, 1.0, 0.30), 1.2, (1.0, 4.0), 5.0, 100.0, (3, 7)),
    "chaffinch": _bird(-8.0, (0.10, 1.0, 0.90, 0.20), 1.2, (5.0, 14.0), 6.0, 130.0, (4, 8)),
    "wren": _bird(-7.0, (0.05, 0.60, 1.0, 0.50), 0.9, (0.5, 2.5), 5.0, 120.0, (2, 4)),
    "great_tit": _bird(-8.0, (0.10, 1.0, 0.80, 0.20), 1.0, (4.0, 12.0), 5.0, 110.0, (4, 10)),
    "great_spotted_woodpecker": _bird(-6.0, (0.0, 0.40, 1.0, 0.10), 0.45, (3.0, 10.0), 8.0, 160.0, (1, 2)),
    "cuckoo": _bird(-3.0, (0.10, 0.70, 1.0, 0.20), 0.35, (8.0, 16.0), 12.0, 220.0, (4, 10)),
    # corvids: the take-off cries, and (carrion crow, raven) the birds that come to the dead
    "carrion_crow": _bird(-3.0, (0.70, 1.0, 0.50, 0.30), 1.0, (6.0, 14.0), 9.0, 200.0, (1, 1), True, True, (0.94, 1.05)),
    "raven": _bird(-2.0, (0.60, 0.80, 0.50, 0.20), 0.3, (8.0, 18.0), 11.0, 240.0, (1, 1), True, True, (0.94, 1.04)),
    "rook": _bird(-4.0, (0.90, 0.70, 0.20, 0.10), 0.5, (6.0, 14.0), 9.0, 190.0, (1, 1), True, False, (0.94, 1.05)),
    "jackdaw": _bird(-5.0, (0.80, 0.80, 0.30, 0.20), 0.5, (6.0, 14.0), 8.0, 170.0, (1, 1), True, False, (0.95, 1.06)),
}
# Trim (dB) of each bed: brings a file that was peak-limited under -20 LUFS back to the project's reference level.
TRIMS = {"wind_body_trim_db": 7.7, "wind_gust_trim_db": 3.5, "wind_hiss_trim_db": 0.0, "canopy_trim_db": 4.8,
         "river_calm_trim_db": 0.0, "river_rapids_trim_db": 0.0}
STREAMS = {"wind_body": "wind/body.ogg", "wind_gust": "wind/gust.ogg", "wind_hiss": "wind/hiss.ogg", "canopy": "forest/canopy.ogg",
           "river_calm": "river/calm.ogg", "river_rapids": "river/rapids.ogg"}


def previous_values() -> dict[str, float]:
    """Numeric properties of the existing set (trims and the per-species fields), by name."""
    if not os.path.exists(OUT):
        return {}
    text = open(OUT, encoding="utf8").read()
    values: dict[str, float] = {}
    for key in TRIMS:
        m = re.search(rf"^{key} = (-?[\d.]+)", text, re.M)
        if m:
            values[key] = float(m.group(1))
    for block in re.split(r"\n(?=\[sub_resource)", text):
        name = re.search(r'^species_name = &"(\w+)"', block, re.M)
        if not name:
            continue
        for field in ("volume_db", "weight", "unit_size", "max_distance"):
            m = re.search(rf"^{field} = (-?[\d.]+)", block, re.M)
            if m:
                values[f"{name.group(1)}.{field}"] = float(m.group(1))
        for field in ("pitch_range", "height_range"):
            m = re.search(rf"^{field} = Vector2\(([-\d., ]+)\)", block, re.M)
            if m:
                values[f"{name.group(1)}.{field}"] = m.group(1)
        m = re.search(r"^calls_per_perch = Vector2i\(([-\d., ]+)\)", block, re.M)
        if m:
            values[f"{name.group(1)}.calls_per_perch"] = m.group(1)
        m = re.search(r"^affinity = Vector4\(([-\d., ]+)\)", block, re.M)
        if m:
            values[f"{name.group(1)}.affinity"] = m.group(1)
    return values


def main() -> int:
    previous = previous_values()
    ext: list[tuple[str, str]] = []  # (id, path)

    def ref(path: str) -> str:
        for ident, existing in ext:
            if existing == path:
                return f'ExtResource("{ident}")'
        ident = f"s{len(ext) + 1}"
        ext.append((ident, path))
        return f'ExtResource("{ident}")'

    species_blocks: list[str] = []
    species_ids: list[str] = []
    for name, spec in SPECIES.items():
        folder = os.path.join(ROOT, "birds")
        files = sorted(f for f in os.listdir(folder) if f.startswith(name + "_") and f.endswith(".wav"))
        if not files:
            continue
        calls = ", ".join(ref(f"res://{ROOT}/birds/{f}") for f in files)

        def num(field: str) -> float:
            return previous.get(f"{name}.{field}", spec[field])

        pitch = previous.get(f"{name}.pitch_range", f"{spec['pitch'][0]}, {spec['pitch'][1]}")
        height = previous.get(f"{name}.height_range", f"{spec['height'][0]}, {spec['height'][1]}")
        affinity = previous.get(f"{name}.affinity", ", ".join(str(a) for a in spec["affinity"]))
        perch = previous.get(f"{name}.calls_per_perch", f"{spec['perch'][0]}, {spec['perch'][1]}")
        species_ids.append(f"species_{name}")
        species_blocks.append(
            f'[sub_resource type="Resource" id="species_{name}"]\n'
            f'script = ExtResource("species_script")\n'
            f'species_name = &"{name}"\n'
            f'calls = Array[AudioStream]([{calls}])\n'
            f'volume_db = {num("volume_db")}\n'
            f'pitch_range = Vector2({pitch})\n'
            f'affinity = Vector4({affinity})\n'
            f'weight = {num("weight")}\n'
            f'height_range = Vector2({height})\n'
            f'unit_size = {num("unit_size")}\n'
            f'max_distance = {num("max_distance")}\n'
            f'alarm = {"true" if spec["alarm"] else "false"}\n'
            f'calls_per_perch = Vector2i({perch})\n'
            f'scavenger = {"true" if spec["scavenger"] else "false"}\n')

    wings = sorted(f for f in os.listdir(os.path.join(ROOT, "flight")) if f.endswith(".wav"))
    wing_refs = ", ".join(ref(f"res://{ROOT}/flight/{f}") for f in wings)
    props = [f'{key} = {ref(f"res://{ROOT}/{path}")}' for key, path in STREAMS.items()]
    trims = [f"{key} = {previous.get(key, value)}" for key, value in TRIMS.items()]

    horse_set = "res://game/data/audio/horse_sounds.tres"
    header = ['[gd_resource type="Resource" script_class="AmbienceSoundSet" format=3]', "",
              f'[ext_resource type="Resource" path="{horse_set}" id="horse_set"]',
              '[ext_resource type="Script" path="res://game/audio/ambience/ambience_sound_set.gd" id="set_script"]',
              '[ext_resource type="Script" path="res://game/audio/ambience/bird_species.gd" id="species_script"]']
    header += [f'[ext_resource type="AudioStream" path="{path}" id="{ident}"]' for ident, path in ext]
    body = "\n".join(header) + "\n\n" + "\n".join(species_blocks) + "\n[resource]\nscript = ExtResource(\"set_script\")\n"
    body += "\n".join(props) + "\n" + "\n".join(trims) + "\n"
    body += "birds = Array[ExtResource(\"species_script\")]([" + ", ".join(f'SubResource("{i}")' for i in species_ids) + "])\n"
    body += f"wing_clatter = Array[AudioStream]([{wing_refs}])\n"
    body += 'horses = ExtResource("horse_set")\n'
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf8") as handle:
        handle.write(body)
    print("wrote", OUT, f"({len(species_ids)} species, {len(wings)} wing clatters)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
