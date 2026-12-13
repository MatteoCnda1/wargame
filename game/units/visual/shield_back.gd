class_name ShieldBack
extends RefCounted
## The back of the round shield, built from primitives and one procedural texture (no asset): vertical
## planks with their seams, an iron rim, the hollow of the boss seen from behind, two iron straps across the
## disc held by rivets, the hand grip and the forearm strap in leather. The model of the shield is a disc of
## 1 m (scaled to the shield's width and height), its front (the boss) towards +Z: the back is everything at
## negative Z. The player looks at it in first person, at 0.4 m. Presentation only.

const PLANK_COUNT: int = 6
const TEXTURE_SIZE: int = 256

static var _planks: ImageTexture
static var _materials: Dictionary = {}


## Adds the back to `shield` (the node of GreyboxShield). Safe to call once per shield.
static func build(shield: Node3D) -> void:
	var back := Node3D.new()
	back.name = "Back"
	shield.add_child(back)
	# Planks: a disc a little under the face, wood darker than the face (it is the underside of the boards).
	_add(back, "Planks", _cylinder(0.48, 0.48, 0.012, 40), _material(&"planks"), Vector3(0.0, 0.0, -0.021), true)
	# Iron rim all round the edge (a ring seen from behind), a little proud of the planks.
	_add(back, "RimIron", _torus(0.455, 0.505, 40, 8), _material(&"iron"), Vector3(0.0, 0.0, -0.03), true)
	# Two straps across the disc, horizontal: they carry the grip and hold the planks together.
	for y: float in [-0.2, 0.2]:
		_add(back, "Strap", _box(Vector3(0.9, 0.06, 0.012)), _material(&"iron"), Vector3(0.0, y, -0.033))
		for x: float in [-0.36, -0.18, 0.18, 0.36]:
			_add(back, "Rivet", _sphere(0.017), _material(&"iron"), Vector3(x, y, -0.041))
	# The inside of the boss: a shallow iron bowl with a vertical bar across it (the hand reaches in).
	_add(back, "BossInside", _cylinder(0.105, 0.1, 0.03, 24), _material(&"iron"), Vector3(0.0, 0.0, -0.046), true)
	_add(back, "GripBar", _box(Vector3(0.034, 0.15, 0.034)), _material(&"leather"), Vector3(0.0, 0.0, -0.075))
	for y: float in [-0.075, 0.075]:
		_add(back, "GripPost", _box(Vector3(0.05, 0.03, 0.03)), _material(&"iron"), Vector3(0.0, y, -0.062))
	# The forearm strap, wide leather, between the straps, off the centre.
	_add(back, "Strap Leather", _box(Vector3(0.2, 0.07, 0.014)), _material(&"leather"), Vector3(0.0, -0.07, -0.052))


static func _add(parent: Node3D, node_name: String, mesh: PrimitiveMesh, material: Material, position: Vector3, face_z: bool = false) -> void:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	# The material of the mesh, not `material_override` (which would win over the surface overrides the
	# proximity fade, the army colours and the first person overdraw put on the surfaces).
	mesh.material = material
	instance.mesh = mesh
	instance.position = position
	if face_z:
		# Cylinders and tori stand along Y: lay them down so that their axis is the Z of the shield.
		instance.rotation = Vector3(PI * 0.5, 0.0, 0.0)
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF # no shadow of the shield on itself
	parent.add_child(instance)


static func _cylinder(top: float, bottom: float, height: float, segments: int) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = segments
	mesh.rings = 1
	return mesh


static func _torus(inner: float, outer: float, segments: int, rings: int) -> TorusMesh:
	var mesh := TorusMesh.new()
	mesh.inner_radius = inner
	mesh.outer_radius = outer
	mesh.rings = segments
	mesh.ring_segments = rings
	return mesh


static func _box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


static func _sphere(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 10
	mesh.rings = 5
	return mesh


## Shared by every shield (the draw calls stay batched).
static func _material(kind: StringName) -> StandardMaterial3D:
	var found: StandardMaterial3D = _materials.get(kind) as StandardMaterial3D
	if found != null:
		return found
	var material := StandardMaterial3D.new()
	match kind:
		&"planks":
			material.albedo_texture = _plank_texture()
			material.albedo_color = Color(0.82, 0.7, 0.55)
			material.roughness = 0.9
		&"iron":
			material.albedo_color = Color(0.3, 0.3, 0.33)
			material.metallic = 0.55
			material.roughness = 0.5
		&"leather":
			material.albedo_color = Color(0.3, 0.19, 0.1)
			material.roughness = 0.85
	_materials[kind] = material
	return material


## Vertical boards: stripes of slightly different brown, a dark seam between two boards, and a little grain
## (a fixed pseudo-random sequence: the same texture on every machine).
static func _plank_texture() -> ImageTexture:
	if _planks != null:
		return _planks
	var image := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGB8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 4242
	var tone: Array[float] = []
	for i: int in PLANK_COUNT:
		tone.append(rng.randf_range(0.78, 1.0))
	for x: int in TEXTURE_SIZE:
		var plank: int = x * PLANK_COUNT / TEXTURE_SIZE
		var local: float = float(x * PLANK_COUNT % TEXTURE_SIZE) / float(TEXTURE_SIZE)
		var seam: float = 0.45 if local < 0.04 or local > 0.96 else 1.0
		for y: int in TEXTURE_SIZE:
			var grain: float = 0.93 + 0.07 * sin(float(y) * 0.21 + float(plank) * 5.1 + local * 9.0) + rng.randf_range(-0.025, 0.025)
			var shade: float = tone[plank] * seam * grain
			image.set_pixel(x, y, Color(0.55 * shade, 0.38 * shade, 0.22 * shade))
	_planks = ImageTexture.create_from_image(image)
	return _planks
