extends Control
## Compares the gust the GPU computes (wind.gdshaderinc, wind_gust()) with the CPU twin the sound of the wind reads
## (WindField.gust), on a real GPU. Manual check (it needs a renderer), not part of the suite:
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh run res://tests/audio/wind_gpu_check.tscn 40
## Prints WIND_GPU lines: for each time, the mean and the largest difference over 256 x 256 points of a 2 km square.

const SIZE: int = 256
const SPAN: float = 2000.0
const TIMES: Array[float] = [5.0, 600.0, 3600.0, 80000.0]

var _rect := ColorRect.new()
var _material := ShaderMaterial.new()
var _step: int = 0


func _ready() -> void:
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
#include "res://game/world/vegetation/wind.gdshaderinc"
uniform float span;
uniform float time_value;
uniform vec2 origin;
void fragment() {
	vec2 world = origin + UV * span;
	float g = wind_gust(world, time_value);
	COLOR = vec4(g, g, g, 1.0);
}
"""
	_material.shader = shader
	_rect.material = _material
	_rect.size = Vector2(SIZE, SIZE)
	add_child(_rect)
	get_window().size = Vector2i(SIZE, SIZE)
	get_window().content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED


func _process(_delta: float) -> void:
	if _step > 0 and _step <= TIMES.size():
		_report(TIMES[_step - 1])
	if _step >= TIMES.size():
		get_tree().quit()
		return
	_material.set_shader_parameter(&"span", SPAN)
	_material.set_shader_parameter(&"time_value", TIMES[_step])
	_material.set_shader_parameter(&"origin", Vector2(-1000.0, -1000.0))
	_step += 1


func _report(time: float) -> void:
	var image := get_viewport().get_texture().get_image()
	var settings := (get_node("/root/Wind").get(&"settings") as WindSettings)
	var sum := 0.0
	var worst := 0.0
	var big := 0
	for iy in range(2, SIZE - 2, 4):
		for ix in range(2, SIZE - 2, 4):
			var uv := Vector2((float(ix) + 0.5) / float(SIZE), (float(iy) + 0.5) / float(SIZE))
			var world := Vector2(-1000.0, -1000.0) + uv * SPAN
			var cpu := WindField.gust(settings, world, time)
			var gpu := image.get_pixel(ix, iy).r
			var diff := absf(cpu - gpu)
			sum += diff
			worst = maxf(worst, diff)
			big += 1 if diff > 0.05 else 0
	var n := (SIZE / 4) * (SIZE / 4)
	print("WIND_GPU t=%.0f s: mean |cpu - gpu| %.4f, worst %.3f, %d of %d points off by more than 0.05" % [time, sum / n, worst, big, n])
