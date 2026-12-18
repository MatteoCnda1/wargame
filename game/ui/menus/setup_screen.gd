class_name SetupScreen
extends MenuScreen
## The settings of a match: the map, the seed, the two armies, their size, the difficulty of the AI and the length. It edits a
## `MatchSetup` (the draft) and, on "Lancer la partie", hands a copy to the game flow. The rows and their choices come from the
## mode and the catalog; a row with a single choice is not shown. The panel on the right says what the choices mean.

signal launch_requested(setup: MatchSetup)

var draft: MatchSetup
var mode: ModeData
var rows: Dictionary = {} # key -> OptionSelector or SeedSelector
var launch_button: Button
var back_button: Button
var vignette: Vignette
var _heading: Label
var _rows_box: VBoxContainer
var _summary: VBoxContainer
var _status: Label
var _map_choices: Array[MapData] = []
var _end_rule_choices: Array[EndRuleData] = []
var _player_choices: Array[StringName] = []
var _enemy_choices: Array[StringName] = []
var _difficulties: Array[DifficultyData] = []


func _build() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 16)
	frame().add_child(root)
	_heading = make_header("Réglages de la partie", root)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 44)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	var left := VBoxContainer.new()
	left.add_theme_constant_override("separation", 12)
	left.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	left.size_flags_stretch_ratio = 1.15
	body.add_child(left)
	_rows_box = VBoxContainer.new()
	_rows_box.add_theme_constant_override("separation", 4)
	left.add_child(_rows_box)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 8)
	left.add_child(spacer)
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 20)
	left.add_child(buttons)
	launch_button = make_button("Lancer la partie", GameTheme.PRIMARY_BUTTON)
	launch_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	launch_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	launch_button.pressed.connect(_on_launch)
	buttons.add_child(launch_button)
	back_button = make_button("Retour")
	back_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	back_button.custom_minimum_size = Vector2(220, 0)
	back_button.pressed.connect(func() -> void: back_requested.emit())
	buttons.add_child(back_button)
	var panel := PanelContainer.new()
	panel.theme_type_variation = GameTheme.PANEL
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	body.add_child(panel)
	var side := VBoxContainer.new()
	side.add_theme_constant_override("separation", 14)
	panel.add_child(side)
	vignette = Vignette.make(640)
	vignette.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	side.add_child(vignette)
	_summary = VBoxContainer.new()
	_summary.add_theme_constant_override("separation", 8)
	side.add_child(_summary)
	_status = make_label("", GameTheme.DIM_LABEL, true)
	left.add_child(_status)
	first_focus = launch_button


## Fills the rows for `mode_id`. `previous` (the setup of the match that was just played) is the starting point when it is
## of the same mode: the settings come back as they were; otherwise every default of the mode.
func show_mode(mode_id: StringName, previous: MatchSetup = null) -> void:
	mode = catalog.mode(mode_id)
	if mode == null:
		return
	if previous != null and previous.mode_id == mode_id:
		draft = previous.copy()
	else:
		draft = catalog.default_setup(mode_id, _fresh_seed())
	_heading.text = "Réglages — %s" % mode.display_name
	for child: Node in _rows_box.get_children():
		_rows_box.remove_child(child)
		child.free()
	rows.clear()
	_map_choices = catalog.maps_for(mode)
	_player_choices = mode.player_template_ids
	_enemy_choices = mode.enemy_template_ids
	_difficulties = catalog.difficulties

	var maps := OptionSelector.new()
	var labels := PackedStringArray()
	var enabled: Array[bool] = []
	for map: MapData in _map_choices:
		labels.append(map.display_name)
		enabled.append(map.available)
	maps.set_options(labels, enabled, PackedStringArray(), _index_of_map(draft.map_id))
	maps.changed.connect(func(_i: int) -> void: _read_rows())
	_add_row("map", "Carte", maps)

	var seed_row := SeedSelector.new()
	seed_row.set_value(draft.rng_seed)
	seed_row.changed.connect(func(_v: int) -> void: _read_rows())
	_add_row("seed", "Graine", seed_row)

	_add_template_row("player", "Votre armée", _player_choices, draft.armies[0].template_id)
	_add_template_row("enemy", "Armée adverse", _enemy_choices, draft.armies[1].template_id if draft.armies.size() > 1 else &"")

	if mode.army_sizes.size() > 1:
		var sizes := OptionSelector.new()
		var size_labels := PackedStringArray()
		var current: int = 0
		for i: int in mode.army_sizes.size():
			size_labels.append("%d soldats" % mode.army_sizes[i])
			if mode.army_sizes[i] == draft.armies[0].size:
				current = i
		sizes.set_options(size_labels, [], PackedStringArray(), current)
		sizes.changed.connect(func(_i: int) -> void: _read_rows())
		_add_row("size", "Soldats par armée", sizes)

	var levels := OptionSelector.new()
	var level_labels := PackedStringArray()
	var level_index: int = 0
	for i: int in _difficulties.size():
		level_labels.append(_difficulties[i].display_name)
		if _difficulties[i].id == draft.difficulty_id:
			level_index = i
	levels.set_options(level_labels, [], PackedStringArray(), level_index)
	levels.changed.connect(func(_i: int) -> void: _read_rows())
	_add_row("difficulty", "Difficulté de l'IA", levels)

	if mode.durations_seconds.size() > 1:
		var lengths := OptionSelector.new()
		var length_labels := PackedStringArray()
		var length_index: int = 0
		for i: int in mode.durations_seconds.size():
			length_labels.append(duration_text(mode.durations_seconds[i]))
			if mode.durations_seconds[i] == draft.duration_seconds:
				length_index = i
		lengths.set_options(length_labels, [], PackedStringArray(), length_index)
		lengths.changed.connect(func(_i: int) -> void: _read_rows())
		_add_row("duration", "Durée", lengths)

	if mode.end_rule_ids.size() > 1:
		var rules_row := OptionSelector.new()
		var rule_labels := PackedStringArray()
		var rule_enabled: Array[bool] = []
		var rule_index: int = 0
		_end_rule_choices.clear()
		for rule_id: StringName in mode.end_rule_ids:
			var rule := catalog.end_rule(rule_id)
			if rule == null:
				continue
			if rule_id == draft.end_rule:
				rule_index = _end_rule_choices.size()
			_end_rule_choices.append(rule)
			rule_labels.append(rule.display_name)
			rule_enabled.append(rule.available)
		rules_row.set_options(rule_labels, rule_enabled, PackedStringArray(), rule_index)
		rules_row.changed.connect(func(_i: int) -> void: _read_rows())
		_add_row("end_rule", "Quand le temps est écoulé", rules_row)

	first_focus = launch_button
	_wire_neighbours()
	_read_rows()


static func duration_text(seconds: int) -> String:
	if seconds <= 0:
		return "Sans limite"
	if seconds % 60 == 0:
		return "%d minutes" % (seconds / 60)
	return "%d secondes" % seconds


func _fresh_seed() -> int:
	var generator := RandomNumberGenerator.new()
	generator.randomize()
	return generator.randi_range(0, MatchSetup.MAX_SEED)


func _index_of_map(map_id: StringName) -> int:
	for i: int in _map_choices.size():
		if _map_choices[i].id == map_id:
			return i
	return 0


func _add_template_row(key: String, caption: String, ids: Array[StringName], current: StringName) -> void:
	if ids.size() < 2:
		return
	var selector := OptionSelector.new()
	var labels := PackedStringArray()
	var selected: int = 0
	for i: int in ids.size():
		var template := catalog.army_template(ids[i])
		labels.append(template.display_name if template != null else String(ids[i]))
		if ids[i] == current:
			selected = i
	selector.set_options(labels, [], PackedStringArray(), selected)
	selector.changed.connect(func(_i: int) -> void: _read_rows())
	_add_row(key, caption, selector)


func _add_row(key: String, caption: String, selector: Button) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 20)
	var label := make_label(caption, GameTheme.DIM_LABEL)
	label.custom_minimum_size = Vector2(330, 0)
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(label)
	selector.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hover_focus(selector)
	row.add_child(selector)
	_rows_box.add_child(row)
	rows[key] = selector


## Up and down go through the rows and the buttons in the order they are shown, whatever the geometry: no row is skipped.
func _wire_neighbours() -> void:
	var chain: Array[Control] = []
	for row_node: Node in _rows_box.get_children():
		var selector := row_node.get_child(1) as Control
		chain.append(selector)
	chain.append(launch_button)
	for i: int in chain.size():
		var above := chain[i - 1] if i > 0 else chain[chain.size() - 1]
		var below := chain[i + 1] if i < chain.size() - 1 else chain[0]
		chain[i].focus_neighbor_top = chain[i].get_path_to(above)
		chain[i].focus_neighbor_bottom = chain[i].get_path_to(below)
	back_button.focus_neighbor_top = back_button.get_path_to(chain[chain.size() - 2] if chain.size() > 1 else launch_button)
	back_button.focus_neighbor_bottom = back_button.get_path_to(chain[0])
	launch_button.focus_neighbor_right = launch_button.get_path_to(back_button)
	back_button.focus_neighbor_left = back_button.get_path_to(launch_button)
	launch_button.focus_neighbor_left = launch_button.get_path_to(back_button)
	back_button.focus_neighbor_right = back_button.get_path_to(launch_button)


func status_text() -> String:
	return _status.text


## A line under the buttons (a match that could not start says why).
func show_notice(text: String) -> void:
	_status.text = text


## Rows -> draft, then the panel.
func _read_rows() -> void:
	if draft == null:
		return
	var maps := rows.get("map") as OptionSelector
	if maps != null and maps.index < _map_choices.size():
		draft.map_id = _map_choices[maps.index].id
	var seed_row := rows.get("seed") as SeedSelector
	if seed_row != null:
		draft.rng_seed = seed_row.value
	var size: int = mode.default_army_size
	var sizes := rows.get("size") as OptionSelector
	if sizes != null:
		size = mode.army_sizes[sizes.index]
	elif draft.armies.size() > 0:
		size = draft.armies[0].size
	var player := rows.get("player") as OptionSelector
	var enemy := rows.get("enemy") as OptionSelector
	for i: int in draft.armies.size():
		var entry := draft.armies[i]
		entry.size = size
		if i == 0 and player != null:
			entry.template_id = _player_choices[player.index]
		elif i > 0 and enemy != null:
			entry.template_id = _enemy_choices[enemy.index]
	var levels := rows.get("difficulty") as OptionSelector
	if levels != null and levels.index < _difficulties.size():
		draft.difficulty_id = _difficulties[levels.index].id
	var lengths := rows.get("duration") as OptionSelector
	if lengths != null:
		draft.duration_seconds = mode.durations_seconds[lengths.index]
	var end_rules_row := rows.get("end_rule") as OptionSelector
	if end_rules_row != null and end_rules_row.index < _end_rule_choices.size():
		draft.end_rule = _end_rule_choices[end_rules_row.index].id
	_update_summary()


func _update_summary() -> void:
	for child: Node in _summary.get_children():
		_summary.remove_child(child)
		child.free()
	var map := catalog.map(draft.map_id)
	vignette.show_place(draft.map_id if map != null and map.available else &"", map.display_name if map != null else mode.display_name)
	if map != null:
		_summary.add_child(make_label(map.description if map.available else "À venir. %s" % map.coming_soon, GameTheme.DIM_LABEL, true))
	for entry: ArmySetup in draft.armies:
		var template := catalog.army_template(entry.template_id)
		if template == null:
			continue
		var owner_text := "Vous" if entry.is_human() else "Adversaire"
		_summary.add_child(make_label("%s : %s" % [owner_text, template.display_name], GameTheme.HUD_LABEL, true))
		if entry.size > 1:
			_summary.add_child(make_label(template.describe(entry.size), GameTheme.DIM_LABEL, true))
		else:
			_summary.add_child(make_label(template.description, GameTheme.DIM_LABEL, true))
	_summary.add_child(make_label("Même graine, même partie : %d" % draft.rng_seed, GameTheme.DIM_LABEL, true))
	var rule := catalog.end_rule(draft.end_rule)
	if rule != null and draft.duration_seconds > 0 and mode.end_rule_ids.size() > 1:
		_summary.add_child(make_label("Temps écoulé : %s. %s" % [rule.display_name, rule.description if rule.available else "À venir. %s" % rule.coming_soon], GameTheme.DIM_LABEL, true))
	var playable := is_launchable()
	launch_button.theme_type_variation = GameTheme.PRIMARY_BUTTON if playable else GameTheme.UNAVAILABLE_BUTTON
	_status.text = "" if playable else _unavailable_text()


## False when the map or the end rule chosen is listed but cannot be used yet.
func is_launchable() -> bool:
	if draft == null:
		return false
	var map := catalog.map(draft.map_id)
	var rule := catalog.end_rule(draft.end_rule)
	return map != null and map.available and rule != null and rule.available


func _unavailable_text() -> String:
	var rule := catalog.end_rule(draft.end_rule)
	if rule != null and not rule.available:
		return "Cette règle de fin n'est pas encore disponible : choisissez-en une autre."
	return "Cette carte n'est pas encore disponible : choisissez-en une autre."


func _on_launch() -> void:
	if draft == null:
		return
	if not is_launchable():
		_status.text = _unavailable_text()
		return
	launch_requested.emit(draft.copy())
