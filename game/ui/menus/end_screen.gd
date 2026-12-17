class_name EndScreen
extends MenuScreen
## The end of a match: victory or defeat and why, how long it lasted, what each army lost and killed, what the player did, the tiers
## of the Favor of the crowd that were reached. Then: a rematch with the same setup, back to the settings, or the main menu.
## Over the frozen match (the tree is paused, so this screen stays alive).

signal rematch_requested
signal settings_requested
signal menu_requested

var rematch_button: Button
var settings_button: Button
var menu_button: Button
var _content: VBoxContainer
var _title: Label
## Real time (msec) until which the screen ignores the player's input.
var _deaf_until_msec: int = 0


func _build() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	var scrim := Panel.new()
	scrim.theme_type_variation = GameTheme.SCRIM_PANEL
	scrim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(scrim)
	move_child(scrim, 0)
	var centre := CenterContainer.new()
	centre.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	centre.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame().add_child(centre)
	var panel := PanelContainer.new()
	panel.theme_type_variation = GameTheme.PANEL
	centre.add_child(panel)
	_content = VBoxContainer.new()
	_content.custom_minimum_size = Vector2(1320, 0)
	_content.add_theme_constant_override("separation", 10)
	panel.add_child(_content)
	# B (or Esc) is not a way out: it only takes the focus to "Menu principal", from where A leaves.
	back_requested.connect(func() -> void:
		if menu_button != null:
			menu_button.grab_focus())


func open() -> void:
	_deaf_until_msec = Time.get_ticks_msec() + int(settings.end_input_delay_seconds * 1000.0)
	super.open()


## While the screen is deaf nothing reaches it: the press of a fight is not an answer.
func _input(event: InputEvent) -> void:
	if not visible or Time.get_ticks_msec() >= _deaf_until_msec:
		return
	if event is InputEventKey or event is InputEventJoypadButton or event is InputEventMouseButton or event is InputEventJoypadMotion:
		get_viewport().set_input_as_handled()


## Writes the result on the screen and gives the first button the focus (call `open()` after).
func show_result(result: MatchResult) -> void:
	for child: Node in _content.get_children():
		_content.remove_child(child)
		child.free()
	var head: StringName = GameTheme.VICTORY_LABEL
	var title_text := "VICTOIRE"
	match result.outcome:
		MatchResult.Outcome.DEFEAT:
			head = GameTheme.DEFEAT_LABEL
			title_text = "DÉFAITE"
		MatchResult.Outcome.DRAW:
			head = GameTheme.HEADING_LABEL
			title_text = "ÉGALITÉ"
		MatchResult.Outcome.WATCHED:
			head = GameTheme.HEADING_LABEL
			title_text = "FIN DE LA BATAILLE"
	_title = make_label(title_text, head)
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_content.add_child(_title)
	var reason := make_label(reason_text(result), GameTheme.HUD_LABEL, true)
	reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_content.add_child(reason)
	_content.add_child(make_rule())
	_content.add_child(_army_table(result))
	if result.local_army_id >= 0:
		_content.add_child(make_label(player_text(result), &"", true))
	_content.add_child(make_label(favor_text(result), GameTheme.DIM_LABEL, true))
	_content.add_child(make_label(footer_text(result), GameTheme.DIM_LABEL, true))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 20)
	_content.add_child(buttons)
	rematch_button = make_button("Revanche", GameTheme.PRIMARY_BUTTON)
	rematch_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	rematch_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rematch_button.pressed.connect(func() -> void: rematch_requested.emit())
	buttons.add_child(rematch_button)
	settings_button = make_button("Modifier les réglages")
	settings_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	settings_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_button.pressed.connect(func() -> void: settings_requested.emit())
	buttons.add_child(settings_button)
	menu_button = make_button("Menu principal")
	menu_button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	menu_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_button.pressed.connect(func() -> void: menu_requested.emit())
	buttons.add_child(menu_button)
	first_focus = rematch_button


func reason_text(result: MatchResult) -> String:
	match result.reason:
		MatchResult.Reason.PLAYER_ARMY_DEAD:
			return "Plus aucun soldat de votre armée n'est debout."
		MatchResult.Reason.TIME_UP:
			if result.winner_army_id < 0:
				return "Le temps est écoulé, à égalité de survivants."
			return "Le temps est écoulé : l'armée des %s compte le plus de survivants." % catalog.army_name(result.winner_army_id).to_lower()
		MatchResult.Reason.FORCED:
			return "La partie a été arrêtée."
	if result.winner_army_id < 0:
		return "Les dernières armées sont tombées ensemble."
	if result.outcome == MatchResult.Outcome.VICTORY:
		return "Toutes les armées ennemies sont tombées."
	return "Les %s restent seuls debout." % catalog.army_name(result.winner_army_id).to_lower()


func player_text(result: MatchResult) -> String:
	var kills: int = int(result.player.get("kills", 0))
	var lost: int = int(result.player.get("soldiers_lost", 0))
	var takeovers: int = int(result.player.get("takeovers", 0))
	var text := "Vos coups mortels : %d   ·   Soldats perdus sous votre main : %d" % [kills, lost]
	if takeovers > 0:
		text += "   ·   Soldats repris : %d" % takeovers
	return text


func favor_text(result: MatchResult) -> String:
	if result.favor_tiers.is_empty():
		return "Faveur du public : aucun palier atteint."
	var own: int = 0
	for entry: Dictionary in result.favor_tiers:
		if int(entry.get("army_id", -1)) == result.local_army_id:
			own += 1
	var best: int = int(result.player.get("best_tier", 0))
	var text := "Faveur du public : %d paliers atteints, dont %d par votre armée" % [result.favor_tiers.size(), own]
	if result.local_army_id >= 0:
		text += "   ·   votre meilleur palier : %d" % best if best > 0 else "   ·   aucun palier pour vous"
	return text


func footer_text(result: MatchResult) -> String:
	var mode := catalog.mode(result.mode_id)
	var map := catalog.map(result.map_id)
	return "Durée %s   ·   %s   ·   %s   ·   graine %d" % [result.duration_text(),
		mode.display_name if mode != null else String(result.mode_id), map.display_name if map != null else String(result.map_id), result.rng_seed]


func _army_table(result: MatchResult) -> GridContainer:
	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 28)
	for header: String in ["Armée", "Au départ", "Survivants", "Morts", "Tués", "Faveur max."]:
		var label := make_label(header, GameTheme.DIM_LABEL)
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if header == "Armée" else HORIZONTAL_ALIGNMENT_RIGHT
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL if header == "Armée" else Control.SIZE_SHRINK_END
		grid.add_child(label)
	var palette := load("res://game/data/visual/army_palette.tres") as ArmyPalette
	for entry: Dictionary in result.armies:
		var army_id: int = int(entry.get("army_id", 0))
		var name_box := HBoxContainer.new()
		name_box.add_theme_constant_override("separation", 10)
		var swatch := ColorRect.new()
		swatch.custom_minimum_size = Vector2(20, 20)
		swatch.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		swatch.color = palette.color_for(army_id) if palette != null else Color.WHITE
		swatch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		name_box.add_child(swatch)
		var winner: bool = army_id == result.winner_army_id
		var name_text := catalog.army_name(army_id)
		if army_id == result.local_army_id:
			name_text += " (vous)"
		if winner:
			name_text += " — vainqueur"
		name_box.add_child(make_label(name_text, GameTheme.HUD_LABEL))
		name_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(name_box)
		var tier: int = int(entry.get("best_tier", 0))
		for value: String in [str(entry.get("initial", 0)), str(entry.get("survivors", 0)), str(entry.get("deaths", 0)), str(entry.get("kills", 0)), ("palier %d" % tier) if tier > 0 else "—"]:
			var cell := make_label(value, GameTheme.HUD_LABEL)
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			cell.size_flags_horizontal = Control.SIZE_SHRINK_END
			grid.add_child(cell)
	return grid
