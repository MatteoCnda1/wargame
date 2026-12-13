class_name Ballistics
extends RefCounted
## Flight of an arrow or a bolt: gravity and quadratic air drag, integrated at the tick of the simulation.
## Pure functions of numbers: no scene, no physics server, the same inputs give the same outputs on every machine.
##
## The equation is dv/dt = g - k |v| v, with k = rho * CdA / (2 m) (metres^-1): `CdA` is the drag area (drag
## coefficient times the frontal area, fletching and a little yaw included), `m` the mass. One tick is
## integrated by splitting: half of gravity, the drag (exact for a speed along a fixed direction:
## 1/s' = 1/s + k dt), the other half of gravity. The position uses the mean of the velocity before and after.
## Without drag this is exact (constant acceleration); without gravity the speed follows v = v0 / (1 + k v0 t)
## exactly and the distance x = ln(1 + k v0 t) / k up to the O(dt^2) of the trapezoid (tests compare both
## with the closed forms and with a fine RK4 reference).

## `k` (1/m) of a projectile of `mass` (kg) and drag area `drag_area` (m^2) in air of `air_density` (kg/m^3).
static func drag_per_meter(mass: float, drag_area: float, air_density: float) -> float:
	if mass <= 0.0 or not is_finite(mass) or not is_finite(drag_area) or not is_finite(air_density):
		return 0.0
	return maxf(0.0, 0.5 * air_density * drag_area / mass)


## Advances one step of `dt` seconds. Writes the new position and velocity into `out` ([position, velocity]).
static func step(position: Vector3, velocity: Vector3, drag_k: float, gravity: float, dt: float, out: Array[Vector3]) -> void:
	var half_gravity := Vector3(0.0, -gravity * dt * 0.5, 0.0)
	var v := velocity + half_gravity
	var speed := v.length()
	if speed > 0.0 and drag_k > 0.0:
		v *= 1.0 / (1.0 + drag_k * speed * dt)
	v += half_gravity
	out[0] = position + (velocity + v) * (0.5 * dt)
	out[1] = v


## Where a shot from `origin` at `speed` (m/s), launched at the angle `pitch` (radians above the horizon) along
## the horizontal direction `heading` (unit vector in the XZ plane), is after the horizontal distance `range`.
## Returns [height above origin, time of flight (s), speed at that point (m/s)]; the flight ends at 20 s.
static func fly_to_range(speed: float, pitch: float, drag_k: float, gravity: float, range_m: float, dt: float = 1.0 / 60.0) -> PackedFloat32Array:
	var position := Vector3.ZERO
	var velocity := Vector3(cos(pitch), sin(pitch), 0.0) * speed
	var out: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var t := 0.0
	while position.x < range_m and t < 20.0:
		step(position, velocity, drag_k, gravity, dt, out)
		if out[0].x >= range_m:
			var fraction := (range_m - position.x) / maxf(out[0].x - position.x, 0.000001)
			var height := lerpf(position.y, out[0].y, fraction)
			return PackedFloat32Array([height, t + dt * fraction, out[1].length()])
		position = out[0]
		velocity = out[1]
		t += dt
	return PackedFloat32Array([position.y, t, velocity.length()])


## The launch pitch (radians) that makes a shot of `speed` reach the height `rise` (relative to the muzzle) after the
## horizontal distance `range_m`. Secant search on the real integrator (coarse tick, `dt`). `fallback` is returned
## when the target is out of reach (the pitch of the greatest range, about 45 degrees).
static func pitch_for(speed: float, range_m: float, rise: float, drag_k: float, gravity: float, dt: float = 1.0 / 30.0) -> float:
	if speed <= 0.0 or range_m <= 0.0:
		return 0.0
	var low := -0.6
	var high := 0.8
	# Bisection on the height reached at the range: it grows with the pitch over [low, best angle], which
	# covers every practical shot; the secant refinement then finishes in a few steps.
	var best := atan2(rise, range_m)
	var a := best
	var b := best + 0.02
	var fa := fly_to_range(speed, a, drag_k, gravity, range_m, dt)[0] - rise
	for i: int in 8:
		var fb := fly_to_range(speed, b, drag_k, gravity, range_m, dt)[0] - rise
		if absf(fb) < 0.01:
			return clampf(b, low, high)
		var slope := (fb - fa) / (b - a)
		if absf(slope) < 0.0001:
			break
		var next := clampf(b - fb / slope, low, high)
		a = b
		fa = fb
		b = next
	var height := fly_to_range(speed, b, drag_k, gravity, range_m, dt)[0] - rise
	if absf(height) < 0.25:
		return clampf(b, low, high)
	return deg_to_rad(45.0) if rise < range_m else atan2(rise, range_m)


## Pitch to add to the line of sight so that the shot crosses it `zero_distance` metres away (a sight set for a
## distance): what the player aims with. Zero when `zero_distance` is not positive.
static func zeroing_pitch(speed: float, zero_distance: float, drag_k: float, gravity: float) -> float:
	if zero_distance <= 0.0 or speed <= 0.0:
		return 0.0
	return pitch_for(speed, zero_distance, 0.0, drag_k, gravity)


## The horizontal range (metres) at which a shot at `pitch` comes back to the height it left (flat ground).
static func landing_range(speed: float, pitch: float, drag_k: float, gravity: float) -> float:
	var position := Vector3.ZERO
	var velocity := Vector3(cos(pitch), sin(pitch), 0.0) * speed
	var out: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var dt := 1.0 / 60.0
	var t := 0.0
	while t < 30.0:
		step(position, velocity, drag_k, gravity, dt, out)
		if out[0].y <= 0.0 and velocity.y < 0.0:
			var fraction := position.y / maxf(position.y - out[0].y, 0.000001)
			return lerpf(position.x, out[0].x, fraction)
		position = out[0]
		velocity = out[1]
		t += dt
	return position.x


## Aim solution at a moving target: the yaw and pitch (radians, the same convention as the look angles of a unit:
## yaw 0 = towards -Z, positive to the left; pitch positive upwards) to shoot from `origin` at `speed` so that the shot
## meets a target at `target` moving at `target_velocity` (constant). Iterates on the time of flight. Returns
## [yaw, pitch, time of flight]; `reachable` is false when no pitch reaches that far (then the 45 degree shot).
static func lead_solution(origin: Vector3, target: Vector3, target_velocity: Vector3, speed: float, drag_k: float, gravity: float, lead: float = 1.0) -> Vector3:
	var flight := 0.0
	var aim := target
	var pitch := 0.0
	var yaw := 0.0
	for i: int in 3:
		aim = target + target_velocity * (flight * lead)
		var delta := aim - origin
		var horizontal := Vector2(delta.x, delta.z).length()
		yaw = atan2(-delta.x, -delta.z)
		pitch = pitch_for(speed, maxf(horizontal, 0.1), delta.y, drag_k, gravity)
		flight = fly_to_range(speed, pitch, drag_k, gravity, maxf(horizontal, 0.1))[1]
	return Vector3(yaw, pitch, flight)
