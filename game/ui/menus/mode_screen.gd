class_name ModeScreen
extends MenuScreen
## The choice of the mode: the list of the modes of the GDD on the left, what the focused one is on the right. The modes that
## are not made yet are in the list, greyed, with "à venir", and say what they wait for.

signal mode_chosen(mode_id: StringName)

var buttons: Dictionary = {} # mode id -> Button
var vignette: Vignette
var _text: Label
var _status: Label
## « [Enter] / [A] set up the game »: shown instead of the status text for a mode that can be played (it follows the last device).
var _accept_line: PromptLine


func _build() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 18)
	frame().add_child(root)
	make_header("Choisir un mode", root)
	var body := HBoxContainer.new()
	body.add_theme_constant_override("separation", 48)
	body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	root.add_child(body)
	var list := VBoxContainer.new()
	list.custom_minimum_size = Vector2(600, 0)
	list.add_theme_constant_override("separation", 6)
	body.add_child(list)
	var panel := PanelContainer.new()
	panel.theme_type_variation = GameTheme.PANEL
	panel.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	panel.size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	body.add_child(panel)
	var info := VBoxContainer.new()
	info.add_theme_constant_override("separation", 14)
	panel.add_child(info)
	vignette = Vignette.make(660)
	vignette.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	info.add_child(vignette)
	_text = make_label("", &"", true)
	_status = make_label("", GameTheme.DIM_LABEL, true)
	info.add_child(_text)
	info.add_child(_status)
	_accept_line = PromptLine.new()
	_accept_line.setup([PromptLine.prompt(["keyboard/enter"], ["gamepad/a"], "régler la partie")], GameTheme.DIM_LABEL, 26.0)
	_accept_line.alignment = BoxContainer.ALIGNMENT_BEGIN
	info.add_child(_accept_line)
	for mode: ModeData in catalog.modes:
		var label := mode.display_name if mode.available else "%s — à venir" % mode.display_name
		var button := make_button(label, &"" if mode.available else GameTheme.UNAVAILABLE_BUTTON)
		button.pressed.connect(_on_pressed.bind(mode))
		button.focus_entered.connect(_show.bind(mode))
		list.add_child(button)
		buttons[mode.id] = button
		if first_focus == null:
			first_focus = button
	if first_focus != null:
		_show(catalog.modes[0])


func _show(mode: ModeData) -> void:
	var maps := catalog.maps_for(mode)
	vignette.show_place(maps[0].id if mode.available and not maps.is_empty() else &"", mode.display_name)
	_text.text = mode.description
	if mode.available:
		_status.text = ""
		_status.visible = false
		_accept_line.visible = true
	else:
		_status.visible = true
		_accept_line.visible = false
		_status.text = "À venir. %s" % mode.coming_soon


func _on_pressed(mode: ModeData) -> void:
	_show(mode)
	if mode.available:
		mode_chosen.emit(mode.id)
	else:
		_status.visible = true
		_status.text = "À venir : ce mode n'est pas encore jouable. %s" % mode.coming_soon
