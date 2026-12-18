class_name CaveMist
extends Node3D
## Mist at the opening of a cave. With volumetric fog (high preset) a FogVolume
## lies low over the floor of the first meters of the tunnel and spills out of
## the opening; without it (low preset) a dark card with a soft edge fades the
## view into the tunnel at a fraction of the cost. The node sits at the middle
## of the floor at the opening plane, its +Z pointing out of the tunnel; the
## children are made at run time and follow the preset.

const FADE_SHADER := preload("res://game/world/map/materials/cave_fade.gdshader")

## Size of the opening (width, height) and depth of the mist into the tunnel.
@export var opening := Vector2(6.0, 4.5)
@export var depth := 8.0
## How far the mist spills out of the opening, and its height as a share of
## the opening height (it is densest at the ground).
@export var spill := 1.6
@export_range(0.1, 1.0) var height_share := 0.55
@export var density := 0.5
@export var color := Color(0.74, 0.8, 0.84)
## Opacity of the dark card at its center (low preset).
@export_range(0.0, 1.0) var card_strength := 0.7

var _fog: FogVolume
var _card: MeshInstance3D


func _ready() -> void:
	_fog = FogVolume.new()
	_fog.name = "Fog"
	_fog.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	var fog_height := opening.y * height_share
	_fog.size = Vector3(opening.x * 1.15, fog_height, depth + spill)
	var material := FogMaterial.new()
	material.density = density
	material.albedo = color
	# A little light of its own, so that it stays pale deep inside, where no
	# sun or sky reaches it.
	material.emission = color * 0.25
	material.edge_fade = 0.9
	_fog.material = material
	_fog.position = Vector3(0.0, fog_height * 0.5, (spill - depth) * 0.5)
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
	_card.position = Vector3(0.0, opening.y * 0.5, -minf(depth * 0.5, 4.0))
	add_child(_card)
	var graphics := get_node_or_null("/root/Graphics")
	if graphics != null and graphics.has_signal(&"preset_changed"):
		graphics.connect(&"preset_changed", _on_preset_changed)
	if graphics != null and graphics.has_signal(&"look_changed"):
		graphics.connect(&"look_changed", _on_look_changed)
	_apply(graphics.get(&"preset") as Resource if graphics != null else null)


func _on_preset_changed(preset: Resource) -> void:
	_apply(preset)


## The cinematic looks can have volumetric fog where the match look has none (the low preset).
func _on_look_changed(_look: Resource) -> void:
	var graphics := get_node_or_null("/root/Graphics")
	_apply(graphics.get(&"preset") as Resource if graphics != null else null)


## Fog volume when the preset has volumetric fog for the look being shown (the cinematic looks
## may have it on the low preset), the card otherwise (and in tools and tests, where there is no
## preset, the volume).
func _apply(preset: Resource) -> void:
	var graphics := get_node_or_null("/root/Graphics")
	var cinematic: bool = graphics != null and graphics.has_method(&"is_cinematic") and bool(graphics.call(&"is_cinematic"))
	var volumetric := preset == null or bool(preset.call(&"wants", &"volumetric_fog", cinematic))
	_fog.visible = volumetric
	_card.visible = not volumetric
