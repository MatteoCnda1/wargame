extends Node3D
## Loads a map scene and adds the debug camera and overlay, to look around a map.

@export var map_scene: PackedScene
@export var camera_position := Vector3(0, 60, 200)
@export var camera_target := Vector3(0, 20, 0)


func _ready() -> void:
	add_child(map_scene.instantiate())
	var camera := DebugFreeCamera.new()
	camera.far = 3000.0
	add_child(camera)
	camera.look_at_from_position(camera_position, camera_target)
	camera.make_current()
	add_child(DebugOverlay.new())
