class_name OptionSelector
extends Button
## A row of the setup screen: « value ». Left and right (arrows, d-pad, stick) change it, A or a click moves to the next; it wraps
## around. Easier with a gamepad than a drop-down list: no popup, no second focus. Options that are not available yet can be
## listed: they show their note and the screen decides what it does with them (`is_available`).

signal changed(index: int)

var options: PackedStringArray = PackedStringArray()
## Per option: false = listed greyed with its note, and the player cannot go on with it.
var available: Array[bool] = []
var notes: PackedStringArray = PackedStringArray()
var index: int = 0:
	set(value):
		index = value
		_refresh()


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	alignment = HORIZONTAL_ALIGNMENT_CENTER
	theme_type_variation = GameTheme.SELECTOR_BUTTON
	pressed.connect(func() -> void: step(1))


## `labels` are what is shown; `enabled` (same length, or empty = all) says which can be used; `hints` are short notes
## ("à venir") shown after a label that cannot.
func set_options(labels: PackedStringArray, enabled: Array[bool] = [], hints: PackedStringArray = PackedStringArray(), selected: int = 0) -> void:
	options = labels
	available = enabled if not enabled.is_empty() else _all_true(labels.size())
	notes = hints
	index = clampi(selected, 0, maxi(labels.size() - 1, 0))


func _all_true(count: int) -> Array[bool]:
	var all: Array[bool] = []
	all.resize(count)
	all.fill(true)
	return all


func is_available() -> bool:
	return index >= 0 and index < available.size() and available[index]


func value_text() -> String:
	return options[index] if index >= 0 and index < options.size() else ""


## Moves by `delta` (wrapping) and tells the screen.
func step(delta: int) -> void:
	if options.size() < 2:
		return
	index = posmod(index + delta, options.size())
	changed.emit(index)


func _gui_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_left") and not event.is_echo():
		accept_event()
		step(-1)
	elif event.is_action_pressed(&"ui_right") and not event.is_echo():
		accept_event()
		step(1)
	elif event is InputEventMouseButton:
		var click := event as InputEventMouseButton
		# A click on the left quarter goes back, anywhere else forward (the arrows are drawn at both ends).
		if click.pressed and click.button_index == MOUSE_BUTTON_LEFT and click.position.x < size.x * 0.25:
			accept_event()
			grab_focus()
			step(-1)
			return
		if click.pressed and click.button_index == MOUSE_BUTTON_RIGHT:
			accept_event()
			step(-1)


func _refresh() -> void:
	if options.is_empty():
		text = ""
		return
	var shown := options[clampi(index, 0, options.size() - 1)]
	var ok := is_available()
	if not ok:
		var note: String = notes[index] if index < notes.size() and notes[index] != "" else "à venir"
		shown += " — " + note
	text = "«   %s   »" % shown if options.size() > 1 else shown
	theme_type_variation = GameTheme.SELECTOR_BUTTON if ok else GameTheme.UNAVAILABLE_BUTTON
