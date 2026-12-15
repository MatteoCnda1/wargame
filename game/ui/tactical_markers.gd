class_name TacticalMarkers
extends Node3D
## The marks the tactical view draws in the world (docs/TECH.md 5.7), in simple shapes: a marker over every living unit in the
## colour of its army (one MultiMesh, one draw call, kept at the same size on the screen), a ring under the unit the cursor is on,
## a ring under the unit that was designated, and for a designated point a ring laid on the terrain and a pin above it.
## Presentation only: it reads the units and the terrain, and writes nothing to them.

const ARMY_PALETTE: ArmyPalette = preload("res://game/data/visual/army_palette.tres")
const SHADER: Shader = preload("res://game/ui/tactical_marker.gdshader")
## Floats per instance in a MultiMesh buffer: a 3x4 transform, a colour and four custom values.
const _STRIDE: int = 20

var settings: TacticalViewSettings
var terrain: Terrain3D

var _units_mesh := MultiMesh.new()
var _units_node := MultiMeshInstance3D.new()
var _pin_mesh := MultiMesh.new()
var _pin_node := MultiMeshInstance3D.new()
var _material := ShaderMaterial.new()
var _hover_ring := MeshInstance3D.new()
var _designated_ring := MeshInstance3D.new()
var _point_ring := MeshInstance3D.new()
var _buffer := PackedFloat32Array()
var _capacity: int = 0
## Number of markers drawn at the last update (tests).
var shown: int = 0
## Tests only: fill `colors` and `custom` (two dictionaries a frame are a cost per unit that the game has no use for).
var record: bool = false
## Colour of the marker of each unit as last written, by unit_id (tests, with `record`).
var colors: Dictionary = {}
## The custom data (kind, scale, flag) of each marker as last written, by unit_id (tests, with `record`).
var custom: Dictionary = {}
var point_visible: bool = false
var point_position: Vector3 = Vector3.ZERO
var _pulse_clock: float = 0.0
var _point_base_scale: float = 1.0


func setup(view_settings: TacticalViewSettings, view_terrain: Terrain3D) -> void:
	settings = view_settings
	terrain = view_terrain
	_material.shader = SHADER
	_material.set_shader_parameter(&"size_px", settings.marker_size_px)
	_material.set_shader_parameter(&"min_world", settings.marker_min_world)
	_material.set_shader_parameter(&"max_world", settings.marker_max_world)
	_material.set_shader_parameter(&"hover_color", Vector3(settings.hover_color.r, settings.hover_color.g, settings.hover_color.b))
	_material.set_shader_parameter(&"designated_color", Vector3(settings.designated_unit_color.r, settings.designated_unit_color.g, settings.designated_unit_color.b))
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = _material
	for pair: Array in [[_units_mesh, _units_node], [_pin_mesh, _pin_node]]:
		var mm: MultiMesh = pair[0]
		var node: MultiMeshInstance3D = pair[1]
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_colors = true
		mm.use_custom_data = true
		mm.mesh = quad
		node.multimesh = mm
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.custom_aabb = AABB(Vector3(-4000.0, -500.0, -4000.0), Vector3(8000.0, 1500.0, 8000.0))
		add_child(node)
	_pin_mesh.instance_count = 1
	_pin_mesh.visible_instance_count = 0
	_set_ring(_hover_ring, _flat_ring(settings.hover_ring_radius, 0.16, settings.hover_color))
	_set_ring(_designated_ring, _flat_ring(settings.hover_ring_radius * 1.15, 0.2, settings.designated_unit_color))
	_hover_ring.visible = false
	_designated_ring.visible = false
	_point_ring.visible = false
	add_child(_hover_ring)
	add_child(_designated_ring)
	add_child(_point_ring)
	_point_ring.top_level = true
	_point_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


## One marker per living unit; `hovered` and `designated` are drawn larger / outlined. `player` gets the diamond.
func update_units(units: Array[Unit], player: Unit, hovered: Unit, designated: Unit) -> void:
	_ensure_capacity(units.size())
	var index := 0
	if record:
		colors.clear()
		custom.clear()
	for unit: Unit in units:
		if not is_instance_valid(unit) or not unit.is_inside_tree() or (unit.is_dead and not settings.dead_marker_enabled):
			continue
		var origin := unit.get_global_transform_interpolated().origin + Vector3.UP * settings.marker_height
		var color := ARMY_PALETTE.color_for(unit.army_id)
		if unit.is_dead:
			color = color.darkened(0.6)
		var kind := float(settings.marker_shape_for(unit.army_id))
		var is_player := 1.0 if unit == player else 0.0
		var scale := settings.player_marker_scale if unit == player else 1.0
		var flag := 0.0
		if unit == designated:
			flag = 2.0
			scale = maxf(scale, settings.hover_marker_scale)
		if unit == hovered:
			flag = 1.0
			scale = maxf(scale, settings.hover_marker_scale)
		_write(index, origin, color, Vector4(kind, scale, flag, is_player))
		if record:
			colors[unit.unit_id] = color
			custom[unit.unit_id] = Vector4(kind, scale, flag, is_player)
		index += 1
	shown = index
	_units_mesh.visible_instance_count = index
	_units_mesh.buffer = _buffer
	_move_ring(_hover_ring, hovered)
	_move_ring(_designated_ring, designated if designated != hovered else null)


## Shows the pin and the ring of a designated point (terrain-conforming ring, built once).
func show_point(point: Vector3) -> void:
	point_visible = true
	point_position = point
	_point_ring.mesh = _terrain_ring(point, settings.point_ring_radius, 0.2, settings.point_color)
	_point_ring.material_override = _ring_material()
	_point_ring.visible = true
	_point_ring.global_position = point
	var pin_buffer := PackedFloat32Array()
	pin_buffer.resize(_STRIDE)
	_fill(pin_buffer, 0, point + Vector3.UP * settings.point_pin_height, settings.point_color, Vector4(0.0, 1.25, 2.0, 0.0))
	_pin_mesh.visible_instance_count = 1
	_pin_mesh.buffer = pin_buffer


func clear_point() -> void:
	point_visible = false
	_point_ring.visible = false
	_pin_mesh.visible_instance_count = 0


## Animates the ring of the point (a slow pulse) and keeps it readable from far away. `distance` is that of the camera.
func animate(delta: float, camera_distance: float) -> void:
	_pulse_clock += delta
	if not point_visible:
		return
	var far_scale := maxf(1.0, camera_distance * 0.012 / maxf(settings.point_ring_radius, 0.01))
	var pulse := 1.0 + 0.06 * sin(_pulse_clock * 4.0)
	_point_base_scale = far_scale
	_point_ring.scale = Vector3(far_scale * pulse, 1.0, far_scale * pulse)


func set_shown(visible_now: bool) -> void:
	visible = visible_now


# --- internals -------------------------------------------------------------------------------------------------------

func _ensure_capacity(count: int) -> void:
	if count <= _capacity:
		return
	_capacity = maxi(64, nearest_po2(count))
	_units_mesh.instance_count = _capacity
	_buffer.resize(_capacity * _STRIDE)


func _write(index: int, origin: Vector3, color: Color, custom: Vector4) -> void:
	_fill(_buffer, index * _STRIDE, origin, color, custom)


static func _fill(buffer: PackedFloat32Array, at: int, origin: Vector3, color: Color, custom: Vector4) -> void:
	# Rows of the 3x4 transform, identity basis: (1 0 0 ox) (0 1 0 oy) (0 0 1 oz).
	buffer[at] = 1.0
	buffer[at + 1] = 0.0
	buffer[at + 2] = 0.0
	buffer[at + 3] = origin.x
	buffer[at + 4] = 0.0
	buffer[at + 5] = 1.0
	buffer[at + 6] = 0.0
	buffer[at + 7] = origin.y
	buffer[at + 8] = 0.0
	buffer[at + 9] = 0.0
	buffer[at + 10] = 1.0
	buffer[at + 11] = origin.z
	buffer[at + 12] = color.r
	buffer[at + 13] = color.g
	buffer[at + 14] = color.b
	buffer[at + 15] = color.a
	buffer[at + 16] = custom.x
	buffer[at + 17] = custom.y
	buffer[at + 18] = custom.z
	buffer[at + 19] = custom.w


func _move_ring(ring: MeshInstance3D, unit: Unit) -> void:
	if unit == null or not is_instance_valid(unit) or not unit.is_inside_tree() or unit.is_dead:
		ring.visible = false
		return
	var feet := unit.get_global_transform_interpolated().origin
	var up := Vector3.UP
	if terrain != null:
		up = TerrainSurface.normal_at(terrain, feet.x, feet.z)
	# Lie the ring on the ground under the unit.
	var side := up.cross(Vector3.FORWARD).normalized() if absf(up.dot(Vector3.FORWARD)) < 0.99 else Vector3.RIGHT
	var forward := side.cross(up).normalized()
	ring.global_transform = Transform3D(Basis(side, up, -forward), feet + up * 0.05)
	ring.visible = true


func _set_ring(node: MeshInstance3D, mesh: Mesh) -> void:
	node.mesh = mesh
	node.material_override = _ring_material()
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.top_level = true


## The colours of a ring are in its vertices (the ring itself, between two dark bands).
func _ring_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.no_depth_test = true # a ring on a slope must not sink into the ground
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	material.disable_fog = true
	material.render_priority = 2
	return material


## A flat ring in the XZ plane, centred on the origin: the coloured band between two dark bands (`ring_outline_width`).
func _flat_ring(radius: float, width: float, color: Color, segments: int = 40) -> ArrayMesh:
	return _banded_ring(radius, width, color, segments, func(_direction: Vector3, _r: float) -> float: return 0.0)


## A ring laid on the terrain around `centre` (the heights are read for every vertex), relative to `centre`.
func _terrain_ring(centre: Vector3, radius: float, width: float, color: Color, segments: int = 56) -> ArrayMesh:
	var lift := func(direction: Vector3, r: float) -> float:
		var p := centre + direction * r
		var h := TerrainSurface.height_at(terrain, p.x, p.z) if terrain != null else centre.y
		return (centre.y if is_nan(h) else h) - centre.y + 0.07
	return _banded_ring(radius, width, color, segments, lift)


func _banded_ring(radius: float, width: float, color: Color, segments: int, height_at_radius: Callable) -> ArrayMesh:
	var outline := settings.ring_outline_width
	var dark := Color(settings.ring_outline_color.r, settings.ring_outline_color.g, settings.ring_outline_color.b, 0.92)
	var main := Color(color.r, color.g, color.b, 0.95)
	# Three bands, outermost last: dark, colour, dark. Each has its own vertices (its own colour).
	var bands := [[radius - width - outline, radius - width, dark], [radius - width, radius, main], [radius, radius + outline, dark]]
	var vertices := PackedVector3Array()
	var colors_out := PackedColorArray()
	var indices := PackedInt32Array()
	for band: Array in bands:
		var base := vertices.size()
		for i: int in segments:
			var angle := float(i) * TAU / float(segments)
			var direction := Vector3(cos(angle), 0.0, sin(angle))
			for r: float in [band[0], band[1]]:
				vertices.append(Vector3(direction.x * r, height_at_radius.call(direction, r), direction.z * r))
				colors_out.append(band[2])
		for i: int in segments:
			var a := base + i * 2
			var b := base + ((i + 1) % segments) * 2
			indices.append_array([a, a + 1, b + 1, a, b + 1, b])
	return _mesh_from(vertices, indices, colors_out)


static func _mesh_from(vertices: PackedVector3Array, indices: PackedInt32Array, colors_in: PackedColorArray) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors_in
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
