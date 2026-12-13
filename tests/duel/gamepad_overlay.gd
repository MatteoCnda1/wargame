class_name GamepadOverlay
extends Control
## Draws a small Xbox style gamepad that mirrors the inputs of the gamepad demo: sticks, triggers,
## bumpers and face buttons light up as the pilot presses them. Presentation only.

const PANEL_SIZE := Vector2(380.0, 215.0)
const BACKGROUND := Color(0.05, 0.06, 0.08, 0.72)
const OUTLINE := Color(0.85, 0.88, 0.92, 0.9)
const LIT := Color(1.0, 0.78, 0.2)
const DIM := Color(0.5, 0.54, 0.6, 0.55)

## JoyAxis -> raw value (-1..1).
var axes: Dictionary = {}
## JoyButton -> pressed.
var buttons: Dictionary = {}
var _font: Font


func _init() -> void:
	custom_minimum_size = PANEL_SIZE
	size = PANEL_SIZE
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font


func _process(_delta: float) -> void:
	queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, PANEL_SIZE), BACKGROUND, true)
	draw_rect(Rect2(Vector2.ZERO, PANEL_SIZE), OUTLINE, false, 1.5)
	# Triggers (analog bars) and bumpers.
	_trigger(Vector2(24.0, 14.0), "LT", float(axes.get(JOY_AXIS_TRIGGER_LEFT, 0.0)))
	_trigger(Vector2(PANEL_SIZE.x - 24.0 - 96.0, 14.0), "RT", float(axes.get(JOY_AXIS_TRIGGER_RIGHT, 0.0)))
	_bumper(Vector2(130.0, 14.0), "LB", JOY_BUTTON_LEFT_SHOULDER)
	_bumper(Vector2(PANEL_SIZE.x - 130.0 - 36.0, 14.0), "RB", JOY_BUTTON_RIGHT_SHOULDER)
	# Sticks.
	_stick(Vector2(82.0, 100.0), "L", JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y, JOY_BUTTON_LEFT_STICK)
	_stick(Vector2(236.0, 150.0), "R", JOY_AXIS_RIGHT_X, JOY_AXIS_RIGHT_Y, JOY_BUTTON_RIGHT_STICK)
	# Face buttons: Y top, X left, B right, A bottom.
	var centre := Vector2(312.0, 92.0)
	_face(centre + Vector2(0.0, -26.0), "Y", JOY_BUTTON_Y)
	_face(centre + Vector2(-26.0, 0.0), "X", JOY_BUTTON_X)
	_face(centre + Vector2(26.0, 0.0), "B", JOY_BUTTON_B)
	_face(centre + Vector2(0.0, 26.0), "A", JOY_BUTTON_A)
	_text(Vector2(30.0, 202.0), "move", 12)
	_text(Vector2(190.0, 202.0), "camera", 12)


func _trigger(at: Vector2, label: String, value: float) -> void:
	var bar := Rect2(at, Vector2(96.0, 18.0))
	draw_rect(bar, DIM, false, 1.5)
	var fill := Rect2(at, Vector2(96.0 * clampf(value, 0.0, 1.0), 18.0))
	draw_rect(fill, LIT if value > 0.4 else Color(0.7, 0.7, 0.75, 0.8), true)
	_text(at + Vector2(4.0, 14.0), "%s %.2f" % [label, value], 12, Color.BLACK if value > 0.5 else Color.WHITE)


func _bumper(at: Vector2, label: String, button: int) -> void:
	var on := bool(buttons.get(button, false))
	var rect := Rect2(at, Vector2(36.0, 16.0))
	draw_rect(rect, LIT if on else DIM, on)
	draw_rect(rect, OUTLINE, false, 1.0)
	_text(at + Vector2(7.0, 13.0), label, 12, Color.BLACK if on else Color.WHITE)


func _stick(centre: Vector2, label: String, axis_x: int, axis_y: int, click: int) -> void:
	var radius := 40.0
	var raw := Vector2(float(axes.get(axis_x, 0.0)), float(axes.get(axis_y, 0.0)))
	var clicked := bool(buttons.get(click, false))
	draw_arc(centre, radius, 0.0, TAU, 40, OUTLINE, 1.5)
	if clicked:
		draw_circle(centre, radius - 3.0, Color(LIT, 0.35))
	var dead := InputSettings.default().get_move_stick().inner_deadzone if label == "L" else InputSettings.default().get_look_stick().inner_deadzone
	draw_arc(centre, radius * dead, 0.0, TAU, 24, Color(0.9, 0.4, 0.4, 0.6), 1.0)
	draw_line(centre, centre + raw * radius, Color(LIT, 0.8), 2.0)
	draw_circle(centre + raw * radius, 8.0, LIT if raw.length() > dead or clicked else Color(0.7, 0.7, 0.75))
	_text(centre + Vector2(-radius, radius + 16.0), "%s (%.2f, %.2f)%s" % [label, raw.x, raw.y, "  click" if clicked else ""], 12)


func _face(at: Vector2, label: String, button: int) -> void:
	var on := bool(buttons.get(button, false))
	draw_circle(at, 12.0, LIT if on else Color(0.2, 0.22, 0.26))
	draw_arc(at, 12.0, 0.0, TAU, 20, OUTLINE, 1.2)
	_text(at + Vector2(-4.0, 5.0), label, 14, Color.BLACK if on else Color.WHITE)


func _text(at: Vector2, text: String, font_size: int, color: Color = Color.WHITE) -> void:
	draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)
