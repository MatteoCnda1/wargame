extends Node3D
## Shows the generated plants (reeds, cattails, meadow flowers) on flat ground, next
## to a 1.8 m capsule: one row per plant style, one column per variant, the three
## LODs one behind the other in the last row of each. Used with
## plant_lineup_tour.tscn to check sizes, colours, LOD continuity and pivots.

const STYLES: Array[String] = ["stump_cut", "stump_broken", "stump_rotten", "bush", "reed", "cattail", "daisy", "buttercup", "cornflower", "poppy"]
## Styles whose scenes are not in PLANT_DIR.
const OTHER_DIRS := {
	"bush": "res://assets/models/vegetation/trees",
	"stump_cut": "res://assets/models/vegetation/stumps",
	"stump_broken": "res://assets/models/vegetation/stumps",
	"stump_rotten": "res://assets/models/vegetation/stumps",
}
const PLANT_DIR := "res://assets/models/vegetation/plants"
const ENVIRONMENT := "res://game/world/environment/day_environment.tscn"
const COLUMN := 2.4
const ROW := 3.0


func _ready() -> void:
	add_child((load(ENVIRONMENT) as PackedScene).instantiate())
	var ground := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(300, 300)
	ground.mesh = plane
	var ground_material := StandardMaterial3D.new()
	ground_material.albedo_color = Color(0.3, 0.38, 0.2)
	ground.material_override = ground_material
	add_child(ground)
	var capsule := MeshInstance3D.new()
	var shape := CapsuleMesh.new()
	shape.height = 1.8
	shape.radius = 0.25
	capsule.mesh = shape
	capsule.position = Vector3(-1.5, 0.9, 0.0)
	add_child(capsule)
	for s in STYLES.size():
		var variant := 0
		var dir: String = OTHER_DIRS.get(STYLES[s], PLANT_DIR)
		while ResourceLoader.exists("%s/%s_%d.tscn" % [dir, STYLES[s], variant]):
			var scene := load("%s/%s_%d.tscn" % [dir, STYLES[s], variant]) as PackedScene
			for lod in 3:
				var plant := scene.instantiate() as Node3D
				for k in plant.get_child_count():
					(plant.get_child(k) as Node3D).visible = k == lod
				plant.position = Vector3(variant * COLUMN * (1.6 if s == 3 else 1.0), 0.0, -s * ROW - lod * (2.4 if s == 3 else 0.9))
				add_child(plant)
			variant += 1
