#!/usr/bin/env python3
"""Copy the Poly Haven texture maps of the low vegetation into the project.

Step 2 of the low vegetation chain (see the header of
tools/extract_low_vegetation.gd). Reads the raw downloads made by
tools/fetch_assets.py (ignored by Git), renames the maps to <asset>_albedo.jpg,
<asset>_normal.jpg and <asset>_orm.jpg, and writes the Godot import settings
next to them (VRAM compression, normal map flag), so the first
`godot --headless --path . --import` already imports them the right way.

Usage: python3 -I tools/prepare_vegetation_assets.py [raw_dir]
(default raw_dir: scratchpad/raw_assets)
"""
import shutil
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "assets/models/vegetation/textures"

# asset id -> Poly Haven maps used by its material. The fern only needs the color:
# its material is the foliage shader.
ASSETS = {
    "fern_02": ("diff",),
    "shrub_02": ("diff", "nor_gl", "arm"),
    "dry_branches_medium_01": ("diff", "nor_gl", "arm"),
    "dead_quiver_branch_01": ("diff", "nor_gl", "arm"),
    "tree_stump_01": ("diff", "nor_gl", "arm"),
}
SUFFIXES = {"diff": "albedo", "nor_gl": "normal", "arm": "orm"}

IMPORT_TEMPLATE = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality=false
compress/lossy_quality=0.7
compress/hdr_compression=1
compress/normal_map={normal_map}
compress/channel_pack=0
mipmaps/generate=true
mipmaps/limit=-1
roughness/mode=0
roughness/src_normal=""
process/fix_alpha_border=true
process/premult_alpha=false
process/normal_map_invert_y=false
process/hdr_as_srgb=false
process/hdr_clamp_exposure=false
process/size_limit=0
detect_3d/compress_to=0
"""


def main() -> int:
    raw = Path(sys.argv[1]).resolve() if len(sys.argv) > 1 else ROOT / "scratchpad/raw_assets"
    for asset, maps in ASSETS.items():
        source = raw / "models" / asset / "textures"
        for source_map in maps:
            matches = sorted(source.glob(f"*_{source_map}_1k.jpg"))
            if len(matches) != 1:
                raise RuntimeError(f"Expected one {source_map} texture for {asset}, got {matches}")
            target = OUT / f"{asset}_{SUFFIXES[source_map]}.jpg"
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(matches[0], target)
            import_file = target.with_name(target.name + ".import")
            if not import_file.exists():
                import_file.write_text(IMPORT_TEMPLATE.format(normal_map=1 if source_map == "nor_gl" else 2))
            print(f"{matches[0].name} -> {target.relative_to(ROOT)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
