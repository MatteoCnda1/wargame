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


func _init() -> void:
	# The plants' shaders keep running while the game is paused (their TIME does), so the clock the sound reads must too:
	# else the gust heard after a pause is late by the length of the pause. Nothing in the simulation reads this node
	# (it only feeds shaders and the sound of the wind): a wind that pushes arrows would have to count in ticks, by its own clock.
	process_mode = Node.PROCESS_MODE_ALWAYS


func _enter_tree() -> void:
	apply(load(DEFAULT_SETTINGS) as WindSettings)


func _process(delta: float) -> void:
	# TIME of the shaders wraps at the rollover of the project (a day, project.godot): so does this clock.
	shader_time = fposmod(shader_time + delta, float(ProjectSettings.get_setting(&"rendering/limits/time/time_rollover_secs", 3600.0)))


## Uses `new_settings` from now on, for every plant.
func apply(new_settings: WindSettings) -> void:
	settings = new_settings
	var values := settings.shader_values()
	for key in values:
		RenderingServer.global_shader_parameter_set(key, values[key])
	settings_changed.emit(settings)
