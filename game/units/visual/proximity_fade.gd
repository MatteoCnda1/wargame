class_name ProximityFade
extends RefCounted
## Dissolves what comes too close to the camera, so that the lens never ends up inside a body.
## A material with `distance_fade_mode = PIXEL_DITHER` discards the pixels nearer than `min` (distance
## from the camera to the pixel, not to the object), shows them dithered from `min` to `max` and fully
## opaque beyond. It works for any camera (third person, first person, the free camera of a replay) with
## no code per frame, and costs nothing once the pixel is beyond `max`.
## The faded variant of a material is made once and shared by every unit (the draw calls stay batched).
## Only BaseMaterial3D (StandardMaterial3D, ORMMaterial3D) can fade; a ShaderMaterial is left as it is
## with a warning (its shader has to do the fade itself).
## The numbers live in UnitVisualTuning; docs/TECH.md §5.2 explains the choice and the measure.

const SOURCE_META := &"proximity_fade_source"

static var _variants: Dictionary = {}
static var _warned: Dictionary = {}


## The faded variant of `source` (the same material for the same `source` and distances), or `source`
## itself when it cannot fade or the distances are off.
static func variant(source: Material, min_distance: float, max_distance: float) -> Material:
	source = original_of(source)
	if max_distance <= 0.0:
		return source
	var base := source as BaseMaterial3D
	if base == null:
		var key: int = source.get_instance_id()
		if not _warned.has(key):
			_warned[key] = true
			push_warning("ProximityFade: %s is not a BaseMaterial3D, it does not fade near the camera" % source.get_class())
		return source
	var cache_key := "%d:%.4f:%.4f" % [source.get_instance_id(), min_distance, max_distance]
	var found: Variant = _variants.get(cache_key)
	if found != null and is_instance_valid(found):
		return found as Material
	var faded := base.duplicate() as BaseMaterial3D
	faded.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_DITHER
	faded.distance_fade_min_distance = min_distance
	faded.distance_fade_max_distance = maxf(max_distance, min_distance + 0.01)
	faded.set_meta(SOURCE_META, source)
	_variants[cache_key] = faded
	return faded


## The material a variant was made from (the material itself when it is not a variant).
static func original_of(material: Material) -> Material:
	while material != null and material.has_meta(SOURCE_META):
		material = material.get_meta(SOURCE_META) as Material
	return material


## Puts the faded variants on every surface of every mesh under `root`. The source of each surface is
## the material it shows now (`get_active_material`: a surface override such as an army colour is kept,
## and calling again with other distances starts from the source of the previous variant, never from the
## variant). `max_distance <= 0` takes the fade off and leaves the source in place.
static func apply(root: Node, min_distance: float, max_distance: float) -> void:
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		for surface: int in mesh_instance.mesh.get_surface_count():
			var shown: Material = mesh_instance.get_active_material(surface)
			if shown == null:
				continue
			var source: Material = original_of(shown)
			var result: Material = variant(source, min_distance, max_distance)
			if result == source:
				# No fade: put the source back; an override that is only our variant goes away.
				var own: Material = mesh_instance.mesh.surface_get_material(surface)
				mesh_instance.set_surface_override_material(surface, null if source == own else source)
			else:
				mesh_instance.set_surface_override_material(surface, result)
