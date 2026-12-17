class_name LoadingScreen
extends MenuScreen
## The loading screen: the map being read in the background, then the armies being set up, a bar that moves with both, a tip
## of play, and a button to give up (B does the same). It only shows what the flow tells it.

signal cancel_requested

var cancel_button: Button
var bar: ProgressBar
var _map_name: Label
var _status: Label
var _tip: Label


func _build() -> void:
	var column := VBoxContainer.new()
	column.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	column.add_theme_constant_override("separation", 18)
	frame().add_child(column)
	column.add_child(make_label("Chargement", GameTheme.TITLE_LABEL))
	column.add_child(make_rule())
	_map_name = make_label("", GameTheme.HEADING_LABEL)
	column.add_child(_map_name)
	bar = ProgressBar.new()
	bar.theme_type_variation = GameTheme.LOADING_BAR
	bar.custom_minimum_size = Vector2(0, 22)
	bar.max_value = 1.0
	bar.show_percentage = false
	bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(bar)
	_status = make_label("", GameTheme.DIM_LABEL)
	column.add_child(_status)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(0, 28)
	column.add_child(spacer)
	var panel := PanelContainer.new()
	panel.theme_type_variation = GameTheme.PANEL
	column.add_child(panel)
	var tip_box := VBoxContainer.new()
	tip_box.add_theme_constant_override("separation", 8)
	panel.add_child(tip_box)
	tip_box.add_child(make_label("Conseil", GameTheme.DIM_LABEL))
	_tip = make_label("", &"", true)
	tip_box.add_child(_tip)
	cancel_button = make_button("Annuler")
	cancel_button.custom_minimum_size = Vector2(320, 0)
	cancel_button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	cancel_button.pressed.connect(func() -> void: cancel_requested.emit())
	column.add_child(cancel_button)
	first_focus = cancel_button
	back_requested.connect(func() -> void: cancel_requested.emit())


## A new load: the map's name, a tip (chosen from the seed: a replay of the same game shows the same one, a rematch another), the bar at zero.
func begin(map_name: String, rng_seed: int) -> void:
	_map_name.text = map_name
	bar.value = 0.0
	_status.text = "Lecture de la carte"
	if catalog.tips.is_empty():
		_tip.text = ""
	else:
		_tip.text = catalog.tips[posmod(rng_seed, catalog.tips.size())]


func show_progress(fraction: float, text: String) -> void:
	bar.value = clampf(fraction, 0.0, 1.0)
	_status.text = text
