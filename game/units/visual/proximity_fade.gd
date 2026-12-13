class_name ProximityFade
extends RefCounted
## Dissolves what comes too close to the camera, so that the lens never ends up inside a body.
## A material with `distance_fade_mode = PIXEL_DITHER` discards the pixels nearer than `min` (distance
## from the camera to the pixel, not to the object), shows them dithered from `min` to `max` and fully
## opaque beyond. It works for any camera (third person, first person, the free camera of a replay) with
## no code per frame, and costs nothing once the pixel is beyond `max`.
## The faded variant of a material is made once and shared by every unit (the draw calls stay batched).
## The numbers live in UnitVisualTuning; docs/TECH.md §5.2 explains the choice and the measure.

static var _variants: Dictionary = {}


## The faded variant of `source` (the same material for the same `source` and distances), or `source`
## itself when it is not a StandardMaterial3D or the distances are off.
static func variant(source: Material, min_distance: float, max_distance: float) -> Material:
	var standard := source as StandardMaterial3D
	if standard == null or max_distance <= 0.0:
		return source
	var key := "%d:%.4f:%.4f" % [source.get_instance_id(), min_distance, max_distance]
	var found: Variant = _variants.get(key)
	if found != null and is_instance_valid(found):
		return found as Material
	var faded := standard.duplicate() as StandardMaterial3D
	faded.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
	faded.distance_fade_min_distance = min_distance
	faded.distance_fade_max_distance = maxf(max_distance, min_distance + 0.01)
	_variants[key] = faded
	return faded


## Puts the faded variants on every surface of every mesh under `root`. Meshes under `skip` are left
## alone. Calling it again with other distances replaces the variants (it starts from the mesh's own
## materials, never from a previous variant). `max_distance <= 0` restores the mesh's materials.
static func apply(root: Node, min_distance: float, max_distance: float) -> void:
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		for surface: int in mesh_instance.mesh.get_surface_count():
			var source: Material = mesh_instance.mesh.surface_get_material(surface)
			if source == null or max_distance <= 0.0:
				mesh_instance.set_surface_override_material(surface, null)
			else:
				mesh_instance.set_surface_override_material(surface, variant(source, min_distance, max_distance))
