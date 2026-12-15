extends TestSuite
## Phase 2b, aiming in every direction: the pitch limits of the weapon (.tres), the direction the command carries when the
## camera is over the shoulder (AimConvergence + PlayerController.aimed_look), what the reticle is worth at short range, and
## the proof that the simulation never reads the camera.

var fx: Phase2Fixture
var _lane: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = true
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()
	ProjectileSystem.reset()


func _tough() -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	return stats


func _origin() -> Vector3:
	_lane += 1
	ProjectileSystem.reset()
	return Vector3(-1500.0 + 40.0 * _lane, 0.0, 0.0)


func _archer(origin: Vector3, controller: UnitController, slot: int = Unit.WeaponSlot.BOW) -> Unit:
	var unit := fx.spawn(origin, 0.0, 700 + _lane, controller, 0, _tough())
	unit.equipment.slot = slot
	unit.ranged.reset()
	unit.ranged.set_nocked(true)
	return unit


func _data(unit: Unit) -> RangedWeaponData:
	return unit.equipment.active_ranged()


## The controller of a player whose camera is `behind` metres behind the eye, `right` to the right and `up` above it, looking
## along yaw / pitch (what the camera rig hands over every frame).
func _player_with_camera(unit: Unit, right: float, up: float, behind: float, yaw: float, pitch: float) -> PlayerController:
	var player := PlayerController.new()
	player.capture_mouse = false
	var view := Basis.from_euler(Vector3(pitch, yaw, 0.0))
	var eye := unit.ranged.eye_point()
	player.set_aim_ray(eye + view * Vector3(right, up, behind), view * Vector3.FORWARD, 7, 400.0, 0.4)
	player.on_attached(unit)
	player.on_respawn(unit)
	return player


func _look_of(player: PlayerController, yaw: float, pitch: float) -> void:
	player._yaw = yaw
	player._pitch = pitch


## The line of the arrow for angles: muzzle and unit direction.
func _line(unit: Unit, angles: Vector2) -> Array[Vector3]:
	var data := _data(unit)
	var muzzle := unit.ranged.muzzle_point(data, angles.x, UnitRanged.clamp_pitch(data, angles.y))
	var direction := Basis.from_euler(Vector3(UnitRanged.clamp_pitch(data, angles.y), angles.x, 0.0)) * Vector3.FORWARD
	return [muzzle, direction]


func _distance_to_line(point: Vector3, start: Vector3, direction: Vector3) -> float:
	return (point - start).cross(direction).length()


func _free(units: Array[Unit]) -> void:
	for unit: Unit in units:
		unit.free()
	ProjectileSystem.reset()


# --- Pitch limits ---------------------------------------------------------------------------------------------

func test_the_arrow_follows_the_pitch_up_to_the_limits_of_the_weapon_and_no_further() -> bool:
	var data := load("res://game/data/ranged/longbow.tres") as RangedWeaponData
	var low := deg_to_rad(data.aim_pitch_min_degrees)
	var high := deg_to_rad(data.aim_pitch_max_degrees)
	check(data.aim_pitch_min_degrees <= -45.0 and data.aim_pitch_max_degrees >= 60.0, "the limits are in the .tres and wide: from %.0f to %.0f degrees" % [data.aim_pitch_min_degrees, data.aim_pitch_max_degrees])
	for case: Array in [[-0.5, -0.5], [0.0, 0.0], [0.7, 0.7], [-1.5, low], [1.5, high]]:
		var origin := _origin()
		var script := ScriptedController.new().look(0, 0.0, case[0]).attack(2, 110)
		var unit := _archer(origin, script)
		var loosed: Array = []
		unit.projectile_loosed.connect(func(_i: int, _t: float, _m: Vector3, velocity: Vector3) -> void: loosed.append(velocity))
		fx.step([unit] as Array[Unit], 200)
		check_eq(loosed.size(), 1, "pitch %.2f: one arrow loosed" % case[0])
		if not loosed.is_empty():
			var velocity: Vector3 = loosed[0]
			var pitch := asin(velocity.normalized().y)
			var zeroing := unit.ranged.zeroing_pitch(data, velocity.length())
			# the sway of the aim (a fraction of a degree) is the only thing on top of the pitch and the sights
			check(absf(pitch - (float(case[1]) + zeroing)) < 0.02, "look pitch %.2f: the arrow leaves at %.3f, the weapon allows %.3f (+ sights %.3f)" % [case[0], pitch, case[1], zeroing])
		_free([unit] as Array[Unit])
	return true


func test_the_unit_that_aims_up_leans_back_and_down_leans_forward_on_the_screen() -> bool:
	# presentation: the lean of the spine follows the pitch the weapon is pointed at (see the mannequin suite for the
	# bones); here only the weapon pitch it is computed from
	var origin := _origin()
	var unit := _archer(origin, ScriptedController.new())
	var data := _data(unit)
	unit.look_pitch = 1.5
	check(absf(unit.ranged.weapon_pitch(data) - deg_to_rad(data.aim_pitch_max_degrees)) < 1.0e-6, "the weapon pitch is cut at the upper limit")
	unit.look_pitch = -1.5
	check(absf(unit.ranged.weapon_pitch(data) - deg_to_rad(data.aim_pitch_min_degrees)) < 1.0e-6, "and at the lower limit")
	_free([unit] as Array[Unit])
	return true


# --- The camera is over the shoulder: where the arrow goes -----------------------------------------------------

func test_with_nothing_in_the_way_the_arrow_crosses_the_reticle_at_the_sighting_distance() -> bool:
	for slot: int in [Unit.WeaponSlot.BOW, Unit.WeaponSlot.CROSSBOW]:
		var origin := _origin()
		var script := ScriptedController.new()
		var unit := _archer(origin, script, slot)
		var data := _data(unit)
		var camera_yaw := 0.2
		var camera_pitch := 0.03
		var player := _player_with_camera(unit, 0.55, 0.1, 1.9, camera_yaw, camera_pitch)
		_look_of(player, camera_yaw, camera_pitch)
		var angles := player.aimed_look(unit)
		var line := _line(unit, angles)
		# the point of the camera ray at the sighting distance: the arrow line (before the sights lift it) goes through it
		var view := Basis.from_euler(Vector3(camera_pitch, camera_yaw, 0.0))
		var eye := unit.ranged.eye_point()
		var camera := eye + view * Vector3(0.55, 0.1, 1.9)
		var along := view.z.dot(eye - camera) * -1.0 # the ray starts where the eye is abeam
		var point := camera + view * Vector3.FORWARD * (along + data.zero_distance)
		check(_distance_to_line(point, line[0], line[1]) < 0.01, "%s: the line of the arrow goes through the point of the ray at %.0f m (off by %.3f m)" % [data.resource_path.get_file(), data.zero_distance, _distance_to_line(point, line[0], line[1])])
		_free([unit] as Array[Unit])
	return true


func test_the_arrow_loosed_with_the_camera_on_the_shoulder_lands_on_the_reticle_at_the_sighting_distance() -> bool:
	var origin := _origin()
	var unit := _archer(origin, ScriptedController.new())
	var data := _data(unit)
	var player := _player_with_camera(unit, 0.55, 0.1, 1.9, 0.0, 0.0)
	_look_of(player, 0.0, 0.0)
	var angles := player.aimed_look(unit)
	unit.look_yaw = angles.x
	unit.look_pitch = angles.y
	var direction := unit.ranged.aim_direction(data, data.speed_at(1.0))
	var muzzle := unit.ranged.muzzle_point(data, angles.x, unit.ranged.weapon_pitch(data))
	var speed := data.speed_at(1.0)
	var rules := ProjectileSystem.rules
	var k := data.projectile.drag_k(rules.air_density)
	var out: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var position := muzzle
	var velocity := direction * speed
	var eye := unit.ranged.eye_point()
	var reticle := Vector3(origin.x + 0.55, eye.y + 0.1, eye.z - data.zero_distance) # the camera ray at the sighting distance
	var crossed := position
	for tick: int in 600:
		Ballistics.step(position, velocity, k, rules.gravity, 1.0 / 60.0, out)
		if out[0].z <= reticle.z:
			var fraction := (position.z - reticle.z) / (position.z - out[0].z)
			crossed = position.lerp(out[0], fraction)
			break
		position = out[0]
		velocity = out[1]
	check(absf(crossed.x - reticle.x) < 0.05, "at the sighting distance the arrow is on the reticle sideways (%.3f m)" % (crossed.x - reticle.x))
	check(absf(crossed.y - reticle.y) < 0.1, "and in height (%.3f m)" % (crossed.y - reticle.y))
	_free([unit] as Array[Unit])
	return true


func test_the_reticle_aims_the_arrow_at_what_the_camera_ray_meets() -> bool:
	var origin := _origin()
	var unit := _archer(origin, ScriptedController.new())
	var target := fx.spawn(origin + Vector3(0.9, 0.0, -14.0), PI, 960 + _lane, DummyController.new(), 1, _tough())
	await tree.physics_frame
	await tree.physics_frame
	var eye := unit.ranged.eye_point()
	var camera := eye + Vector3(0.55, 0.1, 1.9)
	# the camera looks along -Z at the target's chest: the ray goes from 1.9 m behind the eye to a point 0.9 m to the right
	var chest := target.global_position + Vector3(0.0, 1.2, 0.0)
	var to_chest := (chest - camera).normalized()
	var yaw := atan2(-to_chest.x, -to_chest.z)
	var pitch := asin(to_chest.y)
	var player := PlayerController.new()
	player.capture_mouse = false
	player.set_aim_ray(camera, to_chest, 7, 400.0, 0.4)
	player.on_attached(unit)
	_look_of(player, yaw, pitch)
	var angles := player.aimed_look(unit)
	var line := _line(unit, angles)
	var space := unit.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.create(camera, camera + to_chest * 100.0, 7)
	query.exclude = [unit.get_rid()]
	var hit := space.intersect_ray(query)
	check(not hit.is_empty(), "the camera ray meets the unit in front")
	if not hit.is_empty():
		var point: Vector3 = hit["position"]
		check(_distance_to_line(point, line[0], line[1]) < 0.02, "the line of the arrow goes through the point the reticle covers (off by %.3f m)" % _distance_to_line(point, line[0], line[1]))
		var shot_yaw := angles.x
		check(absf(shot_yaw - yaw) > 0.005, "and it is not the direction of the camera (the command carries %.4f, the camera looks at %.4f)" % [shot_yaw, yaw])
	_free([unit, target] as Array[Unit])
	return true


func test_a_thing_between_the_camera_and_the_shooter_is_not_what_is_aimed_at() -> bool:
	var origin := _origin()
	var unit := _archer(origin, ScriptedController.new())
	# a friend standing just behind the archer, on the camera ray
	var behind := fx.spawn(origin + Vector3(0.0, 0.0, 1.2), 0.0, 970 + _lane, DummyController.new(), 0, _tough())
	await tree.physics_frame
	await tree.physics_frame
	var player := _player_with_camera(unit, 0.0, 0.0, 2.4, 0.0, 0.0)
	_look_of(player, 0.0, 0.0)
	var angles := player.aimed_look(unit)
	check(absf(angles.x) < 0.01 and absf(angles.y) < 0.03, "the unit behind the archer does not take the aim (yaw %.4f, pitch %.4f)" % [angles.x, angles.y])
	_free([unit, behind] as Array[Unit])
	return true


func test_a_wall_in_front_of_the_muzzle_keeps_the_look_of_the_camera() -> bool:
	var origin := _origin()
	var unit := _archer(origin, ScriptedController.new())
	var wall := StaticBody3D.new()
	wall.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6.0, 4.0, 0.2)
	shape.shape = box
	wall.add_child(shape)
	fx.root.add_child(wall)
	wall.global_position = origin + Vector3(0.0, 2.0, -0.7) # 0.2 m in front of the muzzle
	await tree.physics_frame
	await tree.physics_frame
	var player := _player_with_camera(unit, 0.55, 0.1, 1.9, 0.1, 0.0)
	_look_of(player, 0.1, 0.0)
	var angles := player.aimed_look(unit)
	check(absf(angles.x - 0.1) < 1.0e-6 and absf(angles.y) < 1.0e-6, "too close to turn towards: the raw look stays (%.4f, %.4f)" % [angles.x, angles.y])
	wall.free()
	_free([unit] as Array[Unit])
	return true


func test_no_camera_no_change_the_look_is_the_raw_one() -> bool:
	var origin := _origin()
	var unit := _archer(origin, ScriptedController.new())
	var player := PlayerController.new()
	player.capture_mouse = false
	player.on_attached(unit)
	_look_of(player, 0.4, -0.2)
	var angles := player.aimed_look(unit)
	check_eq(angles, Vector2(0.4, -0.2), "a controller that was never given a camera ray keeps the mouse angles")
	_free([unit] as Array[Unit])
	return true


func test_the_aim_gives_the_command_the_converged_direction_only_while_aiming() -> bool:
	var origin := _origin()
	var player := PlayerController.new()
	player.capture_mouse = false
	var unit := _archer(origin, player)
	var view := Basis.from_euler(Vector3(0.0, 0.3, 0.0))
	player.set_aim_ray(unit.ranged.eye_point() + view * Vector3(0.55, 0.1, 1.9), view * Vector3.FORWARD, 7, 400.0, 0.4)
	_look_of(player, 0.3, 0.0)
	var idle := player.produce(unit, 1)
	check_eq(idle.look_yaw, 0.3, "without the aim button the command carries the mouse angles")
	unit.ranged.is_aiming = true
	Input.action_press("block")
	var aimed := player.produce(unit, 2)
	Input.action_release("block")
	check(absf(aimed.look_yaw - 0.3) > 0.003, "aiming: the command carries the direction of the arrow, not the one of the camera (%.4f)" % aimed.look_yaw)
	check(absf(aimed.look_yaw - 0.3) < 0.1, "and it is only a few degrees away")
	unit.ranged.is_aiming = false
	_free([unit] as Array[Unit])
	return true


# --- Parallax -------------------------------------------------------------------------------------------------

## How far the line of the arrow is from the camera ray (metres, sideways) at `distance` metres from the shooter, for a point
## aimed at `aimed` metres. Numbers for docs/TECH.md 5.6.
func test_parallax_of_the_reticle_at_short_range() -> bool:
	var origin := _origin()
	var unit := _archer(origin, ScriptedController.new())
	var data := _data(unit)
	var player := _player_with_camera(unit, 0.55, 0.1, 1.9, 0.0, 0.0)
	_look_of(player, 0.0, 0.0)
	var angles := player.aimed_look(unit)
	var line := _line(unit, angles)
	var eye := unit.ranged.eye_point()
	var report := PackedStringArray()
	var at_one_metre := 0.0
	for distance: float in [1.0, 2.0, 5.0, 10.0, 28.0]:
		# the line of the arrow at that distance in front of the eye, against the line of the reticle (x = 0.55 to the right)
		var t := (eye.z - distance - line[0].z) / line[1].z
		var arrow_x := line[0].x + line[1].x * t
		var offset := arrow_x - (origin.x + 0.55) # sideways, camera ray minus arrow line
		report.append("%.0f m: %.2f m" % [distance, offset])
		if distance == 1.0:
			at_one_metre = absf(offset)
		if distance == data.zero_distance:
			check(absf(offset) < 0.03, "no parallax at the sighting distance (%.3f m)" % offset)
	print("PARALLAX (camera 0.55 m to the right of the eye, sights at %.0f m): %s" % [data.zero_distance, ", ".join(report)])
	check(at_one_metre < 0.6, "at one metre the arrow is within %.2f m of the reticle" % at_one_metre)
	_free([unit] as Array[Unit])
	return true


# --- The simulation never reads the camera ---------------------------------------------------------------------

func test_the_simulation_does_not_read_the_camera() -> bool:
	for path: String in ["res://game/units/components/ranged.gd", "res://game/combat/projectile_system.gd", "res://game/units/unit.gd"]:
		var text := FileAccess.get_file_as_string(path)
		check(not text.contains("Camera3D") and not text.contains("get_camera_3d") and not text.contains("UnitCameraRig"), "%s never touches a camera" % path.get_file())
	return true


func test_the_look_stops_at_the_limits_of_the_weapon_while_aiming() -> bool:
	var origin := _origin()
	var player := PlayerController.new()
	player.capture_mouse = false
	var unit := _archer(origin, player)
	var data := _data(unit)
	unit.ranged.is_aiming = true
	Input.action_press("block")
	for wanted: float in [1.5, -1.4]: # 86 and -80 degrees: what the mouse can ask for when walking
		_look_of(player, 0.0, wanted)
		var cmd := player.produce(unit, 1)
		var limit := UnitRanged.clamp_pitch(data, wanted)
		check(absf(cmd.look_pitch - limit) < 0.0001, "the command asks %.2f at most for %.2f (%.4f)" % [limit, wanted, cmd.look_pitch])
		check(absf(player.live_look().y - limit) < 0.0001, "and the live look the camera follows stops there too (%.4f)" % player.live_look().y)
	Input.action_release("block")
	_look_of(player, 0.0, 1.5)
	check(absf(player.produce(unit, 2).look_pitch - 1.5) < 0.0001, "not aiming, the look goes on up to the 85 degrees of walking")
	unit.ranged.is_aiming = false
	_free([unit] as Array[Unit])
	return true


func test_a_ray_the_camera_stopped_giving_is_forgotten() -> bool:
	var origin := _origin()
	var unit := _archer(origin, ScriptedController.new())
	var player := _player_with_camera(unit, 0.55, 0.1, 1.9, 0.0, 0.0)
	_look_of(player, 0.2, -0.1)
	var fresh := player.aimed_look(unit)
	check(fresh != Vector2(0.2, -0.1), "a fresh ray converges the arrow on the reticle")
	for i: int in 10:
		await tree.process_frame
	check_eq(player.aimed_look(unit), Vector2(0.2, -0.1), "ten frames later with no new ray, the raw look is used")
	player.set_aim_ray(unit.ranged.eye_point(), Vector3.FORWARD, 7, 400.0, 0.4)
	check(player.aimed_look(unit) != Vector2(0.2, -0.1), "and a new ray is used again")
	_free([unit] as Array[Unit])
	return true
