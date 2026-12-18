class_name GameMouse
extends RefCounted
## The one place that decides what the mouse does: free in every menu, captured while a soldier is played, confined in the
## tactical view. Headless runs have no mouse: the call is only noted (`requested`), which is what the tests read.

## The last mode asked for, whatever the display (tests).
static var requested: Input.MouseMode = Input.MOUSE_MODE_VISIBLE

## The cursor of the kit (assets/ui/2x/misc/cursor.png, 128 px). The picture holds the arrow in its upper left; its tip is the active point
## (4, 4) of the 64 px version of the kit, so (8, 8) here. It is drawn 40 px wide on a 1080 p window and grows with the window, since a cursor
## is drawn in the pixels of the screen, not in those of the interface (the engine does not scale it).
const CURSOR_PATH := "res://assets/ui/2x/misc/cursor.png"
const CURSOR_HOTSPOT_2X := Vector2(8.0, 8.0)
const CURSOR_SIZE_1080 := 40.0
const CURSOR_SCALE_MIN := 0.75
const CURSOR_SCALE_MAX := 3.0
## What the last `apply_cursor` asked for, whatever the display (tests): the side of the picture in pixels and the active point.
static var cursor_side: int = 0
static var cursor_hotspot: Vector2i = Vector2i.ZERO


static func show_cursor() -> void:
	apply_mode(Input.MOUSE_MODE_VISIBLE)


static func capture() -> void:
	apply_mode(Input.MOUSE_MODE_CAPTURED)


## The tactical view: the pointer stays in the window (its edges scroll the view); `hidden` for the gamepad, whose cursor the view draws.
static func confine(hidden: bool) -> void:
	apply_mode(Input.MOUSE_MODE_CONFINED_HIDDEN if hidden else Input.MOUSE_MODE_CONFINED)


static func apply_mode(mode: Input.MouseMode) -> void:
	requested = mode
	if DisplayServer.get_name() != "headless":
		Input.mouse_mode = mode


## Gives the mouse the cursor of the kit, at the size that suits a window `window_height` pixels high. Called when the flow starts and each time the
## window changes size. Headless runs have no cursor: only the numbers are noted.
static func apply_cursor(window_height: float) -> void:
	var scale := clampf(window_height / 1080.0, CURSOR_SCALE_MIN, CURSOR_SCALE_MAX)
	cursor_side = maxi(int(round(CURSOR_SIZE_1080 * scale)), 16)
	var ratio := float(cursor_side) / 128.0
	cursor_hotspot = Vector2i(roundi(CURSOR_HOTSPOT_2X.x * ratio), roundi(CURSOR_HOTSPOT_2X.y * ratio))
	if DisplayServer.get_name() == "headless":
		return
	var source := load(CURSOR_PATH) as Texture2D
	if source == null:
		return
	var image := source.get_image()
	if image.is_compressed():
		image.decompress()
	image.resize(cursor_side, cursor_side, Image.INTERPOLATE_LANCZOS)
	Input.set_custom_mouse_cursor(ImageTexture.create_from_image(image), Input.CURSOR_ARROW, Vector2(cursor_hotspot))


## The engine's own cursor again: the scenes the debug menu opens, and whatever follows the flow, are not dressed by the kit.
static func clear_cursor() -> void:
	cursor_side = 0
	cursor_hotspot = Vector2i.ZERO
	if DisplayServer.get_name() != "headless":
		Input.set_custom_mouse_cursor(null)
