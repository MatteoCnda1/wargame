extends Node3D
## Walks a camera at eye level along a path on a map, for a video that shows the
## plants moving in the wind. The path is a list of (x, z) points; the camera
## follows the ground under it (ray on the terrain collision) and looks a few
## meters ahead, with a light step bob.
##   tools/render_video.sh res://tests/map_view/walk_meadow.tscn <frames> <dir> <name>
## The scene keeps running; the capture ends it (--quit-after).

@export var map_scene: PackedScene
## Points (x, z) of the walk, in meters.
@export var path := PackedVector2Array()
## Walking speed in m/s and frames spent standing at the start.
@export var speed := 2.0
@export var hold := 30
@export var eye := 1.65
@export var fps := 30.0
## Meters ahead on the path the camera looks at, and how far it looks down.
@export var look_ahead := 7.0
@export var look_down := 0.25
@export var fov := 72.0
## Camera sideways turn in degrees, added to the heading (to see the plants against
## the wind rather than along it).
@export var yaw_offset := 0.0

var _camera := Camera3D.new()
var _frame := 0
var _lengths := PackedFloat32Array()
var _total := 0.0
var _ready_to_walk := false
var _floor := 0.0


func _ready() -> void:
	add_child(map_scene.instantiate())
	_camera.far = 3000.0
	_camera.fov = fov
	add_child(_camera)
	_camera.make_current()
	_lengths.append(0.0)
	for k in range(1, path.size()):
		_total += path[k].distance_to(path[k - 1])
		_lengths.append(_total)
	for f in 3:
		await get_tree().physics_frame
	_floor = _ground(path[0])
	_ready_to_walk = true


func _process(_delta: float) -> void:
	if not _ready_to_walk:
		return
	var walked := minf(maxf(float(_frame - hold), 0.0) * speed / fps, _total)
	var here := _point_at(walked)
	var ahead := _point_at(minf(walked + look_ahead, _total))
	if ahead.distance_to(here) < 0.5:
		ahead = here + (_point_at(_total) - _point_at(maxf(_total - 1.0, 0.0))).normalized() * look_ahead
	var ground := _ground(here)
	if not is_nan(ground):
		_floor = lerpf(_floor, ground, 0.3)
	var bob := sin(walked * TAU / 1.6) * 0.025 if _frame > hold else 0.0
	var position3 := Vector3(here.x, _floor + eye + bob, here.y)
	var direction := (ahead - here).normalized().rotated(deg_to_rad(yaw_offset))
	var target := Vector3(here.x + direction.x * look_ahead, _floor + eye - look_down * look_ahead * 0.2, here.y + direction.y * look_ahead)
	_camera.look_at_from_position(position3, target)
	_frame += 1


## Point of the path `distance` meters from its start.
func _point_at(distance: float) -> Vector2:
	for k in range(1, path.size()):
		if distance <= _lengths[k]:
			var span := maxf(_lengths[k] - _lengths[k - 1], 0.0001)
			return path[k - 1].lerp(path[k], (distance - _lengths[k - 1]) / span)
	return path[path.size() - 1]


func _ground(at: Vector2) -> float:
	var query := PhysicsRayQueryParameters3D.create(Vector3(at.x, 2000.0, at.y), Vector3(at.x, -500.0, at.y), 1)
	var hit := _camera.get_world_3d().direct_space_state.intersect_ray(query)
	return NAN if hit.is_empty() else (hit.position as Vector3).y
