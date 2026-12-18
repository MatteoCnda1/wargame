class_name BindHud
extends CanvasLayer
## What the fighter reads while two blades are bound (docs/TECH.md 5.13, presentation only): a thin ring round the centre of the screen
## that empties with the time left to choose, and the choices of the cycle (three keys, and holding, which is to press nothing) with the keys the player has set (never a hint of which one wins: no
## aid). The ring is dim while the iron is still being read (nothing is resolved before `bind_read_ticks`); once the player has chosen, the ring runs
## to the latest moment the bind can be resolved (his choice plus the grace) and the text names his choice. Nothing of the other fighter's choice
## or timing is read. It shows on `bind_started` and goes on `bind_ended`; it reads the unit and never writes to it.

const RING_RADIUS := 46.0
const RING_COLOR := Color(1.0, 1.0, 1.0, 0.7)
const RING_DIM := Color(1.0, 1.0, 1.0, 0.3)
const SHADOW := Color(0.0, 0.0, 0.0, 0.8)
const ACTIONS: Array[StringName] = [&"bind_force", &"bind_disengage", &"bind_break"]
const NAMES: Array[String] = ["Forcer", "Se dégager", "Rompre"]
## Holding is a choice of the cycle (it beats a disengagement) but has no key: it is what a fighter does by pressing nothing.
const HOLD_TEXT := "Tenir : ne rien presser"

var unit: Unit
var _canvas: Control
var _label: Label
var _fraction: float = 1.0
var _reading: bool = true
var _chosen: int = Bind.Choice.NONE


func _ready() -> void:
	layer = 5
	visible = false
	_canvas = Control.new()
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.draw.connect(_draw_ring)
	add_child(_canvas)
	_label = Label.new()
	_label.set_anchors_preset(Control.PRESET_CENTER)
	_label.position = Vector2(-340.0, 70.0)
	_label.size = Vector2(680.0, 40.0)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", 18)
	_label.add_theme_color_override("font_color", Color.WHITE)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 5)
	add_child(_label)
	set_process(false)


func bind(target: Unit) -> void:
	if unit != null and is_instance_valid(unit):
		if unit.bind_started.is_connected(_on_bind_started):
			unit.bind_started.disconnect(_on_bind_started)
		if unit.bind_ended.is_connected(_on_bind_ended):
			unit.bind_ended.disconnect(_on_bind_ended)
	unit = target
	visible = false
	set_process(false)
	if unit != null:
		unit.bind_started.connect(_on_bind_started)
		unit.bind_ended.connect(_on_bind_ended)


## The text under the ring: each action with the first key bound to it, as the InputMap says.
func actions_text() -> String:
	var parts: PackedStringArray = []
	for i: int in ACTIONS.size():
		var key := "?"
		for event: InputEvent in InputMap.action_get_events(ACTIONS[i]) if InputMap.has_action(ACTIONS[i]) else []:
			key = event.as_text().get_slice(" (", 0)
			break
		parts.append("%s : %s" % [NAMES[i], key])
	parts.append(HOLD_TEXT)
	return "   ·   ".join(parts)


func _on_bind_started(_other: Unit, _point: Vector3) -> void:
	_fraction = 1.0
	_reading = true
	_chosen = Bind.Choice.NONE
	_label.text = actions_text()
	visible = true
	set_process(true)
	_canvas.queue_redraw()


func _on_bind_ended(_result: int) -> void:
	visible = false
	set_process(false)


## The fraction of the window the player still has to choose: the end of the window, or (once he has chosen) his choice plus the grace.
func fraction_left() -> float:
	var bind := unit.combat.bind
	var rules := unit.combat.parry
	var left := float(bind.ticks_left)
	var own_commit := bind.commit_a if unit == bind.a else bind.commit_b
	if own_commit >= 0:
		left = minf(left, float(rules.commit_grace_ticks - (bind.age - maxi(own_commit, rules.bind_read_ticks))))
	return clampf(left / maxf(float(rules.bind_window_ticks), 1.0), 0.0, 1.0)


func _process(_delta: float) -> void:
	if unit == null or not is_instance_valid(unit) or unit.combat == null or unit.combat.bind == null:
		return
	var bind := unit.combat.bind
	var left := fraction_left()
	var reading := bind.age < unit.combat.parry.bind_read_ticks
	var chosen := bind.choice_a if unit == bind.a else bind.choice_b
	if chosen != _chosen:
		_chosen = chosen
		_label.text = NAMES[chosen - 1] if chosen > Bind.Choice.NONE else actions_text()
	if not is_equal_approx(left, _fraction) or reading != _reading:
		_fraction = left
		_reading = reading
		_canvas.queue_redraw()


func _draw_ring() -> void:
	var centre: Vector2 = _canvas.size * 0.5
	_canvas.draw_arc(centre, RING_RADIUS, -PI * 0.5, -PI * 0.5 + TAU * _fraction, 48, SHADOW, 5.0, true)
	_canvas.draw_arc(centre, RING_RADIUS, -PI * 0.5, -PI * 0.5 + TAU * _fraction, 48, RING_DIM if _reading else RING_COLOR, 2.5, true)
