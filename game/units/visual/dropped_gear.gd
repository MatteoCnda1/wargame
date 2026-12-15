class_name DroppedGear
extends RigidBody3D
## A sword or a shield that fell off a dead unit: a rigid body that drops, lands on the ground or
## the terrain, goes to sleep and is then frozen (a frozen piece costs nothing). Purely visual: it
## lives on its own physics layer, `gear` (6), that no hit zone, unit or ragdoll collides with, and
## the simulation never knows about it.
##
## The visual of a unit creates it from the `died` signal (UnitVisual, GreyboxVisual) and frees it
## when the unit respawns. A pool keeps the number of pieces lying around under
## `DroppedGearProfile.max_pieces`: the oldest goes first.

const LAYER_GEAR: int = 1 << 5
const MASK_WORLD: int = 1 << 0
const SWORD_SCENE: PackedScene = preload("res://game/units/visual/greybox_sword.tscn")
const SHIELD_SCENE: PackedScene = preload("res://game/units/visual/greybox_shield.tscn")
## The sword scene is modelled for the reference weapon (grip 0.2 m + blade 0.9 m).
const SWORD_GRIP: float = 0.2
const SWORD_BLADE: float = 0.9

## Pieces lying around, oldest first.
static var _pieces: Array[DroppedGear] = []

var profile: DroppedGearProfile
var _age: float = 0.0
var _asleep_for: float = 0.0
var _settled: bool = false
var _is_sword: bool = false
var _speed_before: float = 0.0
var _rings: int = 0


## Pieces of gear alive in the world (tests).
static func pieces() -> Array[DroppedGear]:
	var alive: Array[DroppedGear] = []
	for piece: DroppedGear in _pieces:
		if is_instance_valid(piece) and not piece.is_queued_for_deletion():
			alive.append(piece)
	_pieces = alive
	return _pieces


## Sizes a sword scene for a weapon (node transforms: the meshes are shared resources). The trace
## markers follow when given.
static func fit_sword(sword: Node3D, grip: float, blade: float, trace: Array = []) -> void:
	var grip_node := sword.get_node("Grip") as Node3D
	grip_node.scale = Vector3(1.0, grip / SWORD_GRIP, 1.0)
	grip_node.position = Vector3(0.0, grip * 0.5, 0.0)
	(sword.get_node("Guard") as Node3D).position = Vector3(0.0, grip, 0.0)
	var blade_node := sword.get_node("Blade") as Node3D
	blade_node.scale = Vector3(1.0, blade / SWORD_BLADE, 1.0)
	blade_node.position = Vector3(0.0, grip + blade * 0.5, 0.0)
	if trace.size() == 2:
		(trace[0] as Node3D).position = Vector3(0.0, grip, 0.0)
		(trace[1] as Node3D).position = Vector3(0.0, grip + blade, 0.0)


## A sword leaving the hand. `socket_transform` is the world transform of the sword (origin
## at the pommel, blade along +Y); `model_id` the modelled sword to let fall (empty: the grey box one).
static func drop_sword(parent: Node, socket_transform: Transform3D, grip: float, blade: float,
		velocity: Vector3, angular_velocity: Vector3, gear_profile: DroppedGearProfile, model_id: StringName = &"") -> DroppedGear:
	var length: float = grip + blade
	var sword: Node3D = WeaponModel.instantiate_for_unit(model_id) if model_id != &"" else null
	if sword == null:
		sword = SWORD_SCENE.instantiate()
		fit_sword(sword, grip, blade)
	sword.position = Vector3(0.0, -length * 0.5, 0.0)
	var shape := BoxShape3D.new()
	shape.size = Vector3(gear_profile.sword_box_width, length, gear_profile.sword_box_thickness)
	# The body sits at the middle of the sword (its centre of mass).
	var at := Transform3D(socket_transform.basis, socket_transform * Vector3(0.0, length * 0.5, 0.0))
	var piece := _spawn(parent, "DroppedSword", sword, shape, at, gear_profile.sword_mass, velocity, angular_velocity, gear_profile)
	piece._is_sword = true
	return piece


## A shield leaving the arm. `shield_transform` is the world transform of the shield node.
static func drop_shield(parent: Node, shield_transform: Transform3D, velocity: Vector3,
		angular_velocity: Vector3, gear_profile: DroppedGearProfile, size: Vector2 = Vector2(0.66, 0.66)) -> DroppedGear:
	var shield: Node3D = SHIELD_SCENE.instantiate() # a disc of 1 m across, scaled to the size of the shield
	ShieldBack.build(shield)
	shield.scale = Vector3(size.x, size.y, 1.0)
	var shape := BoxShape3D.new()
	shape.size = Vector3(size.x, size.y, 0.04)
	return _spawn(parent, "DroppedShield", shield, shape, shield_transform, gear_profile.shield_mass, velocity, angular_velocity, gear_profile)


static func _spawn(parent: Node, piece_name: String, model: Node3D, shape: Shape3D, at: Transform3D,
		mass_value: float, velocity: Vector3, angular_velocity: Vector3, gear_profile: DroppedGearProfile) -> DroppedGear:
	var piece := DroppedGear.new()
	piece.name = piece_name
	piece.profile = gear_profile
	piece.collision_layer = LAYER_GEAR
	piece.collision_mask = MASK_WORLD
	piece.mass = mass_value
	piece.continuous_cd = true
	piece.can_sleep = true
	piece.contact_monitor = true
	piece.max_contacts_reported = 2
	piece.body_entered.connect(piece._on_body_entered)
	piece.linear_damp = gear_profile.linear_damp
	piece.angular_damp = gear_profile.angular_damp
	var material := PhysicsMaterial.new()
	material.friction = gear_profile.friction
	material.bounce = gear_profile.bounce
	piece.physics_material_override = material
	var collision := CollisionShape3D.new()
	collision.shape = shape
	piece.add_child(collision)
	piece.add_child(model)
	# Never a NaN or an absurd launch speed in the physics server.
	piece.linear_velocity = _safe(velocity).limit_length(gear_profile.max_launch_speed)
	piece.angular_velocity = _safe(angular_velocity)
	parent.add_child(piece)
	piece.global_transform = at
	_pieces.append(piece)
	while pieces().size() > maxi(gear_profile.max_pieces, 1):
		var oldest: DroppedGear = _pieces.pop_front()
		oldest.queue_free()
	return piece


static func _safe(vector: Vector3) -> Vector3:
	return vector if vector.is_finite() else Vector3.ZERO


func _exit_tree() -> void:
	_pieces.erase(self)


func is_settled() -> bool:
	return _settled


func _physics_process(delta: float) -> void:
	if _settled:
		return
	_age += delta
	_speed_before = linear_velocity.length() if not sleeping else 0.0
	_asleep_for = _asleep_for + delta if sleeping else 0.0
	if _asleep_for >= profile.settle_seconds or _age >= profile.max_seconds:
		_settle()


## The piece hits the ground: a quiet clink, scaled by how hard it came down. The speed is the one
## of the previous physics step (the body has already been stopped when the signal arrives).
func _on_body_entered(_body: Node) -> void:
	if profile.sounds == null or _rings >= profile.sound_max_per_piece or _speed_before < profile.sound_min_speed:
		return
	var role: SoundRole = profile.sounds.block_metal if _is_sword else profile.sounds.block_wood
	if role == null or not is_inside_tree():
		return
	_rings += 1
	var strength := clampf(_speed_before / maxf(profile.sound_full_speed, 0.1), 0.05, 1.0)
	var base_db := profile.sword_sound_db if _is_sword else profile.shield_sound_db
	CombatAudio.of(get_tree()).request(role, global_position, base_db + linear_to_db(strength))


## Freezes the piece where it lies: no more simulation. It stays a static collider (FREEZE_MODE_STATIC keeps
## the collision shape on its layer), so a body or another piece can still lie on it.
func _settle() -> void:
	_settled = true
	freeze_mode = RigidBody3D.FREEZE_MODE_STATIC
	freeze = true
	set_physics_process(false)
