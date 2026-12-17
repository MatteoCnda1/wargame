class_name BladeClashView
extends Node
## The sparks of two blades that meet (provisional greybox look, docs/TECH.md 5.13): a short burst of small hot points at the point of
## contact, more and faster with the strength of the clash. Presentation only: it reads `Unit.blades_met`, never writes to the unit.
## Both units emit the signal for the same clash; the unit with the lower id draws it. The number of bursts alive at once is limited
## (a battle of 150 does not pay for a hundred bursts).

## Bursts alive at the same time, all views together.
const MAX_BURSTS: int = 24
const BURST_SECONDS: float = 0.4
const MIN_POINTS: int = 8
const MAX_POINTS: int = 28

static var alive: int = 0
## Bursts drawn since the start (tests).
static var drawn: int = 0

var _unit: Unit
var _mesh: BoxMesh
var _material: StandardMaterial3D


func bind(unit: Unit) -> void:
	if _unit != null and is_instance_valid(_unit) and _unit.blades_met.is_connected(_on_blades_met):
		_unit.blades_met.disconnect(_on_blades_met)
	_unit = unit
	if _unit != null:
		_unit.blades_met.connect(_on_blades_met)


func _exit_tree() -> void:
	if _unit != null and is_instance_valid(_unit) and _unit.blades_met.is_connected(_on_blades_met):
		_unit.blades_met.disconnect(_on_blades_met)


func _on_blades_met(other: Unit, point: Vector3, strength: float, _u_self: float, _u_other: float) -> void:
	if other == null or _unit == null or _unit.unit_id > other.unit_id or alive >= MAX_BURSTS or not is_inside_tree():
		return
	burst(point, strength, (_unit.global_position - other.global_position))


## One burst of sparks at `point`, thrown out along `away` (sideways, a little up) and spread wide.
func burst(point: Vector3, strength: float, away: Vector3) -> CPUParticles3D:
	if _mesh == null:
		_mesh = BoxMesh.new()
		_mesh.size = Vector3(0.012, 0.012, 0.03)
		_material = StandardMaterial3D.new()
		_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_material.albedo_color = Color(1.0, 0.78, 0.35)
		_mesh.material = _material
	var power: float = clampf(strength, 0.0, 1.0)
	var sparks := CPUParticles3D.new()
	sparks.top_level = true
	sparks.one_shot = true
	sparks.explosiveness = 1.0
	sparks.amount = int(lerpf(float(MIN_POINTS), float(MAX_POINTS), power))
	sparks.lifetime = BURST_SECONDS
	sparks.mesh = _mesh
	sparks.local_coords = false
	sparks.direction = Vector3(away.x, 0.0, away.z).normalized() + Vector3.UP * 0.4
	sparks.spread = 75.0
	sparks.initial_velocity_min = lerpf(1.5, 3.0, power)
	sparks.initial_velocity_max = lerpf(3.0, 7.0, power)
	sparks.gravity = Vector3(0.0, -9.8, 0.0)
	sparks.scale_amount_min = 0.6
	sparks.scale_amount_max = 1.4
	sparks.emitting = true
	add_child(sparks)
	sparks.global_position = point
	alive += 1
	drawn += 1
	# The burst counts itself out whatever frees it (its time, the unit leaving the scene).
	sparks.tree_exited.connect(_burst_gone)
	get_tree().create_timer(BURST_SECONDS + 0.1).timeout.connect(sparks.queue_free)
	return sparks


static func _burst_gone() -> void:
	alive = maxi(alive - 1, 0)
