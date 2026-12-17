class_name MatchHud
extends CanvasLayer
## What the player reads during a match (presentation only): his soldier's health and stamina, the soldiers left of each
## army, the clock, his Favor, a short message now and then. Minimal on purpose: the real interface is phase 9's. It is
## driven by signals (the unit's `health_changed`, `stamina_changed`, `favor_changed`, the rules' `counts_changed` and
## `second_elapsed`), not by polling; each is read once when it is bound, because signals do not replay.

const PALETTE_PATH: String = "res://game/data/visual/army_palette.tres"

var _root: Control
var _health: ProgressBar
var _stamina: ProgressBar
var _favor: Label
var _clock: Label
var _message: Label
var _hint: Label
var _counts: Dictionary = {} # army_id -> Label
var _unit: Unit
var _rules: MatchRules
var _catalog: MatchCatalog
var _limit_seconds: int = 0
var _message_tween: Tween


func _ready() -> void:
	layer = 3


## Builds the bars and labels for these armies. `rules` gives the counts and the clock.
func setup(match_setup: MatchSetup, catalog: MatchCatalog, rules: MatchRules) -> void:
	_catalog = catalog
	_rules = rules
	_limit_seconds = match_setup.duration_seconds
	_root = Control.new()
	_root.theme = GameTheme.current()
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_root)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for side: String in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 32)
	_root.add_child(margin)
	var layout := Control.new()
	layout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	margin.add_child(layout)

	var left := PanelContainer.new()
	left.theme_type_variation = GameTheme.HUD_PANEL
	left.mouse_filter = Control.MOUSE_FILTER_IGNORE
	left.set_anchors_preset(Control.PRESET_TOP_LEFT)
	layout.add_child(left)
	var bars := VBoxContainer.new()
	bars.custom_minimum_size = Vector2(340, 0)
	bars.add_theme_constant_override("separation", 6)
	left.add_child(bars)
	_health = _bar(GameTheme.HEALTH_BAR)
	_stamina = _bar(GameTheme.STAMINA_BAR)
	bars.add_child(_caption("Santé"))
	bars.add_child(_health)
	bars.add_child(_caption("Endurance"))
	bars.add_child(_stamina)

	var centre := PanelContainer.new()
	centre.theme_type_variation = GameTheme.HUD_PANEL
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	centre.set_anchors_preset(Control.PRESET_CENTER_TOP)
	centre.grow_horizontal = Control.GROW_DIRECTION_BOTH
	layout.add_child(centre)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	centre.add_child(column)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 22)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(row)
	var palette := load(PALETTE_PATH) as ArmyPalette
	for entry: ArmySetup in match_setup.armies:
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 8)
		var swatch := ColorRect.new()
		swatch.custom_minimum_size = Vector2(18, 18)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.color = palette.color_for(entry.army_id) if palette != null else Color.WHITE
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var count := Label.new()
		count.theme_type_variation = GameTheme.HUD_LABEL
		item.add_child(swatch)
		item.add_child(count)
		row.add_child(item)
		_counts[entry.army_id] = count
	_clock = Label.new()
	_clock.theme_type_variation = GameTheme.DIM_LABEL
	_clock.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_clock)

	var right := PanelContainer.new()
	right.theme_type_variation = GameTheme.HUD_PANEL
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	layout.add_child(right)
	_favor = Label.new()
	_favor.theme_type_variation = GameTheme.HUD_LABEL
	right.add_child(_favor)

	_message = Label.new()
	_message.theme_type_variation = GameTheme.HEADING_LABEL
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_message.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_message.position.y = 150.0
	_message.modulate.a = 0.0
	_message.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layout.add_child(_message)

	_hint = Label.new()
	_hint.theme_type_variation = GameTheme.DIM_LABEL
	_hint.set_anchors_preset(Control.PRESET_BOTTOM_LEFT)
	_hint.grow_vertical = Control.GROW_DIRECTION_BEGIN
	layout.add_child(_hint)
	var devices := get_tree().root.get_node_or_null("InputDevices") as InputDeviceService
	_set_hint(devices.last_device if devices != null else InputDeviceService.Device.KEYBOARD_MOUSE)
	if devices != null:
		devices.device_changed.connect(func(device: int) -> void: _set_hint(device))

	rules.counts_changed.connect(_on_counts)
	rules.second_elapsed.connect(_on_second)
	_on_counts(rules.alive_by_army())
	_on_second(rules.elapsed_ticks / Unit.TICK_RATE)


## The soldier whose health, stamina and Favor are shown: the one the player plays (changes at a takeover).
func bind(unit: Unit) -> void:
	if _unit != null and is_instance_valid(_unit):
		_unit.health_changed.disconnect(_on_health)
		_unit.stamina_changed.disconnect(_on_stamina)
		_unit.favor_changed.disconnect(_on_favor)
	_unit = unit
	if unit == null:
		return
	unit.health_changed.connect(_on_health)
	unit.stamina_changed.connect(_on_stamina)
	unit.favor_changed.connect(_on_favor)
	_on_health(unit.health_value, unit.health.max_value)
	_on_stamina(unit.stamina_value, unit.stamina.max_value)
	_on_favor(unit.favor.value, 0.0, 0)


## A short line in the middle of the top of the screen.
func show_message(text: String, seconds: float) -> void:
	_message.text = text
	if _message_tween != null:
		_message_tween.kill()
	_message.modulate.a = 1.0
	_message_tween = create_tween()
	_message_tween.tween_interval(seconds)
	_message_tween.tween_property(_message, "modulate:a", 0.0, 0.6)


func message_text() -> String:
	return _message.text if _message.modulate.a > 0.01 else ""


func _bar(variation: StringName) -> ProgressBar:
	var bar := ProgressBar.new()
	bar.theme_type_variation = variation
	bar.show_percentage = false
	bar.custom_minimum_size = Vector2(0, 18)
	bar.max_value = 100.0
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return bar


func _caption(text: String) -> Label:
	var label := Label.new()
	label.theme_type_variation = GameTheme.DIM_LABEL
	label.text = text
	return label


func _set_hint(device: int) -> void:
	if device == InputDeviceService.Device.GAMEPAD:
		_hint.text = "Menu : pause   ·   Affichage : vue tactique"
	else:
		_hint.text = "Échap : pause   ·   Tab : vue tactique"


func _on_health(value: float, max_value: float) -> void:
	_health.max_value = max_value
	_health.value = value


func _on_stamina(value: float, max_value: float) -> void:
	_stamina.max_value = max_value
	_stamina.value = value


func _on_favor(value: float, _delta: float, _reason: int) -> void:
	var tier: int = _unit.favor.tier if _unit != null else 0
	_favor.text = "Faveur %d  ·  palier %d" % [int(value), tier]


func _on_counts(alive: Dictionary) -> void:
	for army_id: int in _counts.keys():
		(_counts[army_id] as Label).text = "%s  %d" % [_catalog.army_name(army_id), int(alive.get(army_id, 0))]


func _on_second(seconds: int) -> void:
	if _limit_seconds > 0:
		var left: int = maxi(_limit_seconds - seconds, 0)
		# A rule of the end of time that goes on fighting (TECH 5.12, lot « sudden-death ») leaves the match running at 0:00.
		_clock.text = "Il reste %d:%02d" % [left / 60, left % 60] if left > 0 else "Temps écoulé"
	else:
		_clock.text = "%d:%02d" % [seconds / 60, seconds % 60]
