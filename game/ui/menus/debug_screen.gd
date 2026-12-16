class_name DebugScreen
extends MenuScreen
## The scenes made for the developer (sandbox, test duel, map views). They replace the menu: the game flow changes the scene.

signal scene_chosen(path: String)

var buttons: Array[Button] = []


func _build() -> void:
	var root := VBoxContainer.new()
	root.add_theme_constant_override("separation", 14)
	frame().add_child(root)
	root.add_child(make_label("Débogage", GameTheme.HEADING_LABEL))
	root.add_child(make_rule())
	root.add_child(make_label("Scènes de test : elles remplacent le menu, il faut relancer le jeu pour y revenir.", GameTheme.DIM_LABEL, true))
	var list := VBoxContainer.new()
	list.custom_minimum_size = Vector2(900, 0)
	list.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	list.add_theme_constant_override("separation", 12)
	root.add_child(list)
	var scenes := catalog.debug_scenes
	for i: int in range(0, scenes.size() - 1, 2):
		var button := make_button(scenes[i])
		button.pressed.connect(func() -> void: scene_chosen.emit(scenes[i + 1]))
		list.add_child(button)
		buttons.append(button)
		if first_focus == null:
			first_focus = button
	var back := make_button("Retour")
	back.pressed.connect(func() -> void: back_requested.emit())
	list.add_child(back)
	if first_focus == null:
		first_focus = back
