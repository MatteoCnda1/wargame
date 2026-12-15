extends SceneTree
## Micro-bench of the reticle of the aim (docs/TECH.md 5.6): what `PlayerController.aimed_look` costs while a bow is aimed over the
## shoulder in a world of 150 units (the ray of the camera, the line from the eye to the muzzle and from the muzzle to the point
## the reticle covers). Not a blocking test.
##   godot --headless --path . --script res://tests/bench/aim_ray_bench.gd -- greybox|mannequin
## It runs once per command of the player (60 Hz), whatever the frame rate: the cost per image of a game at 60 images per second is the
## cost per call. Cases: `crowd` (the camera is on the eye, the ray ends on one of the 150 men standing 10 to 40 m ahead), `gaps`
## (the camera 0.55 m to the right goes between the men: nothing is hit, the point is the sighting distance, and the arrow meets a man on its way:
## blocked), `ground` (the ray ends on the ground), `sky` (nothing is hit, nothing in the way), `blocked` (a pillar at the bow cuts the line of the arrow).

const UNIT_COUNT: int = 150
const CALLS: int = 3000

var _root: Node3D


func _initialize() -> void:
	await process_frame
	var scene := BenchUnitKind.scene_from_args(OS.get_cmdline_user_args())
	if scene == null:
		quit(2)
		return
	print("Aim ray bench: %d %s units, %d calls per case" % [UNIT_COUNT, BenchUnitKind.name_of(scene), CALLS])
	_root = Node3D.new()
	root.add_child(_root)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1000.0, 1.0, 1000.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	_root.add_child(floor_body)
	var tough := UnitStats.new()
	tough.max_health = 1.0e9
	for i: int in UNIT_COUNT:
		var at := Vector3(float(i % 15) * 1.1 - 7.7, 0.0, -10.0 - float(i / 15) * 3.0)
		UnitSpawner.spawn(_root, at, PI, 2000 + i, 1, DummyController.new(), 0, true, tough, scene)
	var player := PlayerController.new()
	player.capture_mouse = false
	var archer := UnitSpawner.spawn(_root, Vector3.ZERO, 0.0, 1, 0, player, 0, true, tough, scene)
	archer.equipment.slot = Unit.WeaponSlot.BOW
	archer.ranged.reset()
	archer.ranged.set_nocked(true)
	for i: int in 30:
		await physics_frame
	_case("crowd", archer, player, 0.0, 0.0)
	_case("gaps", archer, player, 0.0, 0.55)
	_case("ground", archer, player, -0.12, 0.55)
	_case("sky", archer, player, 0.45, 0.55)
	var pillar := StaticBody3D.new()
	pillar.collision_layer = 1
	var pillar_shape := CollisionShape3D.new()
	var pillar_box := BoxShape3D.new()
	pillar_box.size = Vector3(0.75, 3.0, 1.0)
	pillar_shape.shape = pillar_box
	pillar.add_child(pillar_shape)
	_root.add_child(pillar)
	pillar.global_position = Vector3(-0.125, 1.5, -2.0)
	await physics_frame
	await physics_frame
	_case("blocked", archer, player, 0.0, 0.55)
	quit()


## `pitch` is the look pitch (radians) of the camera ray, `side` how far to the right of the eye the camera is (metres).
func _case(label: String, archer: Unit, player: PlayerController, pitch: float, side: float) -> void:
	var view := Basis.from_euler(Vector3(pitch, 0.0, 0.0))
	var eye := archer.ranged.eye_point()
	player.set_aim_ray(eye + view * Vector3(side, 0.1, 1.9), view * Vector3.FORWARD, 7, 400.0, 0.4, 1)
	player._yaw = 0.0
	player._pitch = pitch
	var blocked_seen := 0
	var started := Time.get_ticks_usec()
	for i: int in CALLS:
		player.set_aim_ray(eye + view * Vector3(side, 0.1, 1.9), view * Vector3.FORWARD, 7, 400.0, 0.4, 1)
		player.aimed_look(archer)
		if player.aim_blocked:
			blocked_seen += 1
	var total := Time.get_ticks_usec() - started
	# the ray of the camera alone, for the share it takes
	var space := archer.get_world_3d().direct_space_state
	var exclude: Array[RID] = [archer.get_rid()]
	var ray_started := Time.get_ticks_usec()
	for i: int in CALLS:
		AimConvergence.aim_point(space, eye + view * Vector3(side, 0.1, 1.9), view * Vector3.FORWARD, eye, 7, exclude, 400.0, 28.0)
	var ray_total := Time.get_ticks_usec() - ray_started
	print("  %-8s aimed_look: %.1f us per call (the camera ray alone %.1f us); blocked on %d of %d calls" % [label, float(total) / float(CALLS), float(ray_total) / float(CALLS), blocked_seen, CALLS])
