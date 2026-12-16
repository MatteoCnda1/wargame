class_name GameMouse
extends RefCounted
## The one place that decides what the mouse does: free in every menu, captured while a soldier is played, confined in the
## tactical view. Headless runs have no mouse: the call is only noted (`requested`), which is what the tests read.

## The last mode asked for, whatever the display (tests).
static var requested: Input.MouseMode = Input.MOUSE_MODE_VISIBLE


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
