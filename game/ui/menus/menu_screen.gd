class_name MenuScreen
extends Control
## Base of every menu screen: full-window, the shared theme, a safe frame for its content, a first control that takes the
## focus when the screen opens, and "back" (B on a gamepad, Esc on the keyboard) as a signal. A screen is shown with `open()`
## and hidden with `close()`; the game flow owns the stack of screens. Gamepad rules (docs/TECH.md 5.12): the focus is
## always on a control while the screen is up, even after the mouse went elsewhere; the mouse over a button moves the focus
## to it, so the focus and the pointer never disagree.

## B (`ui_cancel`) or Esc was pressed: the flow goes back one screen.
signal back_requested

var settings: MenuSettings
var catalog: MatchCatalog
## The control that has the focus when the screen opens (set by the subclass in `_build`).
var first_focus: Control
var _frame: MarginContainer


func _ready() -> void:
	UiInput.ensure()
	settings = MenuSettings.current()
	catalog = MatchCatalog.current()
	theme = GameTheme.current()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_frame = MarginContainer.new()
	_frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_frame)
	resized.connect(_update_margins)
	_build()
	_update_margins()


## The subclass makes its controls under `frame()`.
func _build() -> void:
	pass


func frame() -> MarginContainer:
	return _frame


func _update_margins() -> void:
	var horizontal: int = int(size.x * settings.safe_margin)
	var vertical: int = int(size.y * settings.safe_margin)
	_frame.add_theme_constant_override("margin_left", horizontal)
	_frame.add_theme_constant_override("margin_right", horizontal)
	_frame.add_theme_constant_override("margin_top", vertical)
	# The bottom keeps room for the footer line of the flow.
	_frame.add_theme_constant_override("margin_bottom", vertical + 40)


func open() -> void:
	visible = true
	focus_first()


func close() -> void:
	visible = false


## Puts the focus on the first control (or on the nearest one that can have it).
func focus_first() -> void:
	var target := first_focus
	if target == null or not target.is_visible_in_tree() or target.focus_mode == Control.FOCUS_NONE:
		target = _find_focusable(self)
	if target != null:
		target.grab_focus()


func _find_focusable(from: Node) -> Control:
	for child: Node in from.get_children():
		var control := child as Control
		if control != null and control.visible:
			if control.focus_mode == Control.FOCUS_ALL and not _is_disabled(control):
				return control
			var inner := _find_focusable(control)
			if inner != null:
				return inner
	return null


func _is_disabled(control: Control) -> bool:
	var button := control as BaseButton
	return button != null and button.disabled


## Every control that can have the focus under this screen, visible ones only.
func focusable_controls() -> Array[Control]:
	var found: Array[Control] = []
	_collect_focusable(self, found)
	return found


func _collect_focusable(from: Node, found: Array[Control]) -> void:
	for child: Node in from.get_children():
		var control := child as Control
		if control == null or not control.visible:
			continue
		if control.focus_mode == Control.FOCUS_ALL and not _is_disabled(control):
			found.append(control)
		_collect_focusable(control, found)


func _unhandled_input(event: InputEvent) -> void:
	if not is_visible_in_tree() or event.is_echo() or not event.is_pressed():
		return
	if event.is_action_pressed(&"ui_cancel"):
		get_viewport().set_input_as_handled()
		back_requested.emit()
		return
	# A key or a stick press while nothing is focused (a click on the empty background took it away): the focus comes
	# back, and the press is spent on that.
	var owner := get_viewport().gui_get_focus_owner()
	if owner == null or not is_ancestor_of(owner):
		for action: StringName in [&"ui_up", &"ui_down", &"ui_left", &"ui_right", &"ui_accept", &"ui_focus_next", &"ui_focus_prev"]:
			if event.is_action_pressed(action):
				get_viewport().set_input_as_handled()
				focus_first()
				return


## A button of the screen's column: the shared look, the label in capitals (the kit's buttons are), the hover that moves the focus.
func make_button(text: String, variation: StringName = &"") -> Button:
	var button := Button.new()
	button.text = text.to_upper()
	button.alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.focus_mode = Control.FOCUS_ALL
	if variation != &"":
		button.theme_type_variation = variation
	hover_focus(button)
	return button


## The mouse over `control` gives it the focus.
func hover_focus(control: Control) -> void:
	if settings.hover_grabs_focus:
		control.mouse_entered.connect(func() -> void:
			if control.is_visible_in_tree() and control.focus_mode == Control.FOCUS_ALL and not _is_disabled(control):
				control.grab_focus())


func make_label(text: String, variation: StringName = &"", wrap: bool = false) -> Label:
	var label := Label.new()
	label.text = text
	if variation != &"":
		label.theme_type_variation = variation
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


## The brass rule of the kit under a title (it is stretched in width).
func make_rule() -> TextureRect:
	var rule := TextureRect.new()
	rule.texture = UiKit.nine("frames", "rule")
	rule.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rule.stretch_mode = TextureRect.STRETCH_SCALE
	rule.custom_minimum_size = Vector2(0, 16)
	rule.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return rule


## The head of a screen, added to `parent`: its title on the left, the small logo on the right, the rule under them. Returns the title.
func make_header(title: String, parent: Control) -> Label:
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 2)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(row)
	var heading := make_label(title, GameTheme.HEADING_LABEL)
	heading.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(heading)
	var logo := UiKit.picture(UiKit.fixed("identity", "logo_small"), 0.42)
	logo.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(logo)
	box.add_child(make_rule())
	parent.add_child(box)
	return heading
