extends "res://tests/map_view/map_tour.gd"
## Looks for holes in the ground and rock around the cave openings: the sky is
## replaced by flat magenta (no fog, no tone mapping), the camera looks at each
## opening from several places, and every magenta pixel with rock above it in
## its column (below the skyline) is a place where the geometry lets the
## background through. Prints one HOLES line per view and exits with code 1 when
## more than `--max-pixels` (default 0) magenta pixels are found in total.
##   tools/render_offscreen.sh run res://tests/map_view/cave_holes_check.tscn 5000 -- [--graphics low|high] [--out <dir>] [--max-pixels N]
## With --out, the views are saved as PNG (holes in magenta) for inspection.

const MAGENTA := Color(1.0, 0.0, 1.0)
## Grass blades make the skyline ragged: magenta this close under the highest
## non-magenta pixel of a column (in pixels) is not counted.
const SKYLINE_BAND := 30
const SKY_REACH := 6
## Views per opening: out of the opening along its axis, to its right, height
## above the ground, height aimed at (the middle of the opening when absent).
const VIEWS := "2.5,0,1.7,1.2;4,-2.5,1.4,1.5;4,2.5,1.4,1.5;7,0,1.7,2;7,-4,1.7,2;7,4,1.7,2;12,0,1.7,2"

## Half-width and height of the zone around each opening that is judged: the
## rock skin and its frame (meters), so that trees and far ridges do not count.
const ZONE_SIDE := 9.0
const ZONE_UP := 14.0
const ZONE_OUT := 4.0

var _failed_pixels := 0
var _zones: Array[Transform3D] = []
var _views_per_opening := 1


func _prepare(map: Node) -> void:
	ground_relative = true
	aim_absolute = true
	for name in _arg("--hide", "").split(",", false):
		for node in map.find_children(name + "*", "Node3D", true, false):
			(node as Node3D).visible = false
	_remove_trees(map)
	if _arg("--paint", "") == "1":
		_paint(map)
	var points := PackedVector3Array()
	for cave in map.get_node("Caves").get_children():
		for holder in cave.get_children():
			if not String(holder.name).begins_with("Entrance"):
				continue
			var mouth: Vector3 = holder.get_meta(&"mouth")
			var out: Vector3 = holder.get_meta(&"out")
			var side := Vector3(-out.z, 0.0, out.x)
			_zones.append(Transform3D(Basis(side, Vector3.UP, out), mouth))
			_views_per_opening = _arg("--views", VIEWS).split(";", false).size()
			for view in _arg("--views", VIEWS).split(";", false):
				var v := view.split_floats(",")
				var at := mouth + out * v[0] + side * v[1]
				points.append_array([Vector3(at.x, v[2], at.z), Vector3(mouth.x, mouth.y + v[3], mouth.z)])
	viewpoints = points
	# Flat background, nothing that changes a pixel's color.
	for world_env in map.find_children("*", "WorldEnvironment", true, false):
		var env := (world_env as WorldEnvironment).environment.duplicate() as Environment
		env.background_mode = Environment.BG_COLOR
		env.background_color = MAGENTA
		env.fog_enabled = false
		env.volumetric_fog_enabled = false
		env.glow_enabled = false
		env.adjustment_enabled = false
		env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
		env.sdfgi_enabled = false
		(world_env as WorldEnvironment).environment = env
		(world_env as WorldEnvironment).camera_attributes = null
	_camera.fov = 70.0


## The needles of a tree against the sky are full of gaps that look like holes:
## the trees (oak, pine) are taken out of the terrain instancer for the check.
func _remove_trees(map: Node) -> void:
	var terrain := map.get_node_or_null("Terrain3D") as Terrain3D
	if terrain == null:
		return
	for id in terrain.assets.get_mesh_count():
		var scene := terrain.assets.get_mesh_asset(id).scene_file
		var asset_name := scene.resource_path.get_file().to_lower() if scene != null else ""
		if asset_name.begins_with("oak") or asset_name.begins_with("pine"):
			terrain.instancer.clear_by_mesh(id)


## Called by the tour after each view is settled.
func _on_view(index: int, image: Image) -> void:
	var holes := _in_zone(count_holes(image), _zones[index / _views_per_opening])
	_failed_pixels += holes.size()
	print("HOLES view %02d: %d px" % [index, holes.size()])
	if not _arg("--out", "").is_empty() and not holes.is_empty():
		for p in holes:
			image.set_pixelv(p, Color(1.0, 1.0, 0.0))


## The holes that fall inside the screen rectangle of the zone around an opening.
func _in_zone(holes: PackedVector2Array, zone: Transform3D) -> PackedVector2Array:
	var low := Vector2(INF, INF)
	var high := Vector2(-INF, -INF)
	for corner in 8:
		var local := Vector3(ZONE_SIDE if corner & 1 else -ZONE_SIDE, ZONE_UP if corner & 2 else 0.0, ZONE_OUT if corner & 4 else -ZONE_OUT)
		var world := zone * local
		if _camera.is_position_behind(world):
			return holes
		var screen := _camera.unproject_position(world)
		low = low.min(screen)
		high = high.max(screen)
	var kept := PackedVector2Array()
	for p in holes:
		if p.x >= low.x and p.x <= high.x and p.y >= low.y and p.y <= high.y:
			kept.append(p)
	return kept


func _on_done() -> void:
	var limit := int(_arg("--max-pixels", "0"))
	print("HOLES total: %d px (limit %d)" % [_failed_pixels, limit])
	get_tree().quit(1 if _failed_pixels > limit else 0)


## Magenta pixels with something that is not magenta above them in the same
## column (the sky above the skyline does not count) and that are not joined to
## the sky by magenta pixels: gaps between the needles of a tree or the blades
## of grass open on the sky and are the silhouette, not a hole in the ground.
static func count_holes(image: Image) -> PackedVector2Array:
	var holes := PackedVector2Array()
	var w := image.get_width()
	var h := image.get_height()
	var data := image.get_data()
	var bytes_per_pixel := 4 if image.get_format() == Image.FORMAT_RGBA8 else 3
	var magenta := PackedByteArray()
	magenta.resize(w * h)
	for p in w * h:
		var i := p * bytes_per_pixel
		magenta[p] = 1 if data[i] > 235 and data[i + 1] < 25 and data[i + 2] > 235 else 0
	# Magenta joined to the top row.
	var sky := PackedByteArray()
	sky.resize(w * h)
	var stack := PackedInt32Array()
	for x in w:
		if magenta[x] == 1:
			sky[x] = 1
			stack.append(x)
	while not stack.is_empty():
		var p := stack[stack.size() - 1]
		stack.resize(stack.size() - 1)
		var px := p % w
		var py := p / w
		for n: int in [p - 1 if px > 0 else -1, p + 1 if px < w - 1 else -1, p - w if py > 0 else -1, p + w if py < h - 1 else -1]:
			if n >= 0 and magenta[n] == 1 and sky[n] == 0:
				sky[n] = 1
				stack.append(n)
	for x in w:
		var first_rock := -1
		for y in h:
			var p := y * w + x
			if magenta[p] == 0:
				if first_rock < 0:
					first_rock = y
			elif first_rock >= 0 and y - first_rock > SKYLINE_BAND and sky[p] == 0 and not _near_sky(sky, w, h, x, y):
				holes.append(Vector2(x, y))
	return holes


## True when a pixel of the sky lies within SKY_REACH pixels (blades of grass
## on the skyline close the sky around a gap of a pixel or two).
static func _near_sky(sky: PackedByteArray, w: int, h: int, x: int, y: int) -> bool:
	for yy in range(maxi(y - SKY_REACH, 0), mini(y + SKY_REACH, h - 1) + 1):
		for xx in range(maxi(x - SKY_REACH, 0), mini(x + SKY_REACH, w - 1) + 1):
			if sky[yy * w + xx] == 1:
				return true
	return false


## Debug (--paint 1): skin red, threshold floor green, tunnel floor blue, tunnel
## walls cyan, all unshaded, to see what covers what.
func _paint(map: Node) -> void:
	for mesh_instance in map.find_children("*", "MeshInstance3D", true, false):
		var m := mesh_instance as MeshInstance3D
		if m.name == "Portal":
			m.set_surface_override_material(0, _flat(Color(1, 0, 0)))
			m.set_surface_override_material(1, _flat(Color(0, 1, 0)))
		elif String(m.name).begins_with("Cave"):
			m.set_surface_override_material(0, _flat(Color(0, 0, 1)))
			m.set_surface_override_material(1, _flat(Color(0, 1, 1)))


func _flat(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = color
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material
