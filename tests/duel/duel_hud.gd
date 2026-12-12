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
	_help = _label(root, Vector2(20, 0))
	_help.anchor_top = 1.0
	_help.anchor_bottom = 1.0
	_help.offset_top = -190
	_help.offset_bottom = -10
	_help.visible = show_help
	_help.text = "WASD / ZQSD  move      Shift  sprint      Space  jump      Ctrl  crouch      Caps Lock  walk/run\n" \
		+ "Left click  light attack (x3 chain), hold = heavy      Right click  block      Alt + direction  dodge\n" \
		+ "V  first / third person      F6  cycle opponent armor      F7  dummy blocks      F8  AI / dummy      F9  AI difficulty      Esc  release mouse"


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


func _process(_delta: float) -> void:
	if player == null or dummy == null:
		return
	_player_label.text = "%s  %s%s%s" % [_title(player, "PLAYER"),
		Unit.CombatState.keys()[player.combat_state],
		"  (heavy)" if player.combat_state in [Unit.CombatState.WINDUP, Unit.CombatState.ACTIVE, Unit.CombatState.RECOVERY] and player.attack_kind == Unit.AttackKind.HEAVY
				else ("  (light %d)" % (player.combo_index + 1) if player.combat_state in [Unit.CombatState.WINDUP, Unit.CombatState.ACTIVE, Unit.CombatState.RECOVERY] else ""),
		"  EXHAUSTED" if player.stamina.exhausted else ""]
	_set_bar("p_hp", player.health_value, player.health.max_value)
	_set_bar("p_st", player.stamina_value, player.stamina.max_value)
	_dummy_label.text = "%s  %s   HP %d" % [_title(dummy, "DUMMY"), Unit.CombatState.keys()[dummy.combat_state], int(ceil(dummy.health_value))]
	_player_ai.text = _ai_text(player)
	_dummy_ai.text = _ai_text(dummy)
	_set_bar("d_hp", dummy.health_value, dummy.health.max_value)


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
