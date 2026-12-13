# Derived from Terrain3D's particle example script
# (addons/terrain_3d/extras/particle_example/terrain_3D_particles.gd),
# Copyright © 2023-2026 Cory Petkovsek, Roope Palmroos, and Contributors, MIT license.
# Changes: not a tool script, blade clump mesh built in code, grass density and
# color per terrain texture passed to the process shader.
class_name GrassField
extends Node3D
## Grass blades around the camera, placed on the GPU from the Terrain3D maps.
## A grid of GPUParticles3D cells follows the camera; the process shader reads
## the height, control and color maps to place, filter and tint each clump.

## Max distance of the grass: cell_width * grid_width / 2.
@export var terrain: Terrain3D
## Distance between clumps of the meadow, in meters (the preset's); a species
## spaces its own clumps by `species.spacing_scale` times this (`spacing()`).
@export_range(0.125, 2.0, 0.015625) var instance_spacing := 0.35
## Width of one particle cell, in meters.
@export_range(8.0, 256.0, 1.0) var cell_width := 24.0
## Cells per side (odd).
@export_range(1, 15, 2) var grid_width := 5
@export var process_fixed_fps := 30
@export var process_material: ShaderMaterial
@export var blade_material: ShaderMaterial
## Per terrain texture id: share of the clumps kept (0 = no grass).
@export var texture_density := PackedFloat32Array()
## Per terrain texture id: linear average albedo of the texture.
@export var texture_colors := PackedColorArray()
## Same blades on every run and every client (set from the map seed).
@export var seed := 0
## The kind of grass: when set, its materials, densities, clump shape and patches
## replace the fields above of the same name.
@export var species: GrassSpecies
## Where no grass grows (roads, fords, cave entrances): 255 where cleared, over the
## area `clearing_rect` (origin and size in meters).
@export var clearing: Texture2D
@export var clearing_rect := Rect2()

@export_group("Clump")
@export var blades_per_clump := 3
@export var blade_width := 0.045
@export var blade_segments := 3
@export var blade_height_min := 0.75
@export var blade_height_max := 1.0
@export var blade_lean_min := 0.12
@export var blade_lean_max := 0.35

var _rows := 1
var _offsets: Array[Vector3] = []
var _cells: Array[GPUParticles3D] = []
var _last_position := Vector3.INF
var _mesh: ArrayMesh


func _ready() -> void:
	if species != null:
		_apply_species()
	if terrain == null or process_material == null:
		set_physics_process(false)
		return
	_rows = maxi(int(cell_width / spacing()), 1)
	_mesh = _build_clump()
	_mesh.surface_set_material(0, blade_material)
	_set_static_parameters()
	_create_grid()
	# The map textures are bound once, and again only when Terrain3D replaces
	# them (regions added or removed); edits to their content need nothing.
	_set_map_parameters()
	terrain.data.maps_changed.connect(_set_map_parameters)
	terrain.data.region_map_changed.connect(_set_map_parameters)


## Distance between the clumps of this field: the preset's spacing times the
## species factor.
func spacing() -> float:
	if species == null:
		return instance_spacing
	return snappedf(instance_spacing * species.spacing_scale, 0.015625)


## Sets the density (graphics preset). Rebuilds the cells when the field is already
## running, so that the preset can change during a game.
func set_density(new_spacing: float, new_grid_width: int) -> void:
	if is_equal_approx(new_spacing, instance_spacing) and new_grid_width == grid_width:
		return
	instance_spacing = new_spacing
	grid_width = new_grid_width
	if _cells.is_empty():
		return
	for cell in _cells:
		if is_instance_valid(cell):
			remove_child(cell)
			cell.queue_free()
	_cells.clear()
	_offsets.clear()
	_rows = maxi(int(cell_width / spacing()), 1)
	_set_static_parameters()
	_create_grid()
	_last_position = Vector3.INF


func _apply_species() -> void:
	process_material = species.process_material
	blade_material = species.blade_material
	texture_density = species.texture_density
	blades_per_clump = species.blades_per_clump
	blade_width = species.blade_width
	blade_segments = species.blade_segments
	blade_height_min = species.blade_height_min
	blade_height_max = species.blade_height_max
	blade_lean_min = species.blade_lean_min
	blade_lean_max = species.blade_lean_max


func _exit_tree() -> void:
	for cell in _cells:
		if is_instance_valid(cell):
			cell.queue_free()
	_cells.clear()


func max_distance() -> float:
	return cell_width * grid_width * 0.5


func _physics_process(_delta: float) -> void:
	var camera := terrain.get_camera()
	if camera == null:
		camera = get_viewport().get_camera_3d()
	if camera == null:
		return
	if _last_position.distance_squared_to(camera.global_position) > 1.0:
		var at := camera.global_position.snapped(Vector3.ONE)
		_position_grid(at)
		RenderingServer.material_set_param(process_material.get_rid(), "camera_position", at)
		_last_position = camera.global_position


func _create_grid() -> void:
	var half := grid_width / 2
	var range_y := terrain.data.get_height_range()
	var aabb := AABB(Vector3(-cell_width * 0.5, range_y.x - 2.0, -cell_width * 0.5),
		Vector3(cell_width, range_y.y - range_y.x + 4.0, cell_width))
	for x in range(-half, half + 1):
		for z in range(-half, half + 1):
			_offsets.append(Vector3(x * _rows * spacing(), 0.0, z * _rows * spacing()))
			var cell := GPUParticles3D.new()
			cell.lifetime = 600.0
			cell.amount = _rows * _rows
			cell.explosiveness = 1.0
			cell.process_material = process_material
			cell.draw_pass_1 = _mesh
			cell.custom_aabb = aabb
			cell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			cell.fixed_fps = process_fixed_fps
			cell.preprocess = 1.0 / float(process_fixed_fps)
			cell.use_fixed_seed = true
			cell.seed = seed
			add_child(cell)
			cell.emitting = true
			_cells.append(cell)


func _position_grid(at: Vector3) -> void:
	for i in _cells.size():
		var cell := _cells[i]
		var snap := Vector3(at.x, 0.0, at.z).snapped(Vector3.ONE) + _offsets[i]
		cell.global_position = (snap / spacing()).round() * spacing()
		cell.reset_physics_interpolation()
		cell.restart(true)


func _set_static_parameters() -> void:
	var rid := process_material.get_rid()
	var density := PackedFloat32Array()
	density.resize(32)
	var colors := PackedVector3Array()
	colors.resize(32)
	for id in mini(texture_density.size(), 32):
		density[id] = texture_density[id]
	for id in mini(texture_colors.size(), 32):
		var c := texture_colors[id]
		colors[id] = Vector3(c.r, c.g, c.b)
	RenderingServer.material_set_param(rid, "texture_density", density)
	RenderingServer.material_set_param(rid, "texture_color", colors)
	RenderingServer.material_set_param(rid, "instance_spacing", spacing())
	RenderingServer.material_set_param(rid, "instance_rows", _rows)
	RenderingServer.material_set_param(rid, "max_dist", max_distance())
	if species != null:
		RenderingServer.material_set_param(rid, "patch_scale", 1.0 / maxf(species.patch_size, 1.0))
		RenderingServer.material_set_param(rid, "patch_from", species.patch_from)
		RenderingServer.material_set_param(rid, "patch_to", species.patch_to)
		RenderingServer.material_set_param(rid, "patch_offset", species.patch_offset)
	if clearing != null:
		RenderingServer.material_set_param(rid, "clearing", clearing.get_rid())
		RenderingServer.material_set_param(rid, "clearing_rect", Vector4(clearing_rect.position.x, clearing_rect.position.y, clearing_rect.size.x, clearing_rect.size.y))
		RenderingServer.material_set_param(rid, "has_clearing", 1.0)


func _set_map_parameters() -> void:
	var rid := process_material.get_rid()
	RenderingServer.material_set_param(rid, "_background_mode", terrain.material.world_background)
	RenderingServer.material_set_param(rid, "_vertex_spacing", terrain.vertex_spacing)
	RenderingServer.material_set_param(rid, "_vertex_density", 1.0 / terrain.vertex_spacing)
	RenderingServer.material_set_param(rid, "_region_size", terrain.region_size)
	RenderingServer.material_set_param(rid, "_region_texel_size", 1.0 / terrain.region_size)
	RenderingServer.material_set_param(rid, "_region_map_size", 32)
	RenderingServer.material_set_param(rid, "_region_map", terrain.data.get_region_map())
	RenderingServer.material_set_param(rid, "_region_locations", terrain.data.get_region_locations())
	RenderingServer.material_set_param(rid, "_height_maps", terrain.data.get_height_maps_rid())
	RenderingServer.material_set_param(rid, "_control_maps", terrain.data.get_control_maps_rid())
	RenderingServer.material_set_param(rid, "_color_maps", terrain.data.get_color_maps_rid())


## A few tapered blades around the origin, from y = 0 (root) to y = 1 (tip):
## the particle scale gives the real height.
func _build_clump() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rng := RandomNumberGenerator.new()
	rng.seed = 1977
	for b in blades_per_clump:
		var yaw := TAU * b / blades_per_clump + rng.randf_range(-0.4, 0.4)
		var out := Vector3(cos(yaw), 0.0, sin(yaw))
		var root := out * rng.randf_range(0.0, 0.05 * (blade_width / 0.045))
		var lean := rng.randf_range(blade_lean_min, blade_lean_max)
		var height := rng.randf_range(blade_height_min, blade_height_max)
		var across := Vector3(-out.z, 0.0, out.x)
		var normal := out.lerp(Vector3.UP, 0.6).normalized()
		var rows: Array[PackedVector3Array] = []
		for s in blade_segments + 1:
			var t := float(s) / blade_segments
			# Curved lean: the tip bends further out than the middle.
			var center := root + Vector3.UP * height * t + out * lean * t * t
			var half := blade_width * 0.5 * (1.0 - t * 0.85)
			rows.append(PackedVector3Array([center - across * half, center + across * half]))
		for s in blade_segments:
			var a := rows[s]
			var c := rows[s + 1]
			_quad(st, normal, a[0], a[1], c[1], c[0])
	st.generate_tangents()
	return st.commit()


func _quad(st: SurfaceTool, normal: Vector3, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for p: Vector3 in [a, b, c, a, c, d]:
		st.set_normal(normal)
		st.set_uv(Vector2(0.0, p.y))
		st.add_vertex(p)
