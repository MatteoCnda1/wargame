class_name WindField
extends RefCounted
## The CPU twin of game/world/vegetation/wind.gdshaderinc: the same hash, the same noise, the same gust front, with
## the same numbers (the Wind autoload's WindSettings), so that the wind one hears and the wind the plants show are
## one wind: a gust that bends the grass at a place is the gust that whistles at that place at that moment.
## Pure functions of the settings, a position and a time; presentation only.


static func hash2(p: Vector2) -> float:
	var q := Vector2(p.x * 123.34, p.y * 456.21)
	q = Vector2(q.x - floorf(q.x), q.y - floorf(q.y))
	var d := q.dot(q + Vector2(45.32, 45.32))
	q += Vector2(d, d)
	var m := q.x * q.y
	return m - floorf(m)


static func value_noise(p: Vector2) -> float:
	var i := Vector2(floorf(p.x), floorf(p.y))
	var f := p - i
	f = f * f * (Vector2(3.0, 3.0) - 2.0 * f)
	return lerpf(
			lerpf(hash2(i), hash2(i + Vector2(1.0, 0.0)), f.x),
			lerpf(hash2(i + Vector2(0.0, 1.0)), hash2(i + Vector2(1.0, 1.0)), f.x),
			f.y)


## 0..1: how much of a gust is at the world position (x, z) at `time` seconds (wind_gust() of the shader).
static func gust(settings: WindSettings, world_xz: Vector2, time: float) -> float:
	var along := (settings.direction() + Vector2(1e-5, 1e-5)).normalized()
	var p := world_xz - along * settings.gust_speed * time
	var q := Vector2(p.dot(along), p.dot(Vector2(-along.y, along.x))) * settings.gust_scale
	q.y *= 0.45
	var g := value_noise(q) * 0.65 + value_noise(q * 2.7 + Vector2(11.3, 5.1)) * 0.35
	return smoothstep(0.4, 0.78, g)


## 0..1: strength of the wind at a position (wind_force() of the shader): the steady wind plus the gust.
static func force(settings: WindSettings, world_xz: Vector2, time: float) -> float:
	return clampf(settings.strength + settings.gust_strength * gust(settings, world_xz, time), 0.0, 1.0)
