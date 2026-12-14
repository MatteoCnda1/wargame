class_name DitherFade
extends RefCounted
## Makes the gear of one unit see-through by dithering (hashed alpha), never by blending: the pixels are drawn in the opaque
## pass, written to the depth buffer, with no sorting, and the shadow is dithered the same way. The slung shield of the player
## who aims a bow or a crossbow over the shoulder is the user (UnitVisual, docs/TECH.md §5.6). Presentation only.
##
## Two kinds of material, one call:
##  - a ShaderMaterial of the realistic weapons (weapon_fade.gdshaderinc) keeps its shared material: the opacity is the
##    INSTANCE uniform `dither_opacity` of each mesh (GeometryInstance3D.set_instance_shader_parameter), so every unit keeps
##    the same material and the draw calls stay as they were;
##  - a BaseMaterial3D (the greybox shield) gets a copy with TRANSPARENCY_ALPHA_HASH and the opacity in the alpha of its
##    colour. A copy per unit (`variants`, kept by the caller), because the alpha is animated: only the unit the camera follows
##    ever asks for one, the others never leave the shared materials. The copy keeps ProximityFade's source chain, so the
##    fade near the camera still works on it and ProximityFade.apply drops it (the caller applies the dither again).
## `GeometryInstance3D.transparency` is not used: it blends (alpha pass), it does not dither.

const OPACITY_PARAM := &"dither_opacity"
const DITHER_META := &"dither_fade_variant"


## Sets the opacity (0..1) of every mesh under `root`. At 1 the shared materials come back and the instance uniforms are
## cleared. `variants` maps the id of a material to the copy made for this owner (see above).
static func apply(root: Node, opacity: float, variants: Dictionary) -> void:
	opacity = clampf(opacity, 0.0, 1.0)
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		if mesh_instance.mesh == null:
			continue
		var has_shader_fade: bool = false
		for surface: int in mesh_instance.mesh.get_surface_count():
			var shown: Material = mesh_instance.get_active_material(surface)
			if shown == null:
				continue
			var below: Material = under(shown)
			if below is ShaderMaterial:
				has_shader_fade = has_shader_fade or ProximityFade.shader_fades(below as ShaderMaterial)
				continue
			var base := below as BaseMaterial3D
			if base == null or base.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
				continue # a material that already has an alpha of its own (fletching, glass) is left as it is
			if opacity >= 1.0:
				if shown != below:
					var own: Material = mesh_instance.mesh.surface_get_material(surface)
					mesh_instance.set_surface_override_material(surface, null if below == own else below)
				continue
			var copy: BaseMaterial3D = _copy(base, variants)
			copy.albedo_color.a = base.albedo_color.a * opacity
			mesh_instance.set_surface_override_material(surface, copy)
		if has_shader_fade:
			# Cleared (null) at 1: the mesh keeps no instance data of its own.
			mesh_instance.set_instance_shader_parameter(OPACITY_PARAM, null if opacity >= 1.0 else opacity)


## The material below a dither copy (the material itself when it is not one).
static func under(material: Material) -> Material:
	if material != null and material.has_meta(DITHER_META):
		return material.get_meta(ProximityFade.SOURCE_META) as Material
	return material


static func _copy(base: BaseMaterial3D, variants: Dictionary) -> BaseMaterial3D:
	var key: int = base.get_instance_id()
	var found: BaseMaterial3D = variants.get(key) as BaseMaterial3D
	if found != null and is_instance_valid(found):
		return found
	var copy := base.duplicate() as BaseMaterial3D
	copy.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_HASH
	copy.set_meta(ProximityFade.SOURCE_META, base)
	copy.set_meta(DITHER_META, true)
	variants[key] = copy
	return copy
