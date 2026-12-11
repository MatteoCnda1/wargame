extends Node3D
## Shows every low vegetation variant (ferns, shrubs, dead branches, stumps) with
## its three LODs side by side, next to a 1.8 m capsule, on flat ground. One row
## per group, variants one after the other. Used with low_vegetation_lineup_tour.tscn
## to check real sizes, LOD continuity and pivots (every base must touch the ground).

const GROUPS: Array[String] = ["ferns", "shrubs", "branches", "stumps"]
## Distance between two LODs of the same variant, per group.
const LOD_SPACING: Array[float] = [1.3, 3.0, 1.6, 2.0]
## Rotation about Y per group: long branches are turned to lie across the view.
const YAW_DEGREES: Array[float] = [0.0, 0.0, 90.0, 0.0]
const ROW_DEPTH := 10.0
const VARIANT_GAP := 1.0
const FIRST_VARIANT_X := 2.0
const ENVIRONMENT := "res://game/world/environment/day_environment.tscn"
const VEGETATION_DIR := "res://assets/models/vegetation"


func _ready() -> void:
	add_child((load(ENVIRONMENT) as PackedScene).instantiate())
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(400, 400)
	ground.mesh = plane
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color(0.3, 0.38, 0.2)
	ground.material_override = ground_material
	add_child(ground)
	for g in GROUPS.size():
		var dir := VEGETATION_DIR.path_join(GROUPS[g])
		var files := Array(DirAccess.get_files_at(dir)).filter(func(f: String) -> bool: return f.ends_with(".tscn"))
		files.sort()
		var z := -g * ROW_DEPTH
		var reference := MeshInstance3D.new()
		var capsule := CapsuleMesh.new()
		capsule.height = 1.8
		capsule.radius = 0.25
		reference.mesh = capsule
		reference.position = Vector3(0.0, 0.9, z)
		add_child(reference)
		for v in files.size():
			var scene := load(dir.path_join(files[v])) as PackedScene
			var base_x := FIRST_VARIANT_X + v * (3.0 * LOD_SPACING[g] + VARIANT_GAP)
			for lod in 3:
				var plant := scene.instantiate() as Node3D
				for k in plant.get_child_count():
					(plant.get_child(k) as Node3D).visible = k == lod
				plant.position = Vector3(base_x + lod * LOD_SPACING[g], 0.0, z)
				plant.rotation_degrees.y = YAW_DEGREES[g]
				add_child(plant)
