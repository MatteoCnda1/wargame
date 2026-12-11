class_name TreeColliderSet
extends Resource
## Trunk collision cylinders of the scattered trees, saved with the map. Also the
## obstacle source for the navigation mesh bake.

## Base center (x, y, z) and radius (w) of each trunk.
@export var trunks := PackedVector4Array()
## Height of each cylinder from its base, in meters.
@export var heights := PackedFloat32Array()
## Rule-configured minimum cylinder heights, in meters.
@export var minimum_heights := PackedFloat32Array()


func add(base: Vector3, radius: float, height: float, minimum_height: float) -> void:
	trunks.append(Vector4(base.x, base.y, base.z, radius))
	heights.append(height)
	minimum_heights.append(minimum_height)


func size() -> int:
	return trunks.size()
