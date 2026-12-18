class_name SeedSelector
extends Button
## The seed row of the setup screen. Left and right change the seed by one, A or a click draws a new one, digits and backspace
## of the keyboard write it (nine digits at most). The seed decides every random draw of the match and, later, the generated map:
## the same seed gives the same match (docs/TECH.md 5.14).

signal changed(value: int)

var value: int = 0:
	set(new_value):
		value = clampi(new_value, 0, MatchSetup.MAX_SEED)
		text = "%d" % value
var _typing: String = ""


func _init() -> void:
	focus_mode = Control.FOCUS_ALL
	alignment = HORIZONTAL_ALIGNMENT_CENTER
	theme_type_variation = GameTheme.SELECTOR_BUTTON
	pressed.connect(draw_new)
	SelectorArrows.attach(self)
	focus_exited.connect(func() -> void: _typing = "")


func set_value(new_value: int) -> void:
	value = new_value


## A new seed from the clock: the one place where chance enters, and the result is written in the setup.
func draw_new() -> void:
	var generator := RandomNumberGenerator.new()
	generator.randomize()
	value = generator.randi_range(0, MatchSetup.MAX_SEED)
	_typing = ""
	changed.emit(value)


func _gui_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_left") and not event.is_echo():
		accept_event()
		value -= 1
		changed.emit(value)
		return
	if event.is_action_pressed(&"ui_right") and not event.is_echo():
		accept_event()
		value += 1
		changed.emit(value)
		return
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo:
		if key.unicode >= 48 and key.unicode <= 57 and _typing.length() < 9:
			accept_event()
			_typing += char(key.unicode)
			value = int(_typing)
			changed.emit(value)
		elif key.keycode == KEY_BACKSPACE and not _typing.is_empty():
			accept_event()
			_typing = _typing.left(_typing.length() - 1)
			value = int(_typing) if not _typing.is_empty() else 0
			changed.emit(value)
