extends Node
## Autoload "Wind": copies a WindSettings resource into the global shader
## parameters that every plant shader reads (see wind.gdshaderinc). The parameters
## themselves are declared in project.godot ([shader_globals]) so that the shaders
## compile before anything runs; this node gives them the values of the map.

signal settings_changed(settings: WindSettings)

const DEFAULT_SETTINGS := "res://game/data/environment/wind_temperate.tres"

var settings: WindSettings
## Seconds the plants' shaders have been running (their TIME): the sound of the wind (AmbienceDirector) reads the same
## gust at the same moment. It adds up the frame deltas, like the rendering server does.
var shader_time: float = 0.0


func _enter_tree() -> void:
	apply(load(DEFAULT_SETTINGS) as WindSettings)


func _process(delta: float) -> void:
	shader_time += delta


## Uses `new_settings` from now on, for every plant.
func apply(new_settings: WindSettings) -> void:
	settings = new_settings
	var values := settings.shader_values()
	for key in values:
		RenderingServer.global_shader_parameter_set(key, values[key])
	settings_changed.emit(settings)
