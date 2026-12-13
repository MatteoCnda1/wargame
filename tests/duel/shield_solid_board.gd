extends DemoStage
## The solid shield of the simulation drawn over the mannequin that carries it: a board to check that the
## collision shape (the footprint the UnitContacts solver uses) lies on the shield that is drawn. For each
## state the shape is the translucent box (the shield) and the translucent cylinder (the body capsule), seen
## from the front-left and from above. Nothing here is read by the game: it is a measuring board.
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tests/duel/shield_solid_board.tscn <dir> 640 30
## SOLID_VIEW=top films from above only, SOLID_VIEW=side from the left only.

const SLOT_TICKS: int = 80
const SPACING: float = 3.0

const CASES: Array[Dictionary] = [
	{"title": "Carried (idle)", "script": "idle"},
	{"title": "Raised (guard)", "script": "block"},
	{"title": "Guard hit (impact recoil)", "script": "impact"},
	{"title": "Striking (wind-up)", "script": "attack"},
	{"title": "Crouched, carried", "script": "crouch"},
	{"title": "Crouched, raised", "script": "crouch_block"},
]

var _units: Array[Unit] = []
var _boxes: Array[MeshInstance3D] = []
var _bodies: Array[MeshInstance3D] = []
var _view: String = ""


func _ready() -> void:
	super()
	_view = OS.get_environment("SOLID_VIEW")
	var box_material := StandardMaterial3D.new()
	box_material.albedo_color = Color(1.0, 0.15, 0.1, 0.45)
	box_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	box_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	box_material.no_depth_test = true
	var body_material := StandardMaterial3D.new()
	body_material.albedo_color = Color(0.1, 0.5, 1.0, 0.25)
	body_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	body_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	body_material.no_depth_test = true
	for i: int in CASES.size():
		var script := ScriptedController.new().look(0, 0.0)
		match CASES[i]["script"]:
			"block":
				script.block(0, true)
			"impact":
				script.block(0, true)
			"attack":
				script.attack(10, 1)
			"crouch":
				script.crouch(0, true)
			"crouch_block":
				script.crouch(0, true).block(0, true)
		var unit := spawn(Vector3((float(i) - 2.5) * SPACING, 0.0, 0.0), 0.0, 10 + i, 0, script, 1000.0)
		_units.append(unit)
		var box := MeshInstance3D.new()
		box.mesh = BoxMesh.new()
		box.material_override = box_material
		unit.add_child(box)
		_boxes.append(box)
		var body := MeshInstance3D.new()
		var capsule := CapsuleMesh.new()
		capsule.radius = 0.35
		capsule.height = 1.8
		body.mesh = capsule
		body.position = Vector3(0.0, 0.9, 0.0)
		body.material_override = body_material
		unit.add_child(body)
		_bodies.append(body)


func _physics_process(delta: float) -> void:
	super(delta)
	var slot := mini(tick() / SLOT_TICKS, CASES.size() - 1)
	var local := tick() - slot * SLOT_TICKS
	for i: int in _units.size():
		var unit := _units[i]
		var solid := unit.solid
		var box := _boxes[i]
		box.visible = solid.has_shield
		var footprint := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
		solid.footprint(footprint)
		var yaw := solid.yaw_degrees * PI / 180.0
		box.position = Vector3(solid.position.x, solid.position.y, -solid.position.z)
		box.basis = Basis(Vector3.UP, yaw)
		(box.mesh as BoxMesh).size = Vector3(footprint[4] * 2.0, solid.half_height * 2.0 * cos(deg_to_rad(solid.pitch_degrees)), footprint[5] * 2.0)
	# The guard hit: a blow lands on the raised shield.
	var unit := _units[slot]
	if CASES[slot]["script"] == "impact" and local == 30:
		spawn(unit.global_position + Vector3(0.0, 0.0, -1.2), PI, 300, 1, ScriptedController.new().look(0, PI).attack(0, 1), 1000.0)
	caption("%d / %d   %s" % [slot + 1, CASES.size(), CASES[slot]["title"]])
	var centre := unit.global_position + Vector3(0.0, 1.0, 0.0)
	match _view:
		"top":
			look_camera(centre + Vector3(0.0, 5.0, 0.01), centre)
		"side":
			look_camera(centre + Vector3(-3.0, 1.2, -1.5), centre)
		_:
			if local < SLOT_TICKS / 2:
				look_camera(centre + Vector3(-2.6, 1.2, -2.2), centre)
			else:
				look_camera(centre + Vector3(0.0, 5.0, 0.01), centre)
