#!/usr/bin/env python3
"""Imports the interface kit of the developer (castle-reconquest-ui-v2) into assets/ui/ and the two fonts into assets/fonts/.

    python3 -I tools/import_ui_kit.py <unzipped kit folder>

The kit comes with French file names; the game's files are named in English (CLAUDE.md). The table below is the one place
that says which is which. Two sizes are kept: `1x/` for the pieces cut in nine slices (their margins are in pixels of the
reference size 1920 x 1080, see game/ui/theme/ui_kit.gd) and `2x/` for the pieces drawn at a fixed size, so that they stay sharp on
a 4K screen (their import has mipmaps, see below). The full-screen veils are brought down to 1920 x 1080 (they are soft gradients). The reticle is retouched: the
three drop marks under its centre are removed (decision of the developer, 17/12/2026: no aim help, GDD 14); the same
retouch is written next to the sources (svg and 2x) when `--sources` is given.

After it: `godot --headless --path . --import` twice, then `python3 -I tools/import_ui_kit.py --mipmaps` and `godot --headless --path . --import`
once more. The pictures of 2x/ are shown at a fraction of their size (a shield at 56 px, a logo at 1000 px): without mipmaps they would shimmer,
so their `.import` files get `mipmaps/generate=true` (the `.import` files are committed, the setting stays).
"""
import shutil
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "ui"

# kit path (without extension) -> (folder of the game, new name, sizes kept)
NINE_SLICE = "1x"
FIXED = "2x"
TABLE = {
    "cadres/bouton_normal": ("frames", "button_normal", NINE_SLICE),
    "cadres/bouton_focus": ("frames", "button_focus", NINE_SLICE),
    "cadres/bouton_appuye": ("frames", "button_pressed", NINE_SLICE),
    "cadres/bouton_indisponible": ("frames", "button_unavailable", NINE_SLICE),
    "cadres/bouton_principal_normal": ("frames", "button_primary_normal", NINE_SLICE),
    "cadres/bouton_principal_focus": ("frames", "button_primary_focus", NINE_SLICE),
    "cadres/bouton_principal_appuye": ("frames", "button_primary_pressed", NINE_SLICE),
    "cadres/bouton_principal_indisponible": ("frames", "button_primary_unavailable", NINE_SLICE),
    "cadres/chargement_fond": ("frames", "loading_back", NINE_SLICE),
    "cadres/chargement_remplissage": ("frames", "loading_fill", NINE_SLICE),
    "cadres/filet_1024x16": ("frames", "rule", NINE_SLICE),
    "cadres/fleche_gauche_normal": ("frames", "arrow_left_normal", FIXED),
    "cadres/fleche_gauche_focus": ("frames", "arrow_left_focus", FIXED),
    "cadres/fleche_droite_normal": ("frames", "arrow_right_normal", FIXED),
    "cadres/fleche_droite_focus": ("frames", "arrow_right_focus", FIXED),
    "cadres/panneau_menu_256": ("frames", "panel_menu", NINE_SLICE),
    "cadres/panneau_hud_128": ("frames", "panel_hud", NINE_SLICE),
    "hud/barre_cadre": ("hud", "bar_frame", NINE_SLICE),
    "hud/barre_cadre_bas": ("hud", "bar_frame_low", NINE_SLICE),
    "hud/barre_fond": ("hud", "bar_back", NINE_SLICE),
    "hud/barre_sante": ("hud", "bar_health", NINE_SLICE),
    "hud/barre_sante_basse": ("hud", "bar_health_low", NINE_SLICE),
    "hud/barre_endurance": ("hud", "bar_stamina", NINE_SLICE),
    "hud/message_fond": ("hud", "message_back", NINE_SLICE),
    "hud/faveur": ("hud", "favor", FIXED),
    "hud/temps": ("hud", "time", FIXED),
    "hud/lie_forcer": ("hud", "bind_force", FIXED),
    "hud/lie_tenir": ("hud", "bind_hold", FIXED),
    "hud/lie_degager": ("hud", "bind_disengage", FIXED),
    "hud/lie_rompre": ("hud", "bind_break", FIXED),
    "hud/reticule_normal": ("hud", "reticle", FIXED),
    "hud/reticule_bloque": ("hud", "reticle_blocked", FIXED),
    "fin/bandeau_victoire": ("end", "banner_victory", FIXED),
    "fin/bandeau_defaite": ("end", "banner_defeat", FIXED),
    "fin/bandeau_egalite": ("end", "banner_draw", FIXED),
    "fin/survivants": ("end", "survivors", FIXED),
    "fin/morts": ("end", "deaths", FIXED),
    "fin/tues": ("end", "killed", FIXED),
    "fin/coups_mortels": ("end", "kills", FIXED),
    "fin/faveur": ("end", "favor", FIXED),
    "fin/duree": ("end", "duration", FIXED),
    "identite/logo_1600x400": ("identity", "logo_large", FIXED),
    "identite/logo_600x150": ("identity", "logo_small", FIXED),
    "ecrans/vignette_cadre_1024x576": ("screens", "vignette_frame", FIXED),
    "optionnel/curseur_64": ("misc", "cursor", NINE_SLICE),
    "optionnel/icone_jeu_256": ("misc", "game_icon", NINE_SLICE),
}
for tier in range(9):
    TABLE["hud/faveur_palier_%d" % tier] = ("hud", "favor_tier_%d" % tier, FIXED)
# the kit's five shields by number: red, blue, green, yellow, purple (named by colour: which army wears which is in game/ui/theme/ui_kit.gd)
for number, colour in enumerate(["red", "blue", "green", "yellow", "purple"], start=1):
    TABLE["blasons/armee%d_ecu" % number] = ("crests", colour, FIXED)
CREST_SIDE = 256  # the shields are shown at 40 to 64 px: the 1x file (512 px) is already larger than needed
VEILS = {
    "ecrans/voile_titre_3840x2160": "veil_title",
    "ecrans/voile_menus_3840x2160": "veil_menus",
    "ecrans/voile_chargement_3840x2160": "veil_loading",
}
FONTS = [
    "Texturina-Bold.ttf", "EBGaramond-Regular.ttf", "EBGaramond-Medium.ttf", "EBGaramond-SemiBold.ttf", "EBGaramond-Bold.ttf",
    "OFL-Texturina.txt", "OFL-EBGaramond.txt",
]
# the drop marks of the reticle, in the 128 px version (the tests count the pixels below this row)
RETICLE_CLEAR_FROM_ROW = 72


def retouch_reticle(image: Image.Image) -> Image.Image:
    scale = image.height // 128
    image = image.convert("RGBA")
    cleared = Image.new("RGBA", (image.width, image.height - RETICLE_CLEAR_FROM_ROW * scale), (0, 0, 0, 0))
    image.paste(cleared, (0, RETICLE_CLEAR_FROM_ROW * scale))
    return image


def retouch_reticle_svg(text: str) -> str:
    for path in ('<path d="M58 84 H70"', '<path d="M60 97 H68"', '<path d="M61.5 110 H66.5"'):
        while path in text:
            start = text.index(path)
            end = text.index("/>", start) + 2
            text = text[:start] + text[end:]
    return text


def set_mipmaps() -> None:
    changed = 0
    paths = sorted((OUT / FIXED).rglob("*.png.import")) + sorted((OUT / "prompts" / FIXED).rglob("*.png.import"))
    for path in paths:
        if path.parent.name == "misc" and path.name.startswith("cursor"):
            continue # the cursor is resized by the code and handed to the engine as a plain image: no mipmaps
        text = path.read_text()
        if "mipmaps/generate=false" in text:
            path.write_text(text.replace("mipmaps/generate=false", "mipmaps/generate=true"))
            changed += 1
    print("mipmaps switched on in", changed, "import files")


def main() -> None:
    if sys.argv[1] == "--mipmaps":
        set_mipmaps()
        return
    kit = Path(sys.argv[1])
    sources = "--sources" in sys.argv
    for key, (folder, name, tier) in TABLE.items():
        source = kit / ("png" if tier == NINE_SLICE else "png@2x") / (key + ".png")
        target = OUT / tier / folder / (name + ".png")
        target.parent.mkdir(parents=True, exist_ok=True)
        image = Image.open(source)
        if key == "hud/reticule_normal":
            image = retouch_reticle(image)
        if folder == "crests":
            image = Image.open(kit / "png" / (key + ".png")).convert("RGBA").resize((CREST_SIDE, CREST_SIDE), Image.LANCZOS)
        image.save(target, optimize=True)
    for key, name in VEILS.items():
        image = Image.open(kit / "png" / (key + ".png")).convert("RGBA").resize((1920, 1080), Image.LANCZOS)
        target = OUT / NINE_SLICE / "screens" / (name + ".png")
        target.parent.mkdir(parents=True, exist_ok=True)
        image.save(target, optimize=True)
    # The mouse cursor is also kept at 2x (128 px): the game draws it at the size that suits the window (game/ui/menus/game_mouse.gd).
    cursor_2x = OUT / FIXED / "misc" / "cursor.png"
    cursor_2x.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy(kit / "png@2x" / "optionnel" / "curseur_64.png", cursor_2x)
    shutil.copy(kit / "png" / "optionnel" / "icone_jeu.ico", OUT / NINE_SLICE / "misc" / "game_icon.ico")
    shutil.copy(kit / "palette.json", OUT / "palette.json")
    shutil.copy(kit / "decoupe_9_tranches.json", OUT / "nine_slice_margins.json")
    for font in FONTS:
        shutil.copy(kit / "polices" / font, ROOT / "assets" / "fonts" / font)
    if sources:
        # The sources next to the kit get the same retouch, so that the developer's files and the game's agree.
        for tier, folder in (("png", 1), ("png@2x", 2)):
            path = kit / tier / "hud" / "reticule_normal.png"
            retouch_reticle(Image.open(path)).save(path, optimize=True)
        svg = kit / "svg" / "hud" / "reticule_normal.svg"
        svg.write_text(retouch_reticle_svg(svg.read_text()))
    print("imported", len(TABLE) + len(VEILS), "pictures")


if __name__ == "__main__":
    main()
