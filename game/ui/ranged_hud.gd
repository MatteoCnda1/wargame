class_name RangedHud
extends CanvasLayer
## What the archer reads on screen (presentation only): the reticle at the centre (a preference, on by default), the
## tension of the string as an arc around it, the reload of the crossbow, the weapon in the hands and what is left in
## the quiver. Reads UnitRanged and the equipment of the unit it is bound to; it never writes to them. The text of the
## weapon line is rebuilt when a signal of the unit says something changed (weapon, state, ammunition), not every frame;
## the ring around the reticle is redrawn each frame only while it moves (a draw, a winding, an aim).

## The ring of the draw and of the reload is drawn in code, in the colours of the palette of the kit (assets/ui/palette.json: `texte`, `focus`,
## `victoire`). The whole reticle (the kit's picture and the ring) sits under one node whose opacity is `RangedHudStyle.reticle_opacity`.
## (Not a CanvasGroup: its off-screen buffer drew the kit's transparent picture as a white square on the first render.)
var _rest_color: Color = UiKit.color("texte")
var _tired_color: Color = UiKit.color("focus")
var _full_color: Color = UiKit.color("victoire")
const SHADOW := Color(0.0, 0.0, 0.0, 0.9)
## The arrow cannot go where the reticle is (something it cannot pass lies between the bow and that point, which the camera sees past): the
## kit's reticle becomes its "blocked" picture, a barred circle, whose shape says it (a colour is lost on a red enemy, on a banner, on dry grass).
## The reticle has no mark of the drop of the arrow and no aim assist (GDD 14).
const STYLE_PATH := "res://game/data/ui/ranged_hud_style.tres"

var style: RangedHudStyle = load(STYLE_PATH) as RangedHudStyle
var unit: Unit
## Replaces the preference (tests, screenshots): null follows PlayerPreferences.
var force_reticle: Variant = null

## Half the side (pixels) of the square the reticle is drawn in: the kit's picture at its widest and the ring of the draw (`RangedHudStyle.ring_radius`) fit in it.
const CANVAS_HALF := 72.0

# Both pictures are loaded when the HUD is made, not at the first draw of the "blocked" one in the middle of a match.
var _reticle_plain: Texture2D = UiKit.fixed("hud", "reticle")
var _reticle_barred: Texture2D = UiKit.fixed("hud", "reticle_blocked")
var _group: Node2D
var _canvas: Control
var _label: Label
var _text_dirty: bool = true
var _redraw: bool = true


func _ready() -> void:
	layer = 5
	# The reticle is drawn in a square around the centre of the screen, under a node that makes it see-through.
	_group = Node2D.new()
	_group.modulate = Color(1.0, 1.0, 1.0, style.reticle_opacity)
	add_child(_group)
	_canvas = Control.new()
	_canvas.position = Vector2(-CANVAS_HALF, -CANVAS_HALF)
	_canvas.size = Vector2(CANVAS_HALF, CANVAS_HALF) * 2.0
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS # the kit's pictures are imported with mipmaps
	_canvas.draw.connect(_draw_reticle)
	_group.add_child(_canvas)
	_centre_group()
	get_viewport().size_changed.connect(_centre_group)
	_label = Label.new()
	_label.theme = GameTheme.current()
	_label.theme_type_variation = GameTheme.HUD_LABEL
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


## The picture of the reticle: the kit's plain one, or its "blocked" one when the arrow cannot go to the point.
func reticle_texture() -> Texture2D:
	return _reticle_barred if reticle_blocked() else _reticle_plain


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
		# A little wider when the bow is not held up for aiming (the aim closes it), the same picture.
		var texture := reticle_texture()
		var scale: float = style.reticle_scale * (1.0 + style.reticle_spread * (1.0 - aim))
		var size := UiKit.fixed_size(texture) * scale
		_canvas.draw_texture_rect(texture, Rect2(centre - size * 0.5, size), false)
	var drawing := ranged.state == UnitRanged.State.DRAWING or ranged.state == UnitRanged.State.HELD
	if drawing:
		var colour := _full_color if ranged.tension >= 1.0 else _rest_color
		if ranged.state == UnitRanged.State.HELD and ranged.hold_ticks > data.hold_free_ticks:
			colour = _tired_color.lerp(_full_color, clampf(1.0 - float(ranged.hold_ticks - data.hold_free_ticks) / float(maxi(data.hold_tired_fade_ticks, 1)), 0.0, 1.0))
		_canvas.draw_arc(centre, style.ring_radius, -PI * 0.5, -PI * 0.5 + TAU * ranged.tension, 48, SHADOW, 5.0, true)
		_canvas.draw_arc(centre, style.ring_radius, -PI * 0.5, -PI * 0.5 + TAU * ranged.tension, 48, colour, 3.0, true)
	elif data.is_crossbow() and ranged.state == UnitRanged.State.RELOADING:
		_canvas.draw_arc(centre, style.ring_radius, -PI * 0.5, -PI * 0.5 + TAU * ranged.reload_progress(), 48, SHADOW, 5.0, true)
		_canvas.draw_arc(centre, style.ring_radius, -PI * 0.5, -PI * 0.5 + TAU * ranged.reload_progress(), 48, _rest_color, 3.0, true)
