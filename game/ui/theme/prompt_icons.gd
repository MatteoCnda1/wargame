class_name PromptIcons
extends RefCounted
## The key and button prompts of the interface: the icons of Kenney's "Input Prompts" (CC0) for the keyboard, the mouse and the Xbox pad,
## tinted to the kit (tools/import_input_prompts.py, assets/ui/prompts/). Like the pictures of the kit, the 2x files are drawn small
## (`ICON_SIDE` px on a 1080 p interface) with mipmaps, and the 1x files are the plain size.

const ROOT := "res://assets/ui/prompts/"
## The side of an icon in the interface's pixels (the reference size is 1920 x 1080).
const ICON_SIDE: float = 42.0

## Every icon the game shows, by device: the names are those of tools/import_input_prompts.py.
const KEYBOARD_ICONS: PackedStringArray = ["keyboard/arrows", "keyboard/enter", "keyboard/escape", "keyboard/tab", "mouse/move", "mouse/left"]
const GAMEPAD_ICONS: PackedStringArray = ["gamepad/dpad", "gamepad/stick_left", "gamepad/a", "gamepad/b", "gamepad/menu", "gamepad/view"]


## The icon called `icon_name` ("keyboard/enter", "gamepad/a"...), null when the game has no such one.
static func icon(icon_name: String) -> Texture2D:
	var path := "%s2x/%s.png" % [ROOT, icon_name]
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


static func all_names() -> PackedStringArray:
	return KEYBOARD_ICONS + GAMEPAD_ICONS


## The icons that belong to a device.
static func names_for(device: int) -> PackedStringArray:
	return GAMEPAD_ICONS if device == InputDeviceService.Device.GAMEPAD else KEYBOARD_ICONS
