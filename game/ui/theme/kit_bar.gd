class_name KitBar
extends ProgressBar
## A bar of the HUD or of the loading screen in the look of the kit: the bed (`background`), the fill cropped to the part of the picture that
## may be lit (`fill`, in the theme of the variation), and over them the riveted frame (`frame`, a picture with no centre). Below `low_ratio`
## the fill and the frame turn to their "low" pictures (`fill_low`, `frame_low`) when the theme has them: the health bar of a soldier
## close to death. Nothing here is drawn each frame: the bar changes when its value does.

## Under this part of the maximum the "low" pictures are used (0 = never).
@export_range(0.0, 1.0) var low_ratio: float = 0.0

var _frame: Panel
## 0 = the normal pictures are in use, 1 = the low ones, -1 = not known yet (the styles are read again).
var _state: int = -1
## True while the styles are being changed here (changing a theme override tells the control its theme changed).
var _busy: bool = false


func _init() -> void:
	show_percentage = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame = Panel.new()
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)
	value_changed.connect(func(_v: float) -> void: _refresh())
	changed.connect(_refresh)


func _ready() -> void:
	_refresh()


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED and _frame != null and not _busy:
		_state = -1
		_refresh()


func is_low() -> bool:
	return _state == 1


func _refresh() -> void:
	if _frame == null or not is_inside_tree() or _busy:
		return
	var ratio: float = get_as_ratio()
	var low: bool = low_ratio > 0.0 and ratio < low_ratio and has_theme_stylebox(&"fill_low")
	var wanted: int = 1 if low else 0
	if wanted == _state:
		return
	_state = wanted
	_busy = true
	if low:
		add_theme_stylebox_override(&"fill", get_theme_stylebox(&"fill_low"))
	elif has_theme_stylebox_override(&"fill"):
		remove_theme_stylebox_override(&"fill")
	var frame_name: StringName = &"frame_low" if low and has_theme_stylebox(&"frame_low") else &"frame"
	if has_theme_stylebox(frame_name):
		_frame.add_theme_stylebox_override(&"panel", get_theme_stylebox(frame_name))
	else:
		# No frame in this variation (the loading bar): the panel must draw nothing, not the flat default style of a Panel, which would
		# cover the bed and the fill.
		_frame.add_theme_stylebox_override(&"panel", StyleBoxEmpty.new())
	_busy = false
