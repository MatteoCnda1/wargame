#!/usr/bin/env python3
"""Imports the few key and button prompts the game shows from Kenney's "Input Prompts" (CC0, https://kenney.nl/assets/input-prompts)
into assets/ui/prompts/, tinted to the colours of the interface kit.

    python3 -I tools/import_input_prompts.py <unzipped Input Prompts folder>

Only the files the game uses are taken (keyboard, mouse and Xbox pad, the `Default` 64 px and `Double` 128 px sizes: `1x/` and `2x/`).
The icons are white shapes with a dark glyph: they are tinted to the palette of the kit (assets/ui/palette.json): the shape takes the
parchment of the texts, the glyph the blackened iron of the plates, and the red of the left mouse button the ember of the focus. The
originals are CC0: the retouch is allowed. The table below is the one place that says which icon serves which prompt
(game/ui/theme/prompt_icons.gd reads the result).

After it: `godot --headless --path . --import`, then `python3 -I tools/import_ui_kit.py --mipmaps` and an import once more (the icons of
2x/ are drawn at a quarter of their size: they have mipmaps like the pictures of the kit).
"""
import json
import sys
from pathlib import Path

from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "assets" / "ui" / "prompts"
PALETTE = json.loads((ROOT / "assets" / "ui" / "palette.json").read_text())

# game name -> (Kenney folder, Kenney file)
KEYBOARD = "Keyboard & Mouse"
PAD = "Xbox Series"
TABLE = {
    "keyboard/arrows": (KEYBOARD, "keyboard_arrows"),
    "keyboard/enter": (KEYBOARD, "keyboard_enter"),
    "keyboard/escape": (KEYBOARD, "keyboard_escape"),
    "keyboard/tab": (KEYBOARD, "keyboard_tab"),
    "mouse/move": (KEYBOARD, "mouse"),
    "mouse/left": (KEYBOARD, "mouse_left"),
    "gamepad/dpad": (PAD, "xbox_dpad"),
    "gamepad/stick_left": (PAD, "xbox_stick_l"),
    "gamepad/a": (PAD, "xbox_button_a"),
    "gamepad/b": (PAD, "xbox_button_b"),
    "gamepad/menu": (PAD, "xbox_button_menu"),
    "gamepad/view": (PAD, "xbox_button_view"),
}
SIZES = {"1x": "Default", "2x": "Double"}


def hexcolour(text: str) -> tuple[int, int, int]:
    return int(text[1:3], 16), int(text[3:5], 16), int(text[5:7], 16)


SHAPE = hexcolour(PALETTE["texte"])
GLYPH = hexcolour(PALETTE["materiaux"]["fer_noirci"])
EMBER = hexcolour(PALETTE["focus"])


def tint(image: Image.Image) -> Image.Image:
    image = image.convert("RGBA")
    pixels = image.load()
    for y in range(image.height):
        for x in range(image.width):
            r, g, b, a = pixels[x, y]
            if a == 0:
                continue
            if r > g + 60 and r > b + 60:
                # the red of the left button: an ember, at the strength of the red
                strength = min(max((r - max(g, b)) / 180.0, 0.0), 1.0)
                shape = tuple(round(SHAPE[i] * (1.0 - strength) + EMBER[i] * strength) for i in range(3))
                pixels[x, y] = (*shape, a)
                continue
            light = (r + g + b) / 765.0 # 1 = the white of the shape, 0 = the dark glyph
            light = min(max((light - 0.25) / 0.6, 0.0), 1.0)
            pixels[x, y] = (*(round(GLYPH[i] * (1.0 - light) + SHAPE[i] * light) for i in range(3)), a)
    return image


def main() -> None:
    kenney = Path(sys.argv[1])
    for tier, folder in SIZES.items():
        for name, (pack, file) in TABLE.items():
            source = kenney / pack / folder / (file + ".png")
            target = OUT / tier / (name + ".png")
            target.parent.mkdir(parents=True, exist_ok=True)
            tint(Image.open(source)).save(target, optimize=True)
    print("imported", len(TABLE) * len(SIZES), "icons")


if __name__ == "__main__":
    main()
