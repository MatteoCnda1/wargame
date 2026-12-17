class_name MatchHud
extends CanvasLayer
## What the player reads during a match (presentation only), in the look of the developer's kit: his soldier's health and stamina in the
## riveted bars at the top left, the soldiers left of each army (their shields) and the clock at the top centre, the medallion of his
## Favor at the top right, a short message now and then. It is driven by signals (the unit's `health_changed`, `stamina_changed`,
## `favor_changed`, the rules' `counts_changed` and `second_elapsed`), not by polling; each is read once when it is bound, because
## signals do not replay.

const BAR_SIZE: Vector2 = Vector2(440, 32)
## Health under this part of the maximum turns the bar to its "low" picture.
const LOW_HEALTH: float = 0.3
const CREST_SCALE: float = 0.4
const MEDALLION_SCALE: float = 1.3
const CLOCK_ICON_SCALE: float = 0.5

var _root: Control
var _health: KitBar
var _stamina: KitBar
var _favor: Label
var _favor_tier: Label
var _medallion: TextureRect
var _clock: Label
var _message: Label
var _message_panel: PanelContainer
var _hint: Label
var _counts: Dictionary = {} # army_id -> Label
var _unit: Unit
var _rules: MatchRules
var _limit_seconds: int = 0
var _message_tween: Tween


func _ready() -> void:
	layer = 3


## Builds the bars and labels for these armies. `rules` gives the counts and the clock.
func setup(match_setup: MatchSetup, _catalog: MatchCatalog, rules: MatchRules) -> void:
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
		margin.add_theme_constant_override("margin_" + side, 36)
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
	bars.add_theme_constant_override("separation", 2)
	left.add_child(bars)
	_health = _bar(GameTheme.HEALTH_BAR, LOW_HEALTH)
	_stamina = _bar(GameTheme.STAMINA_BAR, 0.0)
	bars.add_child(_health)
	bars.add_child(_stamina)

	var centre := PanelContainer.new()
	centre.theme_type_variation = GameTheme.HUD_PANEL
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	centre.set_anchors_preset(Control.PRESET_CENTER_TOP)
	centre.grow_horizontal = Control.GROW_DIRECTION_BOTH
	layout.add_child(centre)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 2)
	centre.add_child(column)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 28)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(row)
	for entry: ArmySetup in match_setup.armies:
		var item := HBoxContainer.new()
		item.add_theme_constant_override("separation", 10)
		var crest := UiKit.picture(UiKit.crest(entry.army_id), CREST_SCALE)
		crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var count := Label.new()
		count.theme_type_variation = GameTheme.HUD_LABEL
		count.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		item.add_child(crest)
		item.add_child(count)
		row.add_child(item)
		_counts[entry.army_id] = count
	var clock_row := HBoxContainer.new()
	clock_row.add_theme_constant_override("separation", 8)
	clock_row.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_child(clock_row)
	clock_row.add_child(UiKit.picture(UiKit.fixed("hud", "time"), CLOCK_ICON_SCALE))
	_clock = Label.new()
	_clock.theme_type_variation = GameTheme.DIM_LABEL
	_clock.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	clock_row.add_child(_clock)

	var right := PanelContainer.new()
	right.theme_type_variation = GameTheme.HUD_PANEL
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	right.grow_horizontal = Control.GROW_DIRECTION_BEGIN
	layout.add_child(right)
	var favor_row := HBoxContainer.new()
	favor_row.add_theme_constant_override("separation", 14)
	right.add_child(favor_row)
	_medallion = UiKit.picture(UiKit.favor_tier(0), MEDALLION_SCALE)
	_medallion.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	favor_row.add_child(_medallion)
	var favor_text := VBoxContainer.new()
	favor_text.add_theme_constant_override("separation", 0)
	favor_text.alignment = BoxContainer.ALIGNMENT_CENTER
	favor_row.add_child(favor_text)
	_favor = Label.new()
	_favor.theme_type_variation = GameTheme.HUD_LABEL
	favor_text.add_child(_favor)
	_favor_tier = Label.new()
	_favor_tier.theme_type_variation = GameTheme.DIM_LABEL
	favor_text.add_child(_favor_tier)

	_message_panel = PanelContainer.new()
	_message_panel.theme_type_variation = GameTheme.MESSAGE_PANEL
	_message_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_message_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_message_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_message_panel.position.y = 170.0
	_message_panel.modulate.a = 0.0
	layout.add_child(_message_panel)
	_message = Label.new()
	_message.theme_type_variation = GameTheme.HUD_LABEL
	_message.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_message.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_message_panel.add_child(_message)

	_hint = Label.new()
	_hint.theme_type_variation = GameTheme.HINT_LABEL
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
	_message_panel.modulate.a = 1.0
	_message_tween = create_tween()
	_message_tween.tween_interval(seconds)
	_message_tween.tween_property(_message_panel, "modulate:a", 0.0, 0.6)


func message_text() -> String:
	return _message.text if _message_panel.modulate.a > 0.01 else ""


func _bar(variation: StringName, low_ratio: float) -> KitBar:
	var bar := KitBar.new()
	bar.theme_type_variation = variation
	bar.low_ratio = low_ratio
	bar.custom_minimum_size = BAR_SIZE
	bar.max_value = 100.0
	return bar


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
	_favor.text = "Faveur %d" % int(value)
	_favor_tier.text = "Palier %d" % tier if tier > 0 else "Aucun palier"
	_medallion.texture = UiKit.favor_tier(tier)


func _on_counts(alive: Dictionary) -> void:
	for army_id: int in _counts.keys():
		(_counts[army_id] as Label).text = str(int(alive.get(army_id, 0)))


func _on_second(seconds: int) -> void:
	if _limit_seconds > 0:
		var left: int = maxi(_limit_seconds - seconds, 0)
		# A rule of the end of time that goes on fighting (TECH 5.13, lot « sudden-death ») leaves the match running at 0:00.
		_clock.text = "Il reste %d:%02d" % [left / 60, left % 60] if left > 0 else "Temps écoulé"
	else:
		_clock.text = "%d:%02d" % [seconds / 60, seconds % 60]
