class_name RangedHud
extends CanvasLayer
## What the archer reads on screen (presentation only): the reticle at the centre (a preference, on by default), the
## tension of the string as an arc around it, the reload of the crossbow, the weapon in the hands and what is left in
## the quiver. Reads UnitRanged and the equipment of the unit it is bound to; it never writes to them.

const REST_COLOR := Color(1.0, 1.0, 1.0, 0.85)
const TIRED_COLOR := Color(1.0, 0.62, 0.2, 0.95)
const FULL_COLOR := Color(0.55, 0.95, 0.5, 0.95)
const SHADOW := Color(0.0, 0.0, 0.0, 0.6)

var unit: Unit
## Replaces the preference (tests, screenshots): null follows PlayerPreferences.
var force_reticle: Variant = null

var _canvas: Control
var _label: Label


func _ready() -> void:
	layer = 5
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_reticle)
	add_child(_canvas)
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_label.anchor_left = 1.0
	_label.anchor_top = 1.0
	_label.anchor_right = 1.0
	_label.anchor_bottom = 1.0
	_label.offset_left = -380.0
	_label.offset_top = -120.0
	_label.offset_right = -24.0
	_label.offset_bottom = -24.0
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_label.vertical_alignment = VERTICAL_ALIGNMENT_BOTTOM
	_label.add_theme_font_size_override("font_size", 22)
	_label.add_theme_color_override("font_color", Color.WHITE)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 6)
	add_child(_label)


func bind(target: Unit) -> void:
	unit = target


func reticle_enabled() -> bool:
	if force_reticle != null:
		return bool(force_reticle)
	return PlayerPreferences.current().show_reticle


## The text of the weapon line (also what the tests read).
func status_text() -> String:
	if unit == null or not is_instance_valid(unit):
		return ""
	var data := unit.equipment.active_ranged()
	if data == null:
		return ""
	var ranged := unit.ranged
	var name := "Crossbow" if data.is_crossbow() else "Longbow"
	var ammo := "bolts" if data.is_crossbow() else "arrows"
	var line := "%s   %d %s" % [name, ranged.ammo_left(), ammo]
	if ranged.state == UnitRanged.State.SWAPPING:
		line += "\nchanging weapon"
	elif data.is_crossbow():
		if ranged.state == UnitRanged.State.RELOADING:
			line += "\nreloading %d%%" % roundi(ranged.reload_progress() * 100.0)
		elif ranged.state == UnitRanged.State.EMPTY and ranged.ammo_left() <= 0:
			line += "\nno bolts"
	elif ranged.state == UnitRanged.State.HELD:
		line += "\nfull draw"
	elif ranged.ammo_left() <= 0:
		line += "\nquiver empty"
	return line


func _process(_delta: float) -> void:
	if _label == null:
		return
	_label.text = status_text()
	_canvas.queue_redraw()


func _draw_reticle() -> void:
	if unit == null or not is_instance_valid(unit) or unit.is_dead:
		return
	var data := unit.equipment.active_ranged()
	if data == null:
		return
	var ranged := unit.ranged
	var centre := _canvas.size * 0.5
	var aim := 1.0 if ranged.is_aiming else 0.0
	if reticle_enabled():
		var gap := 7.0 + 5.0 * (1.0 - aim)
		var arm := 10.0
		for direction: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
			_canvas.draw_line(centre + direction * gap + Vector2(1, 1), centre + direction * (gap + arm) + Vector2(1, 1), SHADOW, 3.0)
			_canvas.draw_line(centre + direction * gap, centre + direction * (gap + arm), REST_COLOR, 2.0)
		_canvas.draw_circle(centre, 1.8, REST_COLOR)
	var drawing := ranged.state == UnitRanged.State.DRAWING or ranged.state == UnitRanged.State.HELD
	if drawing:
		var colour := FULL_COLOR if ranged.tension >= 1.0 else REST_COLOR
		if ranged.state == UnitRanged.State.HELD and ranged.hold_ticks > data.hold_free_ticks:
			colour = TIRED_COLOR.lerp(FULL_COLOR, clampf(1.0 - float(ranged.hold_ticks - data.hold_free_ticks) / 240.0, 0.0, 1.0))
		_canvas.draw_arc(centre, 30.0, -PI * 0.5, -PI * 0.5 + TAU * ranged.tension, 48, SHADOW, 5.0, true)
		_canvas.draw_arc(centre, 30.0, -PI * 0.5, -PI * 0.5 + TAU * ranged.tension, 48, colour, 3.0, true)
	elif data.is_crossbow() and ranged.state == UnitRanged.State.RELOADING:
		_canvas.draw_arc(centre, 30.0, -PI * 0.5, -PI * 0.5 + TAU * ranged.reload_progress(), 48, SHADOW, 5.0, true)
		_canvas.draw_arc(centre, 30.0, -PI * 0.5, -PI * 0.5 + TAU * ranged.reload_progress(), 48, REST_COLOR, 3.0, true)
