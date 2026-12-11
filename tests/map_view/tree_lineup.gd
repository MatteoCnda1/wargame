extends Node3D
## Shows every generated tree variant in a row, each LOD side by side, on flat
## ground with the day environment. Used with map_tour.gd for visual checks.

const TREES_DIR := "res://assets/models/vegetation/trees"
const ENVIRONMENT := "res://game/world/environment/day_environment.tscn"


func _ready() -> void:
	add_child((load(ENVIRONMENT) as PackedScene).instantiate())
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400, 400)
	ground.mesh = plane
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.3, 0.38, 0.2)
	ground.material_override = mat
	add_child(ground)
	var row := 0
	for file in DirAccess.get_files_at(TREES_DIR):
		if not file.ends_with(".tscn"):
			continue
		var scene := load(TREES_DIR.path_join(file)) as PackedScene
		for lod in 3:
			var tree := scene.instantiate() as Node3D
			for k in tree.get_child_count():
				(tree.get_child(k) as Node3D).visible = k == lod
			tree.position = Vector3(lod * 22.0, 0.0, -row * 22.0)
			add_child(tree)
		row += 1
