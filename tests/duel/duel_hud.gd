class_name DuelHud
extends CanvasLayer
## Minimal HUD of the duel scenes: health / stamina bars, combat state, help text.

var player: Unit
var dummy: Unit
var rig: UnitCameraRig

var _player_label: Label
var _dummy_label: Label
var _help: Label
var _player_ai: Label
var _dummy_ai: Label
var _bars: Dictionary = {}
## Damage texts of impacts too close to the camera for a world label: one line per hit, stacked.
const MAX_HIT_LINES: int = 4
const HIT_LINE_SECONDS: float = 1.0
var _hit_box: VBoxContainer
var _shown_exhausted: bool = false


func setup(player_unit: Unit, dummy_unit: Unit, camera_rig: UnitCameraRig, show_help: bool) -> void:
	player = player_unit
	dummy = dummy_unit
	rig = camera_rig
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)
	_player_label = _label(root, Vector2(20, 14))
	_bars["p_hp"] = _bar(root, Vector2(20, 62), Color(0.8, 0.2, 0.2))
	_bars["p_st"] = _bar(root, Vector2(20, 86), Color(0.9, 0.75, 0.2))
	_dummy_label = _label(root, Vector2(0, 14))
	_dummy_label.anchor_left = 1.0
	_dummy_label.anchor_right = 1.0
	_dummy_label.offset_left = -300
	_dummy_label.offset_right = -20
	_dummy_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_bars["d_hp"] = _bar(root, Vector2(0, 62), Color(0.8, 0.2, 0.2))
	var d_hp := _bars["d_hp"] as ProgressBar
	d_hp.anchor_left = 1.0
	d_hp.anchor_right = 1.0
	d_hp.offset_left = -300
	d_hp.offset_right = -20
	_player_ai = _label(root, Vector2(20, 112))
	_player_ai.add_theme_font_size_override("font_size", 13)
	_dummy_ai = _label(root, Vector2(0, 88))
	_dummy_ai.add_theme_font_size_override("font_size", 13)
	_dummy_ai.anchor_left = 1.0
	_dummy_ai.anchor_right = 1.0
	_dummy_ai.offset_left = -520
	_dummy_ai.offset_right = -20
	_dummy_ai.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_hit_box = VBoxContainer.new()
	_hit_box.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_hit_box.anchor_left = 0.5
	_hit_box.anchor_right = 0.5
	_hit_box.offset_left = -150
	_hit_box.offset_right = 150
	_hit_box.offset_top = 120
	_hit_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(_hit_box)
	_help = _label(root, Vector2(20, 0))
	_help.anchor_top = 1.0
	_help.anchor_bottom = 1.0
	_help.offset_top = -190
	_help.offset_bottom = -10
	_help.visible = show_help
	# Keep the help clear of the gamepad drawing of the demo (bottom right): wrap long lines.
	_help.anchor_right = 1.0
	_help.offset_right = -410
	_help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_help.text = _help_text(InputDeviceService.Device.KEYBOARD_MOUSE)
	# The help follows the last used device (the same signal will drive the on-screen prompts later).
	var devices := get_tree().root.get_node_or_null("InputDevices") as InputDeviceService
	if devices != null:
		devices.device_changed.connect(func(device: int) -> void: _help.text = _help_text(device as InputDeviceService.Device))
		_help.text = _help_text(devices.last_device)
	for unit: Unit in [player, dummy]:
		_connect_unit(unit)
	_refresh_all()


func _help_text(device: InputDeviceService.Device) -> String:
	if device == InputDeviceService.Device.GAMEPAD:
		return "Left stick  move (the tilt sets the pace)      Right stick  camera      L3  sprint      A  jump      R3  crouch\n" \
			+ "RT  light attack (x3 chain), hold = heavy      LT  block      B + left stick  dodge\n" \
			+ "Y  first / third person      Start  release / recapture mouse      F6 to F10  debug keys (keyboard only)"
	return "WASD / ZQSD  move      Shift  sprint      Space  jump      Ctrl  crouch      Caps Lock  walk/run\n" \
		+ "Left click  light attack (x3 chain), hold = heavy      Right click  block      Alt + direction  dodge\n" \
		+ "V  first / third person      F6  cycle opponent armor      F7  dummy blocks      F8  AI / dummy      F9  AI difficulty      F10  first person guard (shield up / edge under the eyes)      Esc  release mouse"


## Damage text above the crosshair, for impacts too close to the camera for a world label. Each
## hit gets its own line under the previous ones (at most MAX_HIT_LINES: the oldest goes first), so
## two close blows never print on top of each other.
func show_hit_text(text: String, color: Color) -> void:
	var line := Label.new()
	line.text = text
	line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	line.add_theme_color_override("font_color", color)
	line.add_theme_color_override("font_outline_color", Color.BLACK)
	line.add_theme_constant_override("outline_size", 6)
	line.add_theme_font_size_override("font_size", 30)
	_hit_box.add_child(line)
	while _hit_box.get_child_count() > MAX_HIT_LINES:
		var oldest := _hit_box.get_child(0)
		_hit_box.remove_child(oldest)
		oldest.queue_free()
	var tween := line.create_tween()
	tween.tween_property(line, "modulate:a", 0.0, 0.7).set_delay(HIT_LINE_SECONDS - 0.7)
	tween.tween_callback(line.queue_free)


## Number of damage lines currently shown (tests).
func hit_line_count() -> int:
	var count := 0
	for child: Node in _hit_box.get_children():
		if not child.is_queued_for_deletion():
			count += 1
	return count


## The damage lines, top to bottom (tests).
func hit_lines() -> Array[Label]:
	var lines: Array[Label] = []
	for child: Node in _hit_box.get_children():
		if not child.is_queued_for_deletion():
			lines.append(child as Label)
	return lines


func _label(parent: Control, pos: Vector2) -> Label:
	var label := Label.new()
	label.position = pos
	label.add_theme_color_override("font_color", Color.WHITE)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	label.add_theme_constant_override("outline_size", 6)
	label.add_theme_font_size_override("font_size", 16)
	parent.add_child(label)
	return label


func _bar(parent: Control, pos: Vector2, color: Color) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.position = pos
	bar.size = Vector2(280, 18)
	bar.show_percentage = false
	var fill := StyleBoxFlat.new()
	fill.bg_color = color
	bar.add_theme_stylebox_override("fill", fill)
	parent.add_child(bar)
	return bar


## The HUD reacts to the units' signals; nothing asks them anything every frame. Texts are rebuilt when
## the combat state, the controller or the exhaustion changes, bars when health or stamina change.
## (The AI debug line follows the AI's intent and the combat state; it is a debug aid, not a gauge.)
func _connect_unit(unit: Unit) -> void:
	unit.combat_state_changed.connect(func(_state: Unit.CombatState) -> void: _refresh_text(unit))
	unit.attack_upgraded.connect(func(_kind: Unit.AttackKind) -> void: _refresh_text(unit))
	unit.exhausted.connect(func() -> void: _refresh_text(unit))
	unit.controller_changed.connect(func(controller: UnitController) -> void:
		_hook_controller(unit, controller)
		_refresh_text(unit))
	unit.health_changed.connect(func(value: float, max_value: float) -> void:
		if unit == player:
			_set_bar("p_hp", value, max_value)
		else:
			_set_bar("d_hp", value, max_value)
			_refresh_text(unit))
	unit.stamina_changed.connect(func(value: float, max_value: float) -> void:
		if unit == player:
			_set_bar("p_st", value, max_value)
			if unit.stamina.exhausted != _shown_exhausted:
				_refresh_text(unit))
	_hook_controller(unit, unit.controller)


## Follows the intent of an AI controller (it changes without the combat state changing).
func _hook_controller(unit: Unit, controller: UnitController) -> void:
	var ai := controller as DuelAIController
	if ai == null:
		return
	var handler := _on_intent_changed.bind(unit)
	if not ai.intent_changed.is_connected(handler):
		ai.intent_changed.connect(handler)


func _on_intent_changed(_intent: int, unit: Unit) -> void:
	_refresh_text(unit)


func _refresh_all() -> void:
	_refresh_text(player)
	_refresh_text(dummy)
	_set_bar("p_hp", player.health_value, player.health.max_value)
	_set_bar("p_st", player.stamina_value, player.stamina.max_value)
	_set_bar("d_hp", dummy.health_value, dummy.health.max_value)


func _refresh_text(unit: Unit) -> void:
	if unit == player:
		_shown_exhausted = player.stamina.exhausted
		_player_label.text = "%s  %s%s%s" % [_title(player, "PLAYER"),
			Unit.CombatState.keys()[player.combat_state],
			"  (heavy)" if player.combat_state in [Unit.CombatState.WINDUP, Unit.CombatState.ACTIVE, Unit.CombatState.RECOVERY] and player.attack_kind == Unit.AttackKind.HEAVY
					else ("  (light %d)" % (player.combo_index + 1) if player.combat_state in [Unit.CombatState.WINDUP, Unit.CombatState.ACTIVE, Unit.CombatState.RECOVERY] else ""),
			"  EXHAUSTED" if _shown_exhausted else ""]
		_player_ai.text = _ai_text(player)
	elif unit == dummy:
		_dummy_label.text = "%s  %s   HP %d" % [_title(dummy, "DUMMY"), Unit.CombatState.keys()[dummy.combat_state], int(ceil(dummy.health_value))]
		_dummy_ai.text = _ai_text(dummy)


## "AI (hard)" for an AI-driven unit, the fallback name otherwise.
func _title(unit: Unit, fallback: String) -> String:
	var ai := unit.controller as DuelAIController
	if ai != null and ai.difficulty != null:
		return "AI (%s)" % ai.difficulty.display_name.to_lower()
	return fallback


## Debug line of an AI-driven unit: intent, guard, reason, stamina estimate seen by the opponent.
func _ai_text(unit: Unit) -> String:
	var ai := unit.controller as DuelAIController
	if ai == null:
		return ""
	return ai.debug_text()


func _set_bar(key: String, value: float, max_value: float) -> void:
	var bar := _bars[key] as ProgressBar
	bar.max_value = max_value
	bar.value = value
