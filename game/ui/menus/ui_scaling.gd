class_name UiScaling
extends RefCounted
## One scaling policy for every screen (docs/TECH.md 5.12): the interface is drawn for `MenuSettings.reference_size` (1920 x
## 1080) and scaled to the window; a wider or taller window (21:9, 16:10, 4:3) gets more room on the long side instead of bars
## (`expand`). The menus' game flow applies it to its own window at start, not the whole project: the other scenes (duels,
## benches, tools) keep drawing their pixels as they always did.


## Applies the policy to a window (the main one, or the embedded one a test makes).
static func apply(window: Window, settings: MenuSettings = null) -> void:
	var used := settings if settings != null else MenuSettings.current()
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_EXPAND
	window.content_scale_size = used.reference_size


## The size the interface really has in a window of `pixels` once scaled (what a Control sees as its parent's size).
static func logical_size(pixels: Vector2i, settings: MenuSettings = null) -> Vector2:
	var used := settings if settings != null else MenuSettings.current()
	var reference := Vector2(used.reference_size)
	var scale := minf(float(pixels.x) / reference.x, float(pixels.y) / reference.y)
	return Vector2(pixels) / scale


## Gives a window back to the plain pixels of the other scenes (before the menus hand over to a test scene, or when they end).
static func reset(window: Window) -> void:
	if not is_instance_valid(window):
		return
	window.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
	window.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
	window.content_scale_size = Vector2i.ZERO
