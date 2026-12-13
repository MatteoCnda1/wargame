class_name HoldToggle
extends RefCounted
## A button that is either held (active while down) or toggled (each press switches), by the mode
## given at the time of the press. Used for sprint and crouch. Edges are taken from the previous
## call, so calling it twice in the same frame does not toggle twice.

var latched: bool = false
var _holding: bool = false
var _was_pressed: bool = false


func reset() -> void:
	latched = false
	_holding = false
	_was_pressed = false


## `pressed`: the button is down now. `mode`: a PlayerPreferences.HoldMode. Returns the wanted state.
func update(pressed: bool, mode: int) -> bool:
	if pressed and not _was_pressed:
		if mode == PlayerPreferences.HoldMode.TOGGLE:
			latched = not latched
			_holding = false
		else:
			_holding = true
	if not pressed:
		_holding = false
	_was_pressed = pressed
	return latched or _holding
