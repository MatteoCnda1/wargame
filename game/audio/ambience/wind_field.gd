class_name WindField
extends RefCounted
## The CPU twin of game/world/vegetation/wind.gdshaderinc: the same integer hash, the same noise, the same gust front, with
## the same numbers (the Wind autoload's WindSettings), so that the wind one hears and the wind the plants show are
## one wind: a gust that bends the grass at a place is the gust that whistles at that place at that moment.
## Pure functions of the settings, a position and a time; presentation only.


const _MASK: int = 0xFFFFFFFF


## Integer hash of a lattice cell, 0..1 in steps of 2^-24: the same operations as wind_hash() of the shader, on 32 bits, so
## that the two agree bit for bit (a float hash differs from one GPU to the next).
static func hash_cell(x: int, y: int) -> float:
	var h: int = (((x & _MASK) * 1597334673) & _MASK) ^ (((y & _MASK) * 3812015801) & _MASK)
	h ^= h >> 15
	h = (h * 2246822519) & _MASK
	h ^= h >> 13
	h = (h * 3266489917) & _MASK
	h ^= h >> 16
	return float(h >> 8) * (1.0 / 16777216.0)


static func value_noise(p: Vector2) -> float:
	var ix := floori(p.x)
	var iy := floori(p.y)
	var f := Vector2(p.x - float(ix), p.y - float(iy))
	f = f * f * (Vector2(3.0, 3.0) - 2.0 * f)
	return lerpf(
			lerpf(hash_cell(ix, iy), hash_cell(ix + 1, iy), f.x),
			lerpf(hash_cell(ix, iy + 1), hash_cell(ix + 1, iy + 1), f.x),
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
