class_name ProjectileView
extends Node3D
## Draws the projectiles of ProjectileSystem: the ones in flight and the ones stuck in a body, a shield, the ground or a
## wall (one MultiMesh per kind of projectile, so that hundreds cost a few draw calls). Presentation only: it reads the
## simulation's data and never writes to it. A stuck arrow in a body follows the bone the hit zone rides on while the
## unit has a mannequin (so a falling or ragdolled corpse carries its arrows), else the frame of the unit; one in a shield
## follows the simulation's solid shield (ProjectileSystem.stuck_pose), never the displayed one.
##
## One per SceneTree, created on first use (ProjectileView.of), like the sound hub.

const NODE_NAME: StringName = &"ProjectileView"
const CAPACITY_EXTRA: int = 16

var _groups: Dictionary = {}
## Stuck uid -> [bone index, tip in the bone frame, direction in the bone frame, skeleton], captured when it sticks.
var _bone_pose: Dictionary = {}
var _connected: bool = false
## The ones stuck in the ground or a wall never move: their instances are written again only when one is added, removed or
## changes host (flag set by the signals), not every frame.
var _static_dirty: bool = true


static func of(tree: SceneTree) -> ProjectileView:
	var existing := tree.root.get_node_or_null(NodePath(NODE_NAME)) as ProjectileView
	if existing != null and not existing.is_queued_for_deletion():
		return existing
	var view := ProjectileView.new()
	view.name = NODE_NAME
	tree.root.add_child.call_deferred(view)
	return view


func _ready() -> void:
	top_level = true
	_connect()


func _enter_tree() -> void:
	_connect()


func _exit_tree() -> void:
	if _connected:
		var events := ProjectileSystem.events
		if events.stuck_added.is_connected(_on_stuck_added):
			events.stuck_added.disconnect(_on_stuck_added)
		if events.stuck_removed.is_connected(_on_stuck_removed):
			events.stuck_removed.disconnect(_on_stuck_removed)
		if events.stuck_moved.is_connected(_on_stuck_moved):
			events.stuck_moved.disconnect(_on_stuck_moved)
		_connected = false


func _connect() -> void:
	if _connected:
		return
	_connected = true
	ProjectileSystem.events.stuck_added.connect(_on_stuck_added)
	ProjectileSystem.events.stuck_removed.connect(_on_stuck_removed)
	ProjectileSystem.events.stuck_moved.connect(_on_stuck_moved)
	_static_dirty = true
	for item: ProjectileSystem.Stuck in ProjectileSystem.stuck:
		_on_stuck_added(item)


## How many are drawn now: [in flight, stuck] (tests).
func drawn() -> Array[int]:
	var flying := 0
	var stuck := 0
	for group: Dictionary in _groups.values():
		flying += int(group["flying_count"])
		stuck += int(group["stuck_count"])
	return [flying, stuck + _static_total()]


func _static_total() -> int:
	var total := 0
	for group: Dictionary in _groups.values():
		total += int(group["static_count"])
	return total


func _process(_delta: float) -> void:
	for group: Dictionary in _groups.values():
		group["flying_count"] = 0
		group["stuck_count"] = 0
	var fraction := clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0)
	for shot: ProjectileSystem.Shot in ProjectileSystem.flying:
		var group := _group(shot.data)
		var direction := shot.velocity.normalized() if shot.velocity.length_squared() > 0.0001 else Vector3.FORWARD
		var tip := shot.previous.lerp(shot.position, fraction)
		_place(group, tip, direction, true)
	for item: ProjectileSystem.Stuck in ProjectileSystem.stuck:
		if item.host_kind == ProjectileSystem.HostKind.WORLD:
			continue
		var group := _group(item.data)
		var pose := pose_of(item)
		var direction: Vector3 = pose[1]
		_place(group, pose[0], direction.normalized() if direction.length_squared() > 0.0001 else Vector3.FORWARD, false)
	for group: Dictionary in _groups.values():
		var multimesh := (group["node"] as MultiMeshInstance3D).multimesh
		multimesh.visible_instance_count = int(group["flying_count"]) + int(group["stuck_count"])
	if _static_dirty:
		_rebuild_static()


## Writes the instances of the projectiles stuck in the world (once, until the next change).
func _rebuild_static() -> void:
	_static_dirty = false
	for group: Dictionary in _groups.values():
		group["static_count"] = 0
	for item: ProjectileSystem.Stuck in ProjectileSystem.stuck:
		if item.host_kind != ProjectileSystem.HostKind.WORLD:
			continue
		var group := _group(item.data)
		var multimesh := (group["static_node"] as MultiMeshInstance3D).multimesh
		var index: int = int(group["static_count"])
		if index >= multimesh.instance_count:
			continue
		var direction := item.direction.normalized() if item.direction.length_squared() > 0.0001 else Vector3.FORWARD
		var up := Vector3.UP if absf(direction.y) < 0.98 else Vector3.RIGHT
		multimesh.set_instance_transform(index, Transform3D(Basis.looking_at(direction, up), item.position))
		group["static_count"] = index + 1
	for group: Dictionary in _groups.values():
		((group["static_node"] as MultiMeshInstance3D).multimesh).visible_instance_count = int(group["static_count"])


func _place(group: Dictionary, tip: Vector3, direction: Vector3, is_flying: bool) -> void:
	var multimesh := (group["node"] as MultiMeshInstance3D).multimesh
	# The flying ones are written first, then the stuck ones: visible_instance_count is a prefix.
	var index: int = int(group["flying_count"]) + int(group["stuck_count"])
	if index >= multimesh.instance_count:
		return
	if is_flying:
		group["flying_count"] = int(group["flying_count"]) + 1
	else:
		group["stuck_count"] = int(group["stuck_count"]) + 1
	var up := Vector3.UP if absf(direction.y) < 0.98 else Vector3.RIGHT
	multimesh.set_instance_transform(index, Transform3D(Basis.looking_at(direction, up), tip))


func _group(data: ProjectileData) -> Dictionary:
	if _groups.has(data):
		return _groups[data]
	var node := MultiMeshInstance3D.new()
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = _arrow_mesh(maxf(data.length, 0.2), data.attack_kind == 1)
	multimesh.instance_count = ProjectileSystem.rules.max_in_flight + ProjectileSystem.rules.max_stuck + CAPACITY_EXTRA
	multimesh.visible_instance_count = 0
	node.multimesh = multimesh
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(Vector3(-2000.0, -200.0, -2000.0), Vector3(4000.0, 600.0, 4000.0))
	add_child(node)
	var static_node := MultiMeshInstance3D.new()
	var static_multimesh := MultiMesh.new()
	static_multimesh.transform_format = MultiMesh.TRANSFORM_3D
	static_multimesh.mesh = multimesh.mesh
	static_multimesh.instance_count = ProjectileSystem.rules.max_stuck + CAPACITY_EXTRA
	static_multimesh.visible_instance_count = 0
	static_node.multimesh = static_multimesh
	static_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	static_node.custom_aabb = node.custom_aabb
	add_child(static_node)
	var group := {"node": node, "static_node": static_node, "flying_count": 0, "stuck_count": 0, "static_count": 0}
	_groups[data] = group
	return group


# --- Stuck projectiles follow their bone ------------------------------------------------------------------

## Where a stuck projectile is drawn now: [tip, direction] in the world. Bound to the bone or the shield on screen when
## it went into a body or a shield, at the place of the simulation otherwise.
func pose_of(item: ProjectileSystem.Stuck) -> Array[Vector3]:
	var pose := _bound_pose(_bone_pose.get(item.uid, []))
	if pose.is_empty():
		pose = ProjectileSystem.stuck_pose(item)
	return pose


## Where a stuck projectile is drawn when it is bound to something that moves on screen: [tip, direction] in the world,
## or an empty array when it has nothing to follow (it is then drawn at the place of the simulation). A bound shaft keeps its
## place relative to the bone it went into, or to the shield on the arm of its bearer, whatever that does.
func _bound_pose(bound: Array) -> Array[Vector3]:
	var result: Array[Vector3] = []
	if bound.is_empty() or not is_instance_valid(bound[3]):
		return result
	var frame: Transform3D
	if bound[0] is int:
		var skeleton := bound[3] as Skeleton3D
		frame = skeleton.global_transform * skeleton.get_bone_global_pose(bound[0])
	else:
		frame = (bound[3] as Node3D).global_transform
	result.append(frame * (bound[1] as Vector3))
	result.append(frame.basis * (bound[2] as Vector3))
	return result


func _on_stuck_added(item: ProjectileSystem.Stuck) -> void:
	_static_dirty = true
	var host := item.host_unit
	if item.host_kind == ProjectileSystem.HostKind.WORLD or host == null or not is_instance_valid(host) or host.visual == null:
		return
	var pose := ProjectileSystem.stuck_pose(item)
	if item.host_kind == ProjectileSystem.HostKind.SHIELD:
		# The shield on screen (the socket of the arm): the shaft is planted at the face where the simulation stopped it.
		var socket := host.get_socket(&"shield_l")
		if socket == null:
			return
		var frame := socket.global_transform.affine_inverse()
		_bone_pose[item.uid] = [null, frame * (pose[0] as Vector3), frame.basis * (pose[1] as Vector3), socket]
		return
	if not host.visual.has_method("get_skeleton") or not host.visual.has_method("hitbox_bones"):
		return
	var skeleton := host.visual.call("get_skeleton") as Skeleton3D
	if skeleton == null:
		return
	# The bone of the zone that was hit nearest to the point: the shaft follows it (the hit itself came from the simulation).
	var zones: Dictionary = host.visual.call("hitbox_bones")
	var best_bone := -1
	var best_distance := INF
	for bone_name: Variant in zones:
		if int(zones[bone_name]) != item.zone:
			continue
		var bone := skeleton.find_bone(String(bone_name))
		if bone < 0:
			continue
		var where := skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin
		var distance := where.distance_squared_to(pose[0] as Vector3)
		if distance < best_distance:
			best_distance = distance
			best_bone = bone
	if best_bone < 0:
		return
	var bone_frame := (skeleton.global_transform * skeleton.get_bone_global_pose(best_bone)).affine_inverse()
	_bone_pose[item.uid] = [best_bone, bone_frame * (pose[0] as Vector3), bone_frame.basis * (pose[1] as Vector3), skeleton]


func _on_stuck_removed(item: ProjectileSystem.Stuck) -> void:
	_static_dirty = true
	_bone_pose.erase(item.uid)


func _on_stuck_moved(item: ProjectileSystem.Stuck) -> void:
	_static_dirty = true
	_bone_pose.erase(item.uid)


# --- The arrow ----------------------------------------------------------------------------------------------

static func _arrow_mesh(length: float, bolt: bool) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var shaft := 0.012 if not bolt else 0.016
	var wood := Color(0.55, 0.38, 0.2)
	var steel := Color(0.65, 0.67, 0.7)
	var feather := Color(0.88, 0.88, 0.82)
	_add_box(surface, Vector3(0.0, 0.0, 0.03 + (length - 0.03) * 0.5), Vector3(shaft, shaft, length - 0.03), wood)
	_add_box(surface, Vector3(0.0, 0.0, 0.03), Vector3(shaft * 1.9, shaft * 1.9, 0.06), steel)
	if not bolt:
		_add_box(surface, Vector3(0.0, 0.0, length - 0.07), Vector3(0.05, 0.004, 0.11), feather)
		_add_box(surface, Vector3(0.0, 0.0, length - 0.07), Vector3(0.004, 0.05, 0.11), feather)
	else:
		_add_box(surface, Vector3(0.0, 0.0, length - 0.03), Vector3(0.035, 0.004, 0.05), wood)
	surface.generate_normals()
	var mesh := surface.commit()
	var material := StandardMaterial3D.new()
	material.vertex_color_use_as_albedo = true
	material.roughness = 0.85
	mesh.surface_set_material(0, material)
	return mesh


static func _add_box(surface: SurfaceTool, centre: Vector3, size: Vector3, colour: Color) -> void:
	var h := size * 0.5
	var corners: Array[Vector3] = []
	for x: float in [-1.0, 1.0]:
		for y: float in [-1.0, 1.0]:
			for z: float in [-1.0, 1.0]:
				corners.append(centre + Vector3(x * h.x, y * h.y, z * h.z))
	# corner index = x*4 + y*2 + z (each 0 = negative side)
	var faces: Array = [[0, 1, 3, 2], [4, 6, 7, 5], [0, 4, 5, 1], [2, 3, 7, 6], [0, 2, 6, 4], [1, 5, 7, 3]]
	for face: Array in faces:
		for index: int in [0, 1, 2, 0, 2, 3]:
			surface.set_color(colour)
			surface.add_vertex(corners[face[index]])
