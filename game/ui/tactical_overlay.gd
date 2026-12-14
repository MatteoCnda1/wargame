class_name TacticalOverlay
extends CanvasLayer
## What the tactical view draws on the screen (presentation only): the virtual cursor when the gamepad is in use (the mouse has
## its own), a title, the keys of the device in use, and the last command in words. It reads the view, never writes to it.

const _INK := Color(1.0, 1.0, 1.0, 0.95)
const _SHADOW := Color(0.0, 0.0, 0.0, 0.7)

var view: TacticalView
var _canvas: Control
var _title: Label
var _help: Label
var _last: Label
var _gamepad: bool = false


func _ready() -> void:
	layer = 8
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_cursor)
	add_child(_canvas)
	_title = _label(Vector2(0.5, 0.0), Vector2(-300.0, 14.0), Vector2(300.0, 60.0), 30, HORIZONTAL_ALIGNMENT_CENTER)
	_title.text = "TACTICAL VIEW"
	_help = _label(Vector2(0.0, 1.0), Vector2(22.0, -92.0), Vector2(1100.0, -18.0), 19, HORIZONTAL_ALIGNMENT_LEFT)
	_help.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	# The last command on the line above the keys, so that the two never run into each other.
	_last = _label(Vector2(0.0, 1.0), Vector2(22.0, -128.0), Vector2(1100.0, -54.0), 19, HORIZONTAL_ALIGNMENT_LEFT)
	_last.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	set_device(false)


func _label(anchor: Vector2, offset_min: Vector2, offset_max: Vector2, size: int, align: HorizontalAlignment) -> Label:
	var label := Label.new()
	label.anchor_left = anchor.x
	label.anchor_right = anchor.x
	label.anchor_top = anchor.y
	label.anchor_bottom = anchor.y
	label.offset_left = offset_min.x
	label.offset_top = offset_min.y
	label.offset_right = offset_max.x
	label.offset_bottom = offset_max.y
	label.horizontal_alignment = align
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", _INK)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	add_child(label)
	return label


## The keys shown follow the device in use (the service of the last used device, docs/TECH.md 5.5).
func set_device(gamepad: bool) -> void:
	_gamepad = gamepad
	if _help == null:
		return
	if gamepad:
		_help.text = "Left stick: move   Right stick: cursor   RT / LT: zoom   RB + right stick: turn and tilt   A: designate   View: back"
	else:
		_help.text = "WASD / screen edges: move   Wheel: zoom   Middle button, Q / E: turn   Home / End: tilt   Click: designate   Tab: back"
	_canvas.queue_redraw()


func show_command(text: String) -> void:
	if _last != null:
		_last.text = text


func _process(_delta: float) -> void:
	if view != null and _gamepad:
		_canvas.queue_redraw()


func _draw_cursor() -> void:
	if view == null or not _gamepad or view.state != TacticalView.State.ACTIVE:
		return
	var p := view.cursor.position
	# An arrow with a dark outline, and a small ring so that the point it designates is read at once.
	var arrow := PackedVector2Array([p, p + Vector2(0.0, 26.0), p + Vector2(6.5, 20.0), p + Vector2(11.0, 31.0), p + Vector2(16.0, 29.0), p + Vector2(11.5, 18.5), p + Vector2(20.0, 18.0)])
	var shadow := PackedVector2Array()
	for point: Vector2 in arrow:
		shadow.append(point + Vector2(2.0, 2.0))
	_canvas.draw_colored_polygon(shadow, _SHADOW)
	_canvas.draw_colored_polygon(arrow, _INK)
	_canvas.draw_polyline(arrow + PackedVector2Array([p]), Color.BLACK, 1.5, true)
	_canvas.draw_arc(p, 9.0, 0.0, TAU, 24, _SHADOW, 3.0, true)
	_canvas.draw_arc(p, 9.0, 0.0, TAU, 24, _INK, 1.5, true)
