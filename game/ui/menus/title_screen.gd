class_name TitleScreen
extends MenuScreen
## The first screen: the name of the game and the way in. Play, options (phase 9, shown greyed), the debug scenes (when there
## are some) and quit.

signal play_pressed
signal debug_pressed
signal quit_pressed

var play_button: Button
var options_button: Button
var debug_button: Button
var quit_button: Button
var _note: Label


func _build() -> void:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	frame().add_child(column)
	var title := make_label("WARGAME", GameTheme.TITLE_LABEL)
	column.add_child(title)
	column.add_child(make_rule())
	column.add_child(make_label("Batailles médiévales", GameTheme.HEADING_LABEL))
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 54)
	column.add_child(spacer)

	var buttons := VBoxContainer.new()
	buttons.custom_minimum_size = Vector2(620, 0)
	buttons.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	buttons.add_theme_constant_override("separation", 12)
	column.add_child(buttons)
	play_button = make_button("Jouer", GameTheme.PRIMARY_BUTTON)
	play_button.pressed.connect(func() -> void: play_pressed.emit())
	buttons.add_child(play_button)
	options_button = make_button("Options — à venir", GameTheme.UNAVAILABLE_BUTTON)
	options_button.pressed.connect(func() -> void: _note.text = "Le menu d'options (touches, graphismes, son, manette) arrive en phase 9.")
	buttons.add_child(options_button)
	if not catalog.debug_scenes.is_empty() and OS.is_debug_build():
		debug_button = make_button("Débogage")
		debug_button.pressed.connect(func() -> void: debug_pressed.emit())
		buttons.add_child(debug_button)
	quit_button = make_button("Quitter")
	quit_button.pressed.connect(func() -> void: quit_pressed.emit())
	buttons.add_child(quit_button)
	_note = make_label("", GameTheme.DIM_LABEL, true)
	_note.custom_minimum_size = Vector2(900, 0)
	column.add_child(_note)
	first_focus = play_button
	for button: Button in [options_button]:
		button.focus_entered.connect(func() -> void: _note.text = "")
	play_button.focus_entered.connect(func() -> void: _note.text = "")
	quit_button.focus_entered.connect(func() -> void: _note.text = "")


func _unhandled_input(event: InputEvent) -> void:
	# Back from the title screen leaves nothing to go back to: B does not quit the game by accident.
	if is_visible_in_tree() and event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		return
	super(event)
