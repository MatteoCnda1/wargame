class_name ArmyTint
extends RefCounted
## Paints the units of an army in its colour (ArmyPalette): a copy of the material of each surface, with
## the colour mixed in, put on the surface as an override. The copy is made once per source material and
## colour and shared by every unit of the army, so the draw calls stay batched. Works before and after
## ProximityFade (which keeps surface overrides and fades the copy, not the source).

const SOURCE_META := &"army_tint_source"

static var _tinted: Dictionary = {}


## The model's own material behind a painted one and/or a faded one (a material that is neither is returned as it is).
static func original_of(material: Material) -> Material:
	while material != null:
		if material.has_meta(SOURCE_META):
			material = material.get_meta(SOURCE_META) as Material
		elif material.has_meta(ProximityFade.SOURCE_META):
			material = material.get_meta(ProximityFade.SOURCE_META) as Material
		else:
			break
	return material


## The material `source` painted with `color` at strength `mix` (the same one for the same arguments),
## or `source` itself when it cannot be painted (not a BaseMaterial3D) or `mix` is zero.
static func variant(source: Material, color: Color, mix: float) -> Material:
	source = original_of(source)
	var base := source as BaseMaterial3D
	if base == null or mix <= 0.0:
		return source
	var key := "%d:%s:%.3f" % [source.get_instance_id(), color.to_html(false), mix]
	var found: Variant = _tinted.get(key)
	if found != null and is_instance_valid(found):
		return found as Material
	var painted := base.duplicate() as BaseMaterial3D
	painted.albedo_color = base.albedo_color.lerp(Color(color.r, color.g, color.b, base.albedo_color.a), mix)
	painted.set_meta(SOURCE_META, source)
	_tinted[key] = painted
	return painted


## Paints one surface of `mesh_instance`.
static func paint_surface(mesh_instance: MeshInstance3D, surface: int, color: Color, mix: float) -> void:
	var shown: Material = mesh_instance.get_active_material(surface)
	if shown == null:
		return
	mesh_instance.set_surface_override_material(surface, variant(shown, color, mix))
