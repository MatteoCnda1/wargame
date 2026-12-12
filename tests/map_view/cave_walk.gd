extends Node3D
## Walks a camera at eye level from outside a cave opening, through its mouth and
## some meters into the tunnel, for a video of the approach. One opening per
## scene (`entrance_index`: the order of the "Entrance*" nodes under "Caves").
##   tools/render_offscreen.sh capture res://tests/map_view/cave_walk_0.tscn <dir> <frames> 30
## then ffmpeg on the frames. The walk lasts (start_out + end_in) / speed seconds
## after `hold` frames of standing still; the scene keeps running (no quit):
## --quit-after of the capture ends it.

@export var map_scene: PackedScene
@export var entrance_index := 0
## Meters out of the mouth where the walk starts, and meters into the tunnel
## where it stops.
@export var start_out := 32.0
@export var end_in := 12.0
## Walking speed in m/s and frames spent standing at the start.
@export var speed := 2.5
@export var hold := 30
@export var eye := 1.65
@export var fps := 30.0

var _camera := Camera3D.new()
var _mouth := Vector3.ZERO
var _out := Vector3.FORWARD
var _frame := 0
var _floor := 0.0
var _ready_to_walk := false


func _ready() -> void:
	var map := map_scene.instantiate()
	add_child(map)
	var holders: Array[Node] = []
	for cave in map.get_node("Caves").get_children():
		for holder in cave.get_children():
			if String(holder.name).begins_with("Entrance"):
				holders.append(holder)
	var holder := holders[entrance_index]
	_mouth = holder.get_meta(&"mouth")
	_out = holder.get_meta(&"out")
	_camera.far = 3000.0
	_camera.fov = 70.0
	add_child(_camera)
	_camera.make_current()
	for f in 3:
		await get_tree().physics_frame
	_floor = _ground(_mouth + _out * start_out, 2000.0, 2500.0)
	_ready_to_walk = true


func _process(_delta: float) -> void:
	if not _ready_to_walk:
		return
	var walked := maxf(float(_frame - hold), 0.0) * speed / fps
	var u := start_out - minf(walked, start_out + end_in)
	var at := _mouth + _out * u
	var outside := u > 0.5
	var ground := _ground(at, 2000.0, 2500.0) if outside else _ground(at, _floor + 1.2, 3.0)
	if not is_nan(ground):
		_floor = lerpf(_floor, ground, 0.2)
	at.y = _floor + eye
	var ahead := _mouth + _out * (u - 6.0)
	ahead.y = _floor + eye - 0.1
	_camera.look_at_from_position(at, ahead)
	_frame += 1


## Height of the ground under `at`, from the altitude `top` down over `length`;
## NAN when nothing is hit (the last floor is kept then).
func _ground(at: Vector3, top: float, length: float) -> float:
	var query := PhysicsRayQueryParameters3D.create(Vector3(at.x, top, at.z), Vector3(at.x, top - length, at.z), 1)
	var hit := _camera.get_world_3d().direct_space_state.intersect_ray(query)
	return NAN if hit.is_empty() else (hit.position as Vector3).y
