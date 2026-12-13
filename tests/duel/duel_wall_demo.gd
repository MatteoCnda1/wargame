extends Node3D
## Off-screen demo of the third person camera next to a wall: the player walks along a wall that
## is on the shoulder side, then turns on the spot. The camera has to shorten its shoulder offset
## instead of going into the wall, and come back once the wall is behind.
##   tools/render_offscreen.sh capture res://tests/duel/duel_wall_demo.tscn <dir> 240 30

@onready var duel: DuelGreybox = $Duel


func _ready() -> void:
	var player := duel.player
	var opponent := duel.dummy
	opponent.global_transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, -9.0))
	opponent.look_yaw = PI
	# A wall 0.5 m to the right of the player's path (the camera shoulder is on the right).
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.4, 4.0, 14.0)
	shape.shape = box
	wall.add_child(shape)
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = box.size
	mesh.mesh = box_mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.7, 0.45, 0.35)
	mesh.material_override = material
	wall.add_child(mesh)
	wall.position = Vector3(0.7, 2.0, -3.0)
	add_child(wall)
	player.set_controller(ScriptedController.new().look(0, 0.0, 0.0).run(0, false).move(0, Vector2(0.0, 1.0)).stop(150))
