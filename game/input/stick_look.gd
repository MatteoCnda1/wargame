class_name StickLook
extends RefCounted
## Turns the right stick into camera rotation. Pure maths with a bit of state (how long the stick
## has been held far out, for the optional acceleration): the PlayerController feeds it every frame.
## The rotation is a speed times the frame time, so one second of the stick gives the same turn at
## 30, 60 or 240 frames per second.

var _held_time: float = 0.0


func reset() -> void:
	_held_time = 0.0


## `raw` = the right stick as (x right, y down). Returns the rotation of this frame as
## (delta_yaw, delta_pitch) in radians, to add to the angles (positive yaw = left, positive pitch = up).
func step(raw: Vector2, delta: float, settings: InputSettings, prefs: PlayerPreferences) -> Vector2:
	var shaped := settings.get_look_stick().shape(raw)
	var strength := shaped.length()
	var multiplier := 1.0
	if settings.acceleration_enabled and strength >= settings.acceleration_engage:
		# The multiplier is taken in the middle of the frame: a long frame then turns about as much
		# as the same time in short frames (the ramp is integrated, not sampled at its end).
		var ramp := maxf(settings.acceleration_ramp, 0.001)
		var progress := clampf((_held_time + delta * 0.5 - settings.acceleration_delay) / ramp, 0.0, 1.0)
		multiplier = lerpf(1.0, settings.acceleration_max_multiplier, progress)
		_held_time += delta
	else:
		_held_time = 0.0
	var pitch_sign := 1.0 if prefs.stick_invert_y else -1.0 # stick down looks down (pitch decreases)
	var scale := multiplier * delta
	return Vector2(
		-shaped.x * deg_to_rad(prefs.stick_speed_yaw_degrees) * scale,
		pitch_sign * shaped.y * deg_to_rad(prefs.stick_speed_pitch_degrees) * scale)
