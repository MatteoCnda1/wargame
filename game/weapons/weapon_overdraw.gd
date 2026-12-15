class_name WeaponOverdraw
extends RefCounted
## The first person shield and sword are drawn over the world, with no depth test (UnitVisual._overdraw_own_gear). A BaseMaterial3D has a flag
## for it; the ShaderMaterial of a modelled weapon has not, so its shader is copied with `render_mode depth_test_disabled` added. The copy is
## made once per shader, the material per (source material, draw order), and keeps the parameters of the source (and its fade).
## The includes of the shader are made absolute: a copy has no path to resolve them from. Presentation only.

const SOURCE_META := &"weapon_overdraw_source"
const INCLUDE_DIR := "res://game/weapons/"

static var _shaders: Dictionary = {}


## The copy of `source` that draws without a depth test at `priority`.
static func variant(source: ShaderMaterial, priority: int) -> ShaderMaterial:
	var own := source.duplicate() as ShaderMaterial
	own.shader = _shader_without_depth_test(source.shader)
	own.render_priority = priority
	own.set_meta(ProximityFade.SOURCE_META, ProximityFade.original_of(source))
	own.set_meta(SOURCE_META, true)
	return own


static func _shader_without_depth_test(shader: Shader) -> Shader:
	var key: int = shader.get_instance_id()
	var found: Variant = _shaders.get(key)
	if found != null and is_instance_valid(found):
		return found as Shader
	var copy := Shader.new()
	var code: String = shader.code
	code = code.replace("#include \"", "#include \"" + INCLUDE_DIR)
	code = code.replace("shader_type spatial;", "shader_type spatial;\nrender_mode depth_test_disabled;")
	copy.code = code
	_shaders[key] = copy
	return copy
