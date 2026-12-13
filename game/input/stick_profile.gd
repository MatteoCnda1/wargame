class_name StickProfile
extends Resource
## How the raw position of an analog stick becomes a game value: a radial dead zone, an outer
## saturation and a response curve. One profile per use (movement and camera feel different).
## Every number lives in the .tres (game/data/input/input_settings.tres).

## Below this raw length (0..1) the stick counts as centred. Radial: both axes at once, so a
## stick that drifts a little never makes the unit slide, and a diagonal is not cut short.
@export_range(0.0, 0.9, 0.01) var inner_deadzone: float = 0.15
## Above `1 - outer_deadzone` the stick counts as fully pushed: real sticks rarely reach 1.0, above
## all on a diagonal.
@export_range(0.0, 0.5, 0.01) var outer_deadzone: float = 0.02
## Response curve applied to the length once the dead zone is removed: 1 = linear, above 1 = finer
## around the centre and faster at the edge, below 1 = the opposite.
@export_range(0.25, 4.0, 0.05) var response_exponent: float = 1.0


## `raw` is the stick as the InputMap reports it: x right, y down or up as the caller built it,
## each axis in -1..1. Returns a vector of the same direction whose length is the shaped value (0..1).
func shape(raw: Vector2) -> Vector2:
	var length := raw.length()
	if length <= inner_deadzone or length <= 0.0:
		return Vector2.ZERO
	var span := maxf(1.0 - outer_deadzone - inner_deadzone, 0.001)
	var t := clampf((length - inner_deadzone) / span, 0.0, 1.0)
	return raw / length * pow(t, response_exponent)
