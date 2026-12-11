class_name TreeColliders
extends Node3D
## Creates the trunk collision of a TreeColliderSet directly in the physics
## server: one static body per chunk, one cylinder per trunk, no nodes per tree.

## Chunk side in meters: one static body per chunk keeps the broad phase small.
const CHUNK := 64.0
## Cylinders are shared between trunks with the same rounded size.
const RADIUS_STEP := 0.05
const HEIGHT_STEP := 0.5
## Finer step for colliders allowed below 1 m (stumps), where 0.5 m would be a
## large error.
const LOW_HEIGHT_STEP := 0.1

@export var data: TreeColliderSet
## Layer 2 is "vegetation" (see project settings).
@export_flags_3d_physics var collision_layer := 2
@export_flags_3d_physics var collision_mask := 0

var _bodies: Array[RID] = []
## Cylinder shapes shared by trunks of the same rounded (radius, height).
var _shapes: Dictionary[Vector2, RID] = {}


func _enter_tree() -> void:
	if data == null or not _bodies.is_empty():
		return
	# Group the trunks per chunk first: each body gets all its shapes before it
	# enters the space, so the broad phase sees its final bounds at once.
	# Collision data saved before the per-rule minimum height existed has no
	# minimum_heights: fall back to the old 1 m floor rather than stop at the
	# first trunk.
	if data.minimum_heights.size() != data.size():
		push_warning("TreeColliders: no per-rule minimum heights in %s, using 1 m; rebuild the map" % data.resource_path)
		data.minimum_heights.resize(data.size())
		data.minimum_heights.fill(1.0)
	var chunks: Dictionary[Vector2i, PackedInt32Array] = {}
	for k in data.size():
		var t := data.trunks[k]
		# A NaN shape gives its body NaN bounds, which hides every other body
		# sharing its broad phase node from ray casts (Jolt).
		if not (is_finite(t.x) and is_finite(t.y) and is_finite(t.z) and is_finite(t.w) and is_finite(data.heights[k])):
			push_warning("TreeColliders: skipping trunk %d with invalid data %s" % [k, t])
			continue
		var key := Vector2i(floori(t.x / CHUNK), floori(t.z / CHUNK))
		var ids: PackedInt32Array = chunks.get(key, PackedInt32Array())
		ids.append(k)
		chunks[key] = ids
	var space := get_world_3d().space
	for key: Vector2i in chunks:
		var body := PhysicsServer3D.body_create()
		PhysicsServer3D.body_set_mode(body, PhysicsServer3D.BODY_MODE_STATIC)
		PhysicsServer3D.body_set_collision_layer(body, collision_layer)
		PhysicsServer3D.body_set_collision_mask(body, collision_mask)
		PhysicsServer3D.body_attach_object_instance_id(body, get_instance_id())
		for k in chunks[key]:
			var t := data.trunks[k]
			var height := collider_height(data.heights[k], data.minimum_heights[k])
			var shape := _shape(maxf(snappedf(t.w, RADIUS_STEP), RADIUS_STEP), height)
			var center := Vector3(t.x, t.y + height * 0.5, t.z)
			PhysicsServer3D.body_add_shape(body, shape, Transform3D(Basis.IDENTITY, center))
		PhysicsServer3D.body_set_space(body, space)
		_bodies.append(body)


## Height of the cylinder for a trunk of `height` meters whose rule asks for at
## least `minimum` meters.
static func collider_height(height: float, minimum: float) -> float:
	var step := HEIGHT_STEP if minimum >= 1.0 else LOW_HEIGHT_STEP
	return maxf(snappedf(height, step), minimum)


func _exit_tree() -> void:
	for body in _bodies:
		PhysicsServer3D.free_rid(body)
	_bodies.clear()
	for shape: RID in _shapes.values():
		PhysicsServer3D.free_rid(shape)
	_shapes.clear()


func _shape(radius: float, height: float) -> RID:
	var key := Vector2(radius, height)
	if not _shapes.has(key):
		var shape := PhysicsServer3D.cylinder_shape_create()
		PhysicsServer3D.shape_set_data(shape, {"radius": radius, "height": height})
		_shapes[key] = shape
	return _shapes[key]
