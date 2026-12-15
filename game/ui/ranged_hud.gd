class_name RangedHud
extends CanvasLayer
## What the archer reads on screen (presentation only): the reticle at the centre (a preference, on by default), the
## tension of the string as an arc around it, the reload of the crossbow, the weapon in the hands and what is left in
## the quiver. Reads UnitRanged and the equipment of the unit it is bound to; it never writes to them. The text of the
## weapon line is rebuilt when a signal of the unit says something changed (weapon, state, ammunition), not every frame;
## the ring around the reticle is redrawn each frame only while it moves (a draw, a winding, an aim).

## The colours are opaque: the whole reticle (plus, ring of the draw, cross of the blocked shot, with their outlines) is drawn as one
## picture whose opacity is `RangedHudStyle.reticle_opacity`, so that the parts of it that overlap do not show through each other.
const REST_COLOR := Color(1.0, 1.0, 1.0, 1.0)
const TIRED_COLOR := Color(1.0, 0.62, 0.2, 1.0)
const FULL_COLOR := Color(0.55, 0.95, 0.5, 1.0)
const SHADOW := Color(0.0, 0.0, 0.0, 0.9)
## The arrow cannot go where the reticle is (something it cannot pass lies between the bow and that point, which the camera
## sees past): the plus becomes a cross with a thick dark outline (the look is in this resource).
const STYLE_PATH := "res://game/data/ui/ranged_hud_style.tres"

var style: RangedHudStyle = load(STYLE_PATH) as RangedHudStyle
var unit: Unit
## Replaces the preference (tests, screenshots): null follows PlayerPreferences.
var force_reticle: Variant = null

## Half the side (pixels) of the square the reticle is drawn in: the ring of the draw is 33 px, the cross a little less.
const CANVAS_HALF := 64.0

var _group: CanvasGroup
var _canvas: Control
var _label: Label
var _text_dirty: bool = true
var _redraw: bool = true


func _ready() -> void:
	layer = 5
	# The reticle is drawn in a square around the centre of the screen, in a group that is blended as a whole (a see-through reticle).
	_group = CanvasGroup.new()
	_group.modulate = Color(1.0, 1.0, 1.0, style.reticle_opacity)
	add_child(_group)
	_canvas = Control.new()
	_canvas.position = Vector2(-CANVAS_HALF, -CANVAS_HALF)
	_canvas.size = Vector2(CANVAS_HALF, CANVAS_HALF) * 2.0
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_reticle)
	_group.add_child(_canvas)
	_centre_group()
	get_viewport().size_changed.connect(_centre_group)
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


## The group sits at the centre of the window (a Node2D: nothing anchors it).
func _centre_group() -> void:
	_group.position = get_viewport().get_visible_rect().size * 0.5


func bind(target: Unit) -> void:
	if unit != null and is_instance_valid(unit):
		for source: Signal in _sources(unit):
			if source.is_connected(_on_unit_changed):
				source.disconnect(_on_unit_changed)
	unit = target
	_text_dirty = true
	_redraw = true
	if unit != null:
		for source: Signal in _sources(unit):
			source.connect(_on_unit_changed)


## The signals of the unit after which the weapon line may read differently.
func _sources(target: Unit) -> Array[Signal]:
	return [target.weapon_slot_changed, target.ranged_state_changed, target.ammo_changed, target.reload_finished,
			target.reload_interrupted, target.ranged_dry, target.arrow_nocked, target.draw_cancelled, target.died]


func _on_unit_changed(..._args: Array) -> void:
	_text_dirty = true
	_redraw = true


func reticle_enabled() -> bool:
	if force_reticle != null:
		return bool(force_reticle)
	return PlayerPreferences.current().show_reticle


## True while the reticle says "blocked": the aim is held, the camera of the local player sees a point that the arrow cannot reach
## (PlayerController.aim_blocked, worked out with the command: the camera over the shoulder sees past a low wall or a pillar at the bow).
func reticle_blocked() -> bool:
	if unit == null or not is_instance_valid(unit) or not unit.ranged.is_aiming:
		return false
	var player := unit.controller as PlayerController
	return player != null and player.aim_blocked


## The colour of the reticle: the colour of the rest, the one of the style when the arrow cannot go where it is (a cross, with an outline).
func reticle_color() -> Color:
	return style.blocked_color if reticle_blocked() else REST_COLOR


## The opacity the reticle is blended with (RangedHudStyle.reticle_opacity).
func reticle_opacity() -> float:
	return _group.modulate.a if _group != null else style.reticle_opacity


## The text of the weapon line (also what the tests read).
func status_text() -> String:
	if unit == null or not is_instance_valid(unit):
		return ""
	var data := unit.equipment.active_ranged()
	if data == null:
		return ""
	var ranged := unit.ranged
	var line := "%s   %d %s" % [data.display_name, ranged.ammo_left(), data.ammo_name]
	if ranged.state == UnitRanged.State.SWAPPING:
		line += "\nchanging weapon"
	elif ranged.state == UnitRanged.State.NOCKING:
		line += "\nnocking"
	elif data.is_crossbow():
		if ranged.state == UnitRanged.State.RELOADING:
			line += "\nreloading"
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
	if _text_dirty:
		_text_dirty = false
		_label.text = status_text()
	var moving := unit != null and is_instance_valid(unit) and (unit.ranged.state == UnitRanged.State.DRAWING \
			or unit.ranged.state == UnitRanged.State.HELD or unit.ranged.state == UnitRanged.State.RELOADING or unit.ranged.is_aiming)
	if _redraw or moving:
		_redraw = false
		_canvas.queue_redraw()


func _draw_reticle() -> void:
	if unit == null or not is_instance_valid(unit) or unit.is_dead:
		return
	var data := unit.equipment.active_ranged()
	if data == null:
		return
	var ranged := unit.ranged
	var centre := Vector2(CANVAS_HALF, CANVAS_HALF) # (the centre of the square the reticle is drawn in)
	var aim := 1.0 if ranged.is_aiming else 0.0
	if reticle_enabled():
		var gap := 7.0 + 5.0 * (1.0 - aim)
		var arm := 10.0
		var blocked := reticle_blocked()
		var colour := reticle_color()
		# A plus; a cross (the same arms turned by 45 degrees, with a thick dark outline) when the arrow cannot go to the point.
		var directions: Array[Vector2] = [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]
		if blocked:
			directions = [Vector2(-1, -1).normalized(), Vector2(1, -1).normalized(), Vector2(-1, 1).normalized(), Vector2(1, 1).normalized()]
			# the outline first (wider, dark), then the arms and the dot on it
			var outline := style.blocked_arm_width + 2.0 * style.blocked_outline_width
			for direction: Vector2 in directions:
				_canvas.draw_line(centre + direction * (gap - style.blocked_outline_width), centre + direction * (gap + arm + style.blocked_outline_width), style.blocked_outline_color, outline)
			_canvas.draw_circle(centre, 1.8 + style.blocked_outline_width, style.blocked_outline_color)
			for direction: Vector2 in directions:
				_canvas.draw_line(centre + direction * gap, centre + direction * (gap + arm), colour, style.blocked_arm_width)
			_canvas.draw_circle(centre, 1.8, colour)
		else:
			for direction: Vector2 in directions:
				_canvas.draw_line(centre + direction * gap + Vector2(1, 1), centre + direction * (gap + arm) + Vector2(1, 1), SHADOW, 4.0)
				_canvas.draw_line(centre + direction * gap, centre + direction * (gap + arm), colour, 2.0)
			_canvas.draw_circle(centre, 1.8, colour)
	var drawing := ranged.state == UnitRanged.State.DRAWING or ranged.state == UnitRanged.State.HELD
	if drawing:
		var colour := FULL_COLOR if ranged.tension >= 1.0 else REST_COLOR
		if ranged.state == UnitRanged.State.HELD and ranged.hold_ticks > data.hold_free_ticks:
			colour = TIRED_COLOR.lerp(FULL_COLOR, clampf(1.0 - float(ranged.hold_ticks - data.hold_free_ticks) / float(maxi(data.hold_tired_fade_ticks, 1)), 0.0, 1.0))
		_canvas.draw_arc(centre, 30.0, -PI * 0.5, -PI * 0.5 + TAU * ranged.tension, 48, SHADOW, 5.0, true)
		_canvas.draw_arc(centre, 30.0, -PI * 0.5, -PI * 0.5 + TAU * ranged.tension, 48, colour, 3.0, true)
	elif data.is_crossbow() and ranged.state == UnitRanged.State.RELOADING:
		_canvas.draw_arc(centre, 30.0, -PI * 0.5, -PI * 0.5 + TAU * ranged.reload_progress(), 48, SHADOW, 5.0, true)
		_canvas.draw_arc(centre, 30.0, -PI * 0.5, -PI * 0.5 + TAU * ranged.reload_progress(), 48, REST_COLOR, 3.0, true)
