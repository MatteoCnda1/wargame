class_name CaveMist
extends Node3D
## Mist inside the opening of a cave. With volumetric fog (high preset) a
## FogVolume fills the first meters of the tunnel; without it (low preset) a
## dark card with a soft edge fades the view into the tunnel at a fraction of
## the cost. The node sits at the middle of the opening plane, its +Z pointing
## out of the tunnel; the children are made at run time and follow the preset.

const FADE_SHADER := preload("res://game/world/map/materials/cave_fade.gdshader")

## Size of the opening (width, height) and depth of the mist into the tunnel.
@export var opening := Vector2(6.0, 4.5)
@export var depth := 8.0
@export var density := 0.35
@export var color := Color(0.62, 0.68, 0.72)
## Opacity of the dark card at its center (low preset).
@export_range(0.0, 1.0) var card_strength := 0.8

var _fog: FogVolume
var _card: MeshInstance3D


func _ready() -> void:
	_fog = FogVolume.new()
	_fog.name = "Fog"
	_fog.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	_fog.size = Vector3(opening.x * 1.1, opening.y * 1.1, depth)
	var material := FogMaterial.new()
	material.density = density
	material.albedo = color
	material.edge_fade = 0.3
	_fog.material = material
	_fog.position = Vector3(0.0, 0.0, -(depth * 0.5 + 0.8))
	add_child(_fog)
	_card = MeshInstance3D.new()
	_card.name = "FadeCard"
	var quad := QuadMesh.new()
	quad.size = Vector2(opening.x * 1.25, opening.y * 1.3)
	_card.mesh = quad
	var fade := ShaderMaterial.new()
	fade.shader = FADE_SHADER
	fade.set_shader_parameter(&"strength", card_strength)
	_card.material_override = fade
	_card.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_card.position = Vector3(0.0, 0.0, -minf(depth * 0.5, 4.0))
	add_child(_card)
	var graphics := get_node_or_null("/root/Graphics")
	if graphics != null and graphics.has_signal(&"preset_changed"):
		graphics.connect(&"preset_changed", _on_preset_changed)
	_apply(graphics.get("preset") if graphics != null else null)


func _on_preset_changed(preset: Resource) -> void:
	_apply(preset)


## Fog volume when the preset has volumetric fog, the card otherwise (and in
## tools and tests, where there is no preset, the volume).
func _apply(preset: Resource) -> void:
	var volumetric := preset == null or bool(preset.get("volumetric_fog"))
	_fog.visible = volumetric
	_card.visible = not volumetric
