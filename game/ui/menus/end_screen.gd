class_name EndScreen
extends MenuScreen
## The end of a match: victory or defeat and why, how long it lasted, what each army lost and killed, what the player did, the tiers
## of the Favor of the crowd that were reached. Then: a rematch with the same setup, back to the settings, or the main menu.
## Over the frozen match (the tree is paused, so this screen stays alive).

signal rematch_requested
signal settings_requested
signal menu_requested

## The banner of the kit is 1600 x 300 at the reference size: it is shown smaller so that the table and the buttons fit under it.
const BANNER_SCALE: float = 0.5
const ICON_SCALE: float = 0.5

var rematch_button: Button
var settings_button: Button
var menu_button: Button
var _column: VBoxContainer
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
	_column = VBoxContainer.new()
	_column.add_theme_constant_override("separation", 0)
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	centre.add_child(_column)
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
	for child: Node in _column.get_children():
		_column.remove_child(child)
		child.free()
	_column.add_child(_banner(result))
	var panel := PanelContainer.new()
	panel.theme_type_variation = GameTheme.PANEL
	_column.add_child(panel)
	_content = VBoxContainer.new()
	_content.custom_minimum_size = Vector2(1180, 0)
	_content.add_theme_constant_override("separation", 12)
	panel.add_child(_content)
	var reason := make_label(reason_text(result), GameTheme.HUD_LABEL, true)
	reason.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_content.add_child(reason)
	_content.add_child(make_rule())
	_content.add_child(_army_table(result))
	if result.local_army_id >= 0:
		_content.add_child(_chips(player_chips(result)))
	_content.add_child(_chips([[UiKit.fixed("end", "favor"), favor_text(result)]], GameTheme.DIM_LABEL))
	_content.add_child(_chips([[UiKit.fixed("end", "duration"), footer_text(result)]], GameTheme.DIM_LABEL))
	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 12)
	_content.add_child(buttons)
	rematch_button = make_button("Revanche", GameTheme.PRIMARY_BUTTON)
	rematch_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	rematch_button.pressed.connect(func() -> void: rematch_requested.emit())
	buttons.add_child(rematch_button)
	settings_button = make_button("Modifier les réglages")
	settings_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings_button.pressed.connect(func() -> void: settings_requested.emit())
	buttons.add_child(settings_button)
	menu_button = make_button("Menu principal")
	menu_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	menu_button.pressed.connect(func() -> void: menu_requested.emit())
	buttons.add_child(menu_button)
	first_focus = rematch_button


## The banner of the kit for the outcome (the word is part of the picture); a match nobody played has a plain title.
func _banner(result: MatchResult) -> Control:
	var picture: String = ""
	match result.outcome:
		MatchResult.Outcome.VICTORY:
			picture = "banner_victory"
		MatchResult.Outcome.DEFEAT:
			picture = "banner_defeat"
		MatchResult.Outcome.DRAW:
			picture = "banner_draw"
	if picture.is_empty():
		_title = make_label("FIN DE LA BATAILLE", GameTheme.HEADING_LABEL)
		_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		return _title
	var banner := UiKit.picture(UiKit.fixed("end", picture), BANNER_SCALE)
	banner.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	banner.name = "Banner"
	return banner


## A line of small pictures, each followed by its text: `items` is a list of [texture, text].
func _chips(items: Array, variation: StringName = GameTheme.HUD_LABEL) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for item: Array in items:
		row.add_child(UiKit.picture(item[0] as Texture2D, ICON_SCALE))
		var label := make_label(str(item[1]), variation)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		row.add_child(label)
		var gap := Control.new()
		gap.custom_minimum_size = Vector2(22, 0)
		gap.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(gap)
	return row


func player_chips(result: MatchResult) -> Array:
	var chips: Array = []
	chips.append([UiKit.fixed("end", "kills"), "Vos coups mortels : %d" % int(result.player.get("kills", 0))])
	chips.append([UiKit.fixed("end", "deaths"), "Soldats perdus sous votre main : %d" % int(result.player.get("soldiers_lost", 0))])
	var takeovers: int = int(result.player.get("takeovers", 0))
	if takeovers > 0:
		chips.append([UiKit.fixed("end", "survivors"), "Soldats repris : %d" % takeovers])
	return chips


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
	grid.add_theme_constant_override("v_separation", 10)
	var headers: Array = [["Armée", null], ["Au départ", null], ["Survivants", "survivors"], ["Morts", "deaths"], ["Tués", "killed"], ["Faveur max.", "favor"]]
	for header: Array in headers:
		var cell := HBoxContainer.new()
		cell.add_theme_constant_override("separation", 8)
		cell.mouse_filter = Control.MOUSE_FILTER_IGNORE
		if header[1] != null:
			cell.add_child(UiKit.picture(UiKit.fixed("end", str(header[1])), 0.55))
		var label := make_label(str(header[0]), GameTheme.DIM_LABEL)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		cell.add_child(label)
		if header[0] == "Armée":
			cell.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		else:
			cell.alignment = BoxContainer.ALIGNMENT_END
			cell.size_flags_horizontal = Control.SIZE_SHRINK_END
		grid.add_child(cell)
	for entry: Dictionary in result.armies:
		var army_id: int = int(entry.get("army_id", 0))
		var name_box := HBoxContainer.new()
		name_box.add_theme_constant_override("separation", 12)
		name_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var crest := UiKit.picture(UiKit.crest(army_id), 0.38)
		crest.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		name_box.add_child(crest)
		var winner: bool = army_id == result.winner_army_id
		var name_text := catalog.army_name(army_id)
		if army_id == result.local_army_id:
			name_text += " (vous)"
		if winner:
			name_text += " — vainqueur"
		var name_label := make_label(name_text, GameTheme.HUD_LABEL)
		name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		name_box.add_child(name_label)
		name_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		grid.add_child(name_box)
		var tier: int = int(entry.get("best_tier", 0))
		for value: String in [str(entry.get("initial", 0)), str(entry.get("survivors", 0)), str(entry.get("deaths", 0)), str(entry.get("kills", 0)), ("palier %d" % tier) if tier > 0 else "—"]:
			var cell := make_label(value, GameTheme.HUD_LABEL)
			cell.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
			cell.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
			cell.size_flags_horizontal = Control.SIZE_SHRINK_END
			grid.add_child(cell)
	return grid
