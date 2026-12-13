class_name WindSettings
extends Resource
## The wind of a map, shared by every plant shader (grass, ferns, reeds, flowers,
## shrubs, tree foliage) through global shader parameters: see wind.gdshaderinc
## and the Wind autoload. Tune it in game/data/environment/wind_temperate.tres.

## Compass-like heading in degrees: 0 blows toward -Z (north), 90 toward +X (east).
@export_range(0.0, 360.0) var heading := 70.0
## Steady lean of the plants, 0 (calm) to 1 (everything bent over).
@export_range(0.0, 1.0) var strength := 0.28
## Extra lean in a gust.
@export_range(0.0, 1.0) var gust_strength := 0.6
## How fast the gusts cross the map, in m/s.
@export_range(0.0, 60.0) var gust_speed := 9.0
## Gust fronts per meter along the wind (0.008 is about 125 m between two).
@export_range(0.001, 0.05) var gust_scale := 0.009
## Speed of the slow sway of a plant, in radians per second.
@export_range(0.0, 6.0) var sway_speed := 1.5
## Fast flutter of leaves and blade tips, 0 to 1.
@export_range(0.0, 1.0) var flutter := 0.5


## Unit vector on the XZ plane (x, z) the wind blows toward.
func direction() -> Vector2:
	var angle := deg_to_rad(heading)
	return Vector2(sin(angle), -cos(angle))


## The values of the global shader parameters, by name.
func shader_values() -> Dictionary[StringName, Variant]:
	return {
		&"wind_direction": direction(),
		&"wind_strength": strength,
		&"wind_gust_strength": gust_strength,
		&"wind_gust_speed": gust_speed,
		&"wind_gust_scale": gust_scale,
		&"wind_sway_speed": sway_speed,
		&"wind_flutter": flutter,
	}
