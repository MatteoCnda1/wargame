class_name PauseScreen
extends MenuScreen
## The pause menu, over the frozen match: resume, start again, leave for the menu, quit the game. B, Esc and the Menu button
## of the gamepad resume. It stays alive while the tree is paused (`process_mode` always).

signal resume_requested
signal restart_requested
signal menu_requested
signal quit_requested

var resume_button: Button
var restart_button: Button
var menu_button: Button
var quit_button: Button
var _caption: Label


func _build() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var scrim := Panel.new()
	scrim.theme_type_variation = GameTheme.SCRIM_PANEL
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP # no click reaches the match underneath
	add_child(scrim)
	move_child(scrim, 0)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame().add_child(centre)
	var panel := PanelContainer.new()
	panel.theme_type_variation = GameTheme.PANEL
	centre.add_child(panel)
	var column := VBoxContainer.new()
	column.custom_minimum_size = Vector2(640, 0)
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)
	var heading := make_label("Pause", GameTheme.HEADING_LABEL)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(heading)
	column.add_child(make_rule())
	_caption = make_label("", GameTheme.DIM_LABEL, true)
	_caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(_caption)
	resume_button = make_button("Reprendre", GameTheme.PRIMARY_BUTTON)
	resume_button.pressed.connect(func() -> void: resume_requested.emit())
	column.add_child(resume_button)
	restart_button = make_button("Recommencer")
	restart_button.pressed.connect(func() -> void: restart_requested.emit())
	column.add_child(restart_button)
	menu_button = make_button("Quitter vers le menu")
	menu_button.pressed.connect(func() -> void: menu_requested.emit())
	column.add_child(menu_button)
	quit_button = make_button("Quitter le jeu")
	quit_button.pressed.connect(func() -> void: quit_requested.emit())
	column.add_child(quit_button)
	first_focus = resume_button
	back_requested.connect(func() -> void: resume_requested.emit())


func describe(text: String) -> void:
	_caption.text = text


func _unhandled_input(event: InputEvent) -> void:
	# The key that opened the pause (Esc, or Menu on the gamepad) closes it: the same press must not be read twice, so the
	# pause action is taken here and nowhere else while the menu is up.
	if is_visible_in_tree() and event.is_action_pressed(&"pause_menu") and not event.is_echo():
		get_viewport().set_input_as_handled()
		resume_requested.emit()
		return
	super(event)
