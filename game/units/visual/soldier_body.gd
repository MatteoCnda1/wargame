class_name SoldierBody
extends Node3D
## The body of a soldier (MPFB2, `assets/models/characters/mpfb/soldier_body.glb`, built by `tools/blender/mpfb_soldier.py`): the root of the
## model of `UnitVisual`. One skeleton (the humanoid profile of Godot, as the mannequin's), and three levels of detail of each part, all skinned
## on it: the skin (`BodyLod0..2`), the clothes (`ClothLod0..2`) and the face parts (`FaceLod0`, `FaceLod1`). The level shown is the engine's
## visibility range (distance from the camera, with a margin so that it does not flicker): a level that is out of range is not drawn nor skinned.
##
## `setup` gives this soldier its own body: the height drawn from the seed (the whole model is scaled, +-6 cm), the skin drawn from the seed,
## the shared face and cloth materials. The cloth meshes carry the meta `army_tint` (UnitVisual paints them in the colour of the army, the skin
## and the face stay as they are).
##
## Presentation only: no node of this scene is on a physics layer.

const PROFILE: SoldierBodyProfile = preload("res://game/data/visual/soldier_body_profile.tres")
## Meta of the meshes that take the colour of the army (see UnitVisual.apply_army_colors).
const TINT_META := &"army_tint"
const LEVELS: int = 3

var profile: SoldierBodyProfile
var unit_id: int = 0
var height: float = 1.72
var skin_index: int = -1

var _meshes: Dictionary[String, MeshInstance3D] = {} # "Body0" .. "Face1" -> MeshInstance3D
var _configured: bool = false


func _ready() -> void:
	if not _configured:
		setup(PROFILE, 0)


## Gives the body of soldier `unit_id` (see `SoldierBodyProfile.height_for` and `skin_for`). May be called again to change soldier.
func setup(body_profile: SoldierBodyProfile, soldier_id: int, body_seed: int = 0) -> void:
	_configured = true
	profile = body_profile
	unit_id = soldier_id
	height = profile.height_for(soldier_id, body_seed)
	skin_index = profile.skin_for(soldier_id, body_seed)
	scale = Vector3.ONE * (height / profile.base_height)
	_collect()
	for level: int in LEVELS:
		_set_material(_mesh("Body", level), profile.skins[skin_index] if skin_index >= 0 else null, false)
		_set_material(_mesh("Cloth", level), profile.cloth_material, true)
		_set_material(_mesh("Face", level), profile.face_material, false)
	_set_ranges()


## The uniform scale of the model (height / base height): what the skeleton's children (the sockets) must take out again.
func body_scale() -> float:
	return scale.x


## The level of detail that is drawn at `distance` (m) from the camera, ignoring the margin.
func level_at(distance: float) -> int:
	var level: int = 0
	for limit: float in profile.lod_distances:
		if distance >= limit:
			level += 1
	return mini(level, LEVELS - 1)


## The mesh of a part (`"Body"`, `"Cloth"`, `"Face"`) at a level, or null (the face has two levels only).
func mesh_of(part: String, level: int) -> MeshInstance3D:
	return _mesh(part, level)


func _collect() -> void:
	_meshes.clear()
	for node: Node in find_children("*Lod*", "MeshInstance3D", true, false):
		var named: String = String(node.name)
		var at: int = named.find("Lod")
		_meshes["%s%s" % [named.substr(0, at), named.substr(at + 3)]] = node


func _mesh(part: String, level: int) -> MeshInstance3D:
	return _meshes.get("%s%d" % [part, level]) as MeshInstance3D


func _set_material(mesh: MeshInstance3D, material: Material, tinted: bool) -> void:
	if mesh == null:
		return
	mesh.set_meta(TINT_META, tinted)
	if material == null:
		return
	for surface: int in mesh.mesh.get_surface_count():
		mesh.set_surface_override_material(surface, material)


## The ranges of the levels: level n of the skin and the clothes is drawn from distance[n-1] to distance[n] (the last one has no end); the face parts have two
## levels (the eyes only at the second), none beyond the last distance.
func _set_ranges() -> void:
	for part: String in ["Body", "Cloth", "Face"]:
		var count: int = 2 if part == "Face" else LEVELS
		for level: int in count:
			var mesh: MeshInstance3D = _mesh(part, level)
			if mesh == null:
				continue
			var ends: bool = level < profile.lod_distances.size() and (part == "Face" or level < LEVELS - 1)
			mesh.visibility_range_begin = 0.0 if level == 0 else profile.lod_distances[level - 1]
			mesh.visibility_range_begin_margin = profile.lod_margin if level > 0 else 0.0
			mesh.visibility_range_end = profile.lod_distances[level] if ends else 0.0
			mesh.visibility_range_end_margin = profile.lod_margin if ends else 0.0
			mesh.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED
