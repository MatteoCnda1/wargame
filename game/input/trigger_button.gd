class_name TriggerButton
extends RefCounted
## An analog trigger (or any 0..1 strength) read as a button with hysteresis: it goes down at
## `press` and only comes back up under `release` (lower), so noise around one threshold cannot
## release a held heavy attack or the guard and start another press. Call update() once per tick.

var down: bool = false
var just_pressed: bool = false
var just_released: bool = false


func update(strength: float, press: float, release: float) -> void:
	var was := down
	var off := minf(release, press)
	if down:
		if strength < off:
			down = false
	elif strength >= press:
		down = true
	just_pressed = down and not was
	just_released = was and not down


func reset() -> void:
	down = false
	just_pressed = false
	just_released = false
