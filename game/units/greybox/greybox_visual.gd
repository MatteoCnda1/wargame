class_name GreyboxVisual
extends Node3D
## Placeholder visual for a Unit: a capsule, a sword and a shield made of boxes.
## It implements the same interface as the real UnitVisual (docs/TECH.md 5.1), so the simulation
## never knows which one it drives:
##   get_socket(name), weapon_trace_points(), hitbox_bones(), start_ragdoll(impulse)
## plus the optional hooks bind_unit(unit), advance_pose(), set_first_person(on), reset_visual(),
## and the optional weapon_blade_samples(count) used by the weapon trace.
##
## The sword and shield are posed by code from the unit's combat_state and state_progress, once per
## tick (advance_pose, called at the end of Unit.simulate_tick): fully deterministic, so the blade
## is at the same place at every tick whatever the frame rate.

const PALETTE: Array[Color] = [
	Color(0.25, 0.45, 0.85), Color(0.85, 0.25, 0.25), Color(0.3, 0.7, 0.35),
	Color(0.9, 0.75, 0.2), Color(0.6, 0.35, 0.8),
]

## Sword pose = [hand x, hand y, hand z, blade yaw (deg, + = right), blade elevation (deg)].
## The blade direction is (sin yaw cos el, sin el, -cos yaw cos el) in the unit's local frame.
const POSE_IDLE: PackedFloat32Array = [0.32, 1.05, -0.40, 25.0, 55.0]
const POSE_BLOCK_SWORD: PackedFloat32Array = [0.40, 1.0, -0.25, 30.0, 70.0]
const POSE_STAGGER: PackedFloat32Array = [0.30, 0.85, -0.10, 40.0, 100.0]
## Windup and end poses of the three light attacks, then the heavy one.
const WINDUP_POSES: Array[PackedFloat32Array] = [
	[0.50, 1.25, -0.20, 100.0, 15.0],  # light 1: from the right
	[-0.35, 1.25, -0.20, -100.0, 10.0],  # light 2: back from the left
	[0.12, 1.75, 0.00, 0.0, 115.0],  # light 3: overhead, on the centre line (the head is only 34 cm wide)
	[0.12, 1.85, 0.05, 0.0, 130.0],  # heavy: high behind the head
]
const END_POSES: Array[PackedFloat32Array] = [
	[-0.25, 1.15, -0.55, -70.0, -5.0],
	[0.35, 1.10, -0.55, 75.0, -10.0],
	[0.08, 1.35, -0.60, 0.0, -35.0],
	[0.12, 1.30, -0.85, 0.0, -40.0],
]
## Shield pose = [x, y, z, yaw deg].
const SHIELD_IDLE: PackedFloat32Array = [-0.42, 1.05, -0.22, 55.0]
const SHIELD_BLOCK: PackedFloat32Array = [-0.08, 1.15, -0.62, 0.0]

const DEFAULT_GEAR: DroppedGearProfile = preload("res://game/data/visual/dropped_gear.tres")
const IDLE_BLEND_TICKS: int = 10
## The eyes never leave this horizontal distance from the unit's axis, whatever the lean: the first
## person camera sits there and the capsule has a radius of 0.35 m.
const MAX_HEAD_OFFSET: float = 0.22
const HEAD_HEIGHT: float = 1.62

const GROUND_ZONES: Array[Dictionary] = [
	{"name": "head", "zone": Unit.Zone.HEAD, "pos": Vector3(0, 1.62, 0), "sphere": 0.17},
	{"name": "torso", "zone": Unit.Zone.TORSO, "pos": Vector3(0, 1.15, 0), "box": Vector3(0.56, 0.6, 0.36)},
	{"name": "arm_l", "zone": Unit.Zone.ARMS, "pos": Vector3(-0.4, 1.15, 0), "box": Vector3(0.16, 0.55, 0.2)},
	{"name": "arm_r", "zone": Unit.Zone.ARMS, "pos": Vector3(0.4, 1.15, 0), "box": Vector3(0.16, 0.55, 0.2)},
	{"name": "legs", "zone": Unit.Zone.LEGS, "pos": Vector3(0, 0.4, 0), "box": Vector3(0.5, 0.8, 0.36)},
]

var unit: Unit

var _body: Node3D
var _body_mesh: MeshInstance3D
var _head_mesh: MeshInstance3D
var _nose_mesh: MeshInstance3D
var _material: StandardMaterial3D
var _weapon_socket: Node3D
var _shield_socket: Node3D
var _head_socket: Marker3D
var _guard: Marker3D
var _tip: Marker3D
var _hitboxes: Array[Hitbox] = []
var _hitbox_base_y: Array[float] = []
var _base_color: Color = Color(0.6, 0.6, 0.65)

var _pose: PackedFloat32Array = POSE_IDLE.duplicate()
## The sword pose of the previous tick, for weapon_blade_samples().
var _pose_previous: PackedFloat32Array = POSE_IDLE.duplicate()
var _pose_from: PackedFloat32Array = POSE_IDLE.duplicate()
var _shield: PackedFloat32Array = SHIELD_IDLE.duplicate()
var _shield_from: PackedFloat32Array = SHIELD_IDLE.duplicate()
var _ticks_in_state: int = 0
var _crouch_amount: float = 0.0
var _flash: int = 0
var _first_person: bool = false
var _pose_dirty: bool = true
var _crouch_applied: float = -1.0
var _body_settled: bool = false
var _last_velocity: Vector3 = Vector3(INF, INF, INF)
var _last_yaw: float = INF
var _ragdoll: bool = false
var _ragdoll_ticks: int = 0
var _ragdoll_axis: Vector3 = Vector3.RIGHT
var _ragdoll_push: Vector3 = Vector3.ZERO
@export var gear_profile: DroppedGearProfile = DEFAULT_GEAR
var _dropped: Array[DroppedGear] = []


func _ready() -> void:
	_build()


# --- Interface of the real UnitVisual ----------------------------------------------------------

func get_socket(socket_name: StringName) -> Node3D:
	match socket_name:
		&"weapon_r":
			return _weapon_socket
		&"shield_l":
			return _shield_socket
		&"head":
			return _head_socket
	return null


## [guard, tip] of the blade.
func weapon_trace_points() -> Array[Node3D]:
	return [_guard, _tip]


## Greybox hitboxes are not bone-attached: the capsule carries them (name -> Unit.Zone).
func hitbox_bones() -> Dictionary:
	var zones: Dictionary = {}
	for hitbox: Hitbox in _hitboxes:
		zones[hitbox.name] = hitbox.zone
	return zones


## Optional interface of the weapon trace: `count` blades between the sword pose of the previous
## tick and the current one, in world space ([guard, tip] x count, oldest first). Evaluated exactly
## in the pose parameters (hand position, blade angles), so the trace sees the real arc.
func weapon_blade_samples(count: int) -> PackedVector3Array:
	var samples := PackedVector3Array()
	if count < 1 or unit == null:
		return samples
	var weapon := unit.equipment.weapon
	var grip := weapon.grip_length if weapon != null else 0.2
	var blade := weapon.blade_length if weapon != null else 0.9
	for i: int in range(1, count + 1):
		var weight := float(i) / float(count + 1)
		var local_transform := _pose_transform(_lerp_pose(_pose_previous, _pose, weight))
		var world_transform := global_transform * local_transform
		samples.append(world_transform * Vector3(0.0, grip, 0.0))
		samples.append(world_transform * Vector3(0.0, grip + blade, 0.0))
	return samples


func start_ragdoll(impulse: Vector3) -> void:
	var push := Vector3(impulse.x, 0.0, impulse.z)
	if push.length_squared() < 0.0001:
		push = Vector3.FORWARD
	_ragdoll_push = push.normalized()
	# Rotate about this axis to topple towards the push direction (in world space).
	_ragdoll_axis = Vector3.UP.cross(_ragdoll_push).normalized()
	_ragdoll = true
	_ragdoll_ticks = 0


# --- Optional hooks ---------------------------------------------------------------------------

func bind_unit(owner_unit: Unit) -> void:
	unit = owner_unit
	_base_color = PALETTE[unit.army_id % PALETTE.size()]
	_material.albedo_color = _base_color
	for hitbox: Hitbox in _hitboxes:
		hitbox.unit = unit
	var weapon := unit.equipment.weapon
	if weapon != null:
		_set_blade(weapon.grip_length, weapon.blade_length)
	unit.combat_state_changed.connect(_on_state_changed)
	unit.attack_upgraded.connect(_on_attack_upgraded)
	unit.hit_received.connect(_on_hit_received)
	unit.died.connect(_on_died)


func set_first_person(enabled: bool) -> void:
	_first_person = enabled
	_body_mesh.visible = not enabled
	_head_mesh.visible = not enabled
	_nose_mesh.visible = not enabled


func reset_visual() -> void:
	for piece: DroppedGear in _dropped:
		if is_instance_valid(piece):
			piece.queue_free()
	_dropped.clear()
	_weapon_socket.visible = true
	_shield_socket.visible = true
	_ragdoll = false
	_ragdoll_ticks = 0
	_body.rotation = Vector3.ZERO
	_body.position = Vector3.ZERO
	_pose = POSE_IDLE.duplicate()
	_pose_previous = _pose
	_pose_from = _pose
	_shield = SHIELD_IDLE.duplicate()
	_shield_from = _shield
	_flash = 0
	_material.albedo_color = _base_color
	_pose_dirty = true
	_body_settled = false
	_last_velocity = Vector3(INF, INF, INF)
	_apply_transforms()


## Evaluates the pose for the current state. Called once at the end of every unit tick.
## Cheap when nothing changes (a standing unit writes no transform at all): 150 units are ticked
## every 1/60 s.
func advance_pose() -> void:
	if unit == null:
		return
	_ticks_in_state += 1
	var state := unit.combat_state
	_pose_previous = _pose
	var steady := state == Unit.CombatState.IDLE and _ticks_in_state > IDLE_BLEND_TICKS and not _pose_dirty
	if not steady:
		_update_sword_pose()
		_update_shield_pose()
		_pose_dirty = true
	_update_body()
	if _pose_dirty:
		_apply_pose_transforms()
		_pose_dirty = state != Unit.CombatState.IDLE or _ticks_in_state <= IDLE_BLEND_TICKS
	if _flash > 0:
		_flash -= 1
		_material.albedo_color = _base_color.lerp(Color(1.0, 0.2, 0.15), float(_flash) / 6.0)


# --- Pose evaluation ---------------------------------------------------------------------------

func _update_sword_pose() -> void:
	var progress := unit.state_progress
	var index := _attack_pose_index()
	match unit.combat_state:
		Unit.CombatState.IDLE:
			_pose = _lerp_pose(_pose_from, POSE_IDLE, _smooth(minf(1.0, float(_ticks_in_state) / float(IDLE_BLEND_TICKS))))
		Unit.CombatState.WINDUP:
			_pose = _lerp_pose(_pose_from, WINDUP_POSES[index], _smooth(progress))
		Unit.CombatState.ACTIVE:
			_pose = _lerp_pose(WINDUP_POSES[index], END_POSES[index], _smooth(progress))
		Unit.CombatState.RECOVERY:
			_pose = _lerp_pose(END_POSES[index], POSE_IDLE, _smooth(progress))
		Unit.CombatState.BLOCKING:
			_pose = _lerp_pose(_pose_from, POSE_BLOCK_SWORD, _smooth(progress))
		Unit.CombatState.BLOCK_IMPACT:
			_pose = POSE_BLOCK_SWORD.duplicate()
		Unit.CombatState.DODGING:
			_pose = _lerp_pose(_pose_from, POSE_IDLE, _smooth(progress))
		Unit.CombatState.STAGGERED:
			_pose = _lerp_pose(_pose_from, POSE_STAGGER, _smooth(minf(1.0, progress * 4.0)))
		Unit.CombatState.DEAD:
			pass


func _update_shield_pose() -> void:
	var progress := unit.state_progress
	match unit.combat_state:
		Unit.CombatState.BLOCKING:
			_shield = _lerp_pose(_shield_from, SHIELD_BLOCK, _smooth(progress))
		Unit.CombatState.BLOCK_IMPACT:
			var recoil := sin(progress * PI) * 0.12
			_shield = SHIELD_BLOCK.duplicate()
			_shield[2] += recoil
			_shield[1] -= recoil * 0.3
		Unit.CombatState.DEAD:
			pass
		Unit.CombatState.STAGGERED:
			_shield = _lerp_pose(_shield_from, SHIELD_IDLE, _smooth(minf(1.0, progress * 4.0)))
		_:
			_shield = _lerp_pose(_shield_from, SHIELD_IDLE, _smooth(minf(1.0, float(_ticks_in_state) / 8.0)))


func _update_body() -> void:
	# Crouch height, eased in 6 ticks.
	var crouch_target := 1.0 if unit.is_crouching else 0.0
	_crouch_amount = move_toward(_crouch_amount, crouch_target, 1.0 / 6.0)
	if _crouch_amount != _crouch_applied:
		_crouch_applied = _crouch_amount
		_apply_crouch()
	if _ragdoll:
		_ragdoll_ticks += 1
		var fall := _smooth(minf(1.0, float(_ragdoll_ticks) / 40.0))
		# Rotation is expressed in the unit's local frame: bring the world axis into it.
		var local_axis := (global_transform.basis.inverse() * _ragdoll_axis).normalized()
		_body.basis = Basis(local_axis, fall * PI * 0.5)
		_body.position = Vector3(0.0, unit.stats.radius * fall, 0.0)
		return
	var state := unit.combat_state
	var animated := state == Unit.CombatState.DODGING or state == Unit.CombatState.STAGGERED or state == Unit.CombatState.ACTIVE
	var velocity := unit.velocity
	if not animated and velocity == _last_velocity and unit.look_yaw == _last_yaw and _crouch_amount == _crouch_applied \
			and _body_settled:
		return # same speed, same facing, nothing animated: same lean
	_last_velocity = velocity
	_last_yaw = unit.look_yaw
	var local_velocity := global_transform.basis.inverse() * velocity
	var lean_x := clampf(local_velocity.z / 6.0, -1.0, 1.0) * 0.10
	var lean_z := clampf(-local_velocity.x / 6.0, -1.0, 1.0) * 0.08
	var progress := unit.state_progress
	if state == Unit.CombatState.DODGING:
		var wave := sin(progress * PI) * 0.3
		lean_x -= unit.dodge_direction.y * wave
		lean_z -= unit.dodge_direction.x * wave
	elif state == Unit.CombatState.STAGGERED:
		lean_x += 0.35 * sin(minf(1.0, progress * 2.0) * PI)
	elif state == Unit.CombatState.ACTIVE:
		lean_x -= 0.12 * sin(progress * PI)
	# Keep the eyes inside the capsule: the camera is there in first person.
	var lean := Vector2(lean_x, lean_z)
	var max_lean := asin(MAX_HEAD_OFFSET / HEAD_HEIGHT)
	if lean.length() > max_lean:
		lean = lean.normalized() * max_lean
	_body.rotation = Vector3(lean.x, 0.0, lean.y)
	_body.position = Vector3(0.0, -0.1 * _crouch_amount, 0.0)
	_body_settled = true


func _apply_pose_transforms() -> void:
	_weapon_socket.transform = _pose_transform(_pose)
	_shield_socket.transform = Transform3D(Basis(Vector3.UP, deg_to_rad(_shield[3])), Vector3(_shield[0], _shield[1], _shield[2]))


func _apply_crouch() -> void:
	var crouch_scale := 1.0 - 0.33 * _crouch_amount
	_head_socket.position = Vector3(0.0, 1.62 * crouch_scale, 0.0)
	for i: int in _hitboxes.size():
		var base := _hitboxes[i].position
		_hitboxes[i].position = Vector3(base.x, _hitbox_base_y[i] * crouch_scale, base.z)
	_body_settled = false


func _apply_transforms() -> void:
	_apply_pose_transforms()
	_apply_crouch()
	_crouch_applied = _crouch_amount


func _attack_pose_index() -> int:
	if unit.attack_kind == Unit.AttackKind.HEAVY:
		return 3
	return clampi(unit.combo_index, 0, 2)


static func _smooth(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


static func _lerp_pose(a: PackedFloat32Array, b: PackedFloat32Array, t: float) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(a.size())
	for i: int in a.size():
		out[i] = lerpf(a[i], b[i], t)
	return out


static func _pose_transform(pose: PackedFloat32Array) -> Transform3D:
	var yaw := deg_to_rad(pose[3])
	var elevation := deg_to_rad(pose[4])
	var direction := Vector3(sin(yaw) * cos(elevation), sin(elevation), -cos(yaw) * cos(elevation)).normalized()
	var basis := Basis(Quaternion(Vector3.UP, direction))
	return Transform3D(basis, Vector3(pose[0], pose[1], pose[2]))


# --- Unit signals -------------------------------------------------------------------------------

func _on_state_changed(_state: Unit.CombatState) -> void:
	_pose_from = _pose
	_shield_from = _shield
	_ticks_in_state = 0


func _on_attack_upgraded(_kind: Unit.AttackKind) -> void:
	# A light attack upgraded to a heavy one restarts its windup from the raised pose.
	_pose_from = _pose


func _on_hit_received(_info: HitInfo) -> void:
	_flash = 6


func _on_died(info: HitInfo) -> void:
	var push := info.direction if info != null else Vector3.FORWARD
	start_ragdoll(push)
	_drop_gear(push)


## Purely visual: the sword and the shield have no hand or arm to hang on, so both fall as rigid
## bodies (DroppedGear) with the speed of the blade and a share of the death push.
func _drop_gear(push: Vector3) -> void:
	if gear_profile == null or unit == null or not _weapon_socket.visible:
		return
	var parent: Node = unit.get_parent()
	if parent == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([unit.unit_id, 11])
	var weapon := unit.equipment.weapon
	var grip := weapon.grip_length if weapon != null else 0.2
	var blade := weapon.blade_length if weapon != null else 0.9
	var hand_now: Vector3 = global_transform * _pose_transform(_pose).origin
	var hand_before: Vector3 = global_transform * _pose_transform(_pose_previous).origin
	var launch: Vector3 = unit.velocity + (hand_now - hand_before) * 60.0 * gear_profile.hand_velocity_share \
			+ Vector3(push.x, 0.0, push.z).normalized() * gear_profile.push_velocity_scale * gear_profile.greybox_sword_push_share
	var tumble := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)).normalized() * gear_profile.sword_spin
	_dropped.append(DroppedGear.drop_sword(parent, _weapon_socket.global_transform, grip, blade, launch, tumble, gear_profile))
	_weapon_socket.visible = false
	if gear_profile.drop_shield_without_arm:
		var shield_launch: Vector3 = unit.velocity + Vector3(push.x, 0.0, push.z).normalized() * gear_profile.push_velocity_scale * gear_profile.greybox_shield_push_share
		var shield_tumble := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-0.3, 0.3), rng.randf_range(-1.0, 1.0)).normalized() * gear_profile.shield_spin
		_dropped.append(DroppedGear.drop_shield(parent, _shield_socket.global_transform, shield_launch, shield_tumble, gear_profile, gear_profile.greybox_shield_size))
		_shield_socket.visible = false


# --- Construction ----------------------------------------------------------------------------

func _build() -> void:
	_material = StandardMaterial3D.new()
	_material.albedo_color = _base_color
	_material.roughness = 0.85
	var metal := StandardMaterial3D.new()
	metal.albedo_color = Color(0.75, 0.77, 0.8)
	metal.metallic = 0.8
	metal.roughness = 0.35
	var wood := StandardMaterial3D.new()
	wood.albedo_color = Color(0.42, 0.28, 0.16)
	var skin := StandardMaterial3D.new()
	skin.albedo_color = Color(0.85, 0.7, 0.58)

	_body = Node3D.new()
	_body.name = "Body"
	add_child(_body)

	var capsule := CapsuleMesh.new()
	capsule.radius = 0.35
	capsule.height = 1.5
	_body_mesh = _mesh_node(capsule, _material)
	_body_mesh.name = "BodyMesh"
	_body_mesh.position = Vector3(0.0, 0.75, 0.0)
	_body.add_child(_body_mesh)

	var head := SphereMesh.new()
	head.radius = 0.17
	head.height = 0.34
	_head_mesh = _mesh_node(head, skin)
	_head_mesh.name = "HeadMesh"
	_head_mesh.position = Vector3(0.0, 1.62, 0.0)
	_body.add_child(_head_mesh)

	# A small box on the chest shows which way the unit faces.
	var nose := BoxMesh.new()
	nose.size = Vector3(0.12, 0.1, 0.16)
	_nose_mesh = _mesh_node(nose, skin)
	_nose_mesh.name = "Nose"
	_nose_mesh.position = Vector3(0.0, 1.62, -0.2)
	_body.add_child(_nose_mesh)

	_head_socket = Marker3D.new()
	_head_socket.name = "head"
	_head_socket.position = Vector3(0.0, 1.62, 0.0)
	_body.add_child(_head_socket) # follows the lean and the fall of the body

	_weapon_socket = Node3D.new()
	_weapon_socket.name = "weapon_r"
	add_child(_weapon_socket)
	_add_box(_weapon_socket, "Grip", Vector3(0.04, 1.0, 0.04), Vector3.ZERO, wood)
	_add_box(_weapon_socket, "Guard", Vector3(0.24, 0.035, 0.06), Vector3.ZERO, metal)
	_add_box(_weapon_socket, "Blade", Vector3(0.075, 1.0, 0.016), Vector3.ZERO, metal)
	_guard = Marker3D.new()
	_guard.name = "TraceGuard"
	_weapon_socket.add_child(_guard)
	_tip = Marker3D.new()
	_tip.name = "TraceTip"
	_weapon_socket.add_child(_tip)
	_set_blade(0.2, 0.9)

	_shield_socket = Node3D.new()
	_shield_socket.name = "shield_l"
	add_child(_shield_socket)
	var shield_material := StandardMaterial3D.new()
	shield_material.albedo_color = _base_color.darkened(0.35)
	_add_box(_shield_socket, "Plate", Vector3(0.55, 0.7, 0.06), Vector3.ZERO, shield_material)
	_add_box(_shield_socket, "Boss", Vector3(0.14, 0.14, 0.05), Vector3(0.0, 0.0, -0.05), metal)

	for zone_def: Dictionary in GROUND_ZONES:
		_add_hitbox(zone_def)
	_apply_transforms()


## Sizes the sword boxes and the two trace markers (guard and tip) from the weapon data.
func _set_blade(grip: float, blade: float) -> void:
	var grip_node := _weapon_socket.get_node("Grip") as MeshInstance3D
	(grip_node.mesh as BoxMesh).size = Vector3(0.04, grip, 0.04)
	grip_node.position = Vector3(0.0, grip * 0.5, 0.0)
	(_weapon_socket.get_node("Guard") as Node3D).position = Vector3(0.0, grip, 0.0)
	var blade_node := _weapon_socket.get_node("Blade") as MeshInstance3D
	(blade_node.mesh as BoxMesh).size = Vector3(0.075, blade, 0.016)
	blade_node.position = Vector3(0.0, grip + blade * 0.5, 0.0)
	_guard.position = Vector3(0.0, grip, 0.0)
	_tip.position = Vector3(0.0, grip + blade, 0.0)


func _add_hitbox(zone_def: Dictionary) -> void:
	var hitbox := Hitbox.new()
	hitbox.name = zone_def["name"]
	hitbox.zone = zone_def["zone"]
	hitbox.position = zone_def["pos"]
	var shape_node := CollisionShape3D.new()
	if zone_def.has("sphere"):
		var sphere := SphereShape3D.new()
		sphere.radius = zone_def["sphere"]
		shape_node.shape = sphere
	else:
		var box := BoxShape3D.new()
		box.size = zone_def["box"]
		shape_node.shape = box
	hitbox.add_child(shape_node)
	add_child(hitbox)
	_hitboxes.append(hitbox)
	_hitbox_base_y.append(hitbox.position.y)


func _add_box(parent: Node3D, node_name: String, size: Vector3, offset: Vector3, material: Material) -> void:
	var node := MeshInstance3D.new()
	node.name = node_name
	var box := BoxMesh.new()
	box.size = size
	node.mesh = box
	node.material_override = material
	node.position = offset
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	parent.add_child(node)


func _mesh_node(mesh: Mesh, material: Material) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	return node

