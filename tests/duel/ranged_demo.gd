class_name RangedDemo
extends DemoStage
## The bow and the crossbow on mannequins (phase 2b): one script, several scenes (`scenario`).
##   range         the archery range: targets at 10, 30 and 60 m. Interactive (the player) or `autoplay` (a scripted
##                 archer, first person for the first half then third person).
##   crossbow      the same, with the crossbow: the shot and the long reload.
##   shield        an archer shoots a man behind a raised shield: arrows stick in it; then he lowers it and takes them back.
##   duel_player   the player (sword and shield, bow or crossbow: F1 to F3) against an archer or crossbowman AI (F6 / F9).
##   duel_ai       a swordsman AI against an archer AI (spectator camera, or `first_person_view` through the swordsman's eyes).
##   pose          one archer in front of the camera: the hold of the bow, the gesture bag -> nock -> draw -> loose, twice.
##   aim_all       an archer shoots up and down and to both sides (the body follows), in third person over the shoulder.
##   volley        25 archers loose two arrows each at a block of men 55 m away: a 50-arrow volley.
## Film with:
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tests/duel/<scene>.tscn <dir> <frames> 30

@export_enum("range", "crossbow", "shield", "duel_player", "duel_ai", "volley", "pose", "aim_all") var scenario: String = "range"
@export var autoplay: bool = false
## Tick at which an autoplayed range switches from the first to the third person view (0 = no switch, `start_first_person`).
@export var switch_tick: int = 0
@export var start_first_person: bool = false
@export_enum("easy", "normal", "hard") var ai_difficulty: int = 1
@export var archer_crossbow: bool = false
@export var first_person_view: bool = false

const SPAWN: Vector3 = Vector3(0.0, 0.0, 0.0)

var _player: Unit
var _enemy: Unit
var _targets: Array[Unit] = []
var _rig: UnitCameraRig
var _hud: RangedHud
var _controller: PlayerController
var _spawns: Dictionary = {}
var _dead_ticks: Dictionary = {}
var _volley_archers: Array[Unit] = []
var _shield_unit: Unit
var _spectator_angle: float = 0.9


func _ready() -> void:
	super()
	ProjectileSystem.reset()
	match scenario:
		"range", "crossbow":
			_setup_range()
		"shield":
			_setup_shield()
		"duel_player":
			_setup_duel_player()
		"duel_ai":
			_setup_duel_ai()
		"volley":
			_setup_volley()
		"pose":
			_setup_pose()
		"aim_all":
			_setup_aim_all()


# --- Building blocks ---------------------------------------------------------------------------------------

func _tough(health: float = 600.0) -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = health
	return stats


func _archer(at: Vector3, yaw: float, unit_id: int, army: int, controller: UnitController, slot: int = Unit.WeaponSlot.BOW, health: float = 600.0) -> Unit:
	var unit := UnitSpawner.spawn(self, at, yaw, unit_id, army, controller, 0, true, _tough(health))
	unit.equipment.slot = slot
	unit.ranged.reset()
	unit.solid.reset()
	_spawns[unit] = Transform3D(Basis(Vector3.UP, yaw), at)
	return unit


func _dummy(at: Vector3, unit_id: int, army: int = 1, guard: bool = false, health: float = 600.0) -> Unit:
	var dummy := DummyController.new()
	dummy.block = guard
	var unit := UnitSpawner.spawn(self, at, PI, unit_id, army, dummy, 0, true, _tough(health))
	_spawns[unit] = Transform3D(Basis(Vector3.UP, PI), at)
	return unit


func _post(at: Vector3, text: String) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = 96
	label.pixel_size = 0.01
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.outline_size = 24
	label.position = at + Vector3(0.0, 2.6, 0.0)
	add_child(label)
	add_box(at + Vector3(1.0, 0.05, 0.0), Vector3(0.1, 0.1, 0.1), Vector3.ZERO, Color(0.9, 0.8, 0.3))


## The look angles (yaw, pitch to ADD to the sights) that send an arrow of `slot` from `from` to a standing man at `to`.
func _aim(from: Vector3, to: Vector3, slot: int, tension: float = 1.0) -> Vector2:
	var tmp := UnitStats.new()
	var data: RangedWeaponData = (load("res://game/data/ranged/longbow.tres") if slot == Unit.WeaponSlot.BOW else load("res://game/data/ranged/crossbow.tres")) as RangedWeaponData
	var speed := data.speed_at(tension)
	var k := data.projectile.drag_k(ProjectileSystem.rules.air_density)
	var gravity := ProjectileSystem.rules.gravity
	var muzzle := from + Vector3(0.0, tmp.eye_height_stand, 0.0) + Vector3(data.muzzle_offset.x, data.muzzle_offset.y, 0.0)
	var solution := Ballistics.lead_solution(muzzle, to + Vector3(0.0, 1.2, 0.0), Vector3.ZERO, speed, k, gravity, 0.0)
	return Vector2(solution.x, solution.y - Ballistics.zeroing_pitch(speed, data.zero_distance, k, gravity))


func _make_rig(unit: Unit, first_person: bool) -> void:
	_rig = UnitCameraRig.new()
	_rig.target = unit
	add_child(_rig)
	_rig.camera.current = true
	_rig.set_mode(UnitCameraRig.Mode.FIRST_PERSON if first_person else UnitCameraRig.Mode.THIRD_PERSON)
	_hud = RangedHud.new()
	add_child(_hud)
	_hud.bind(unit)


# --- Scenarios ---------------------------------------------------------------------------------------------

func _setup_range() -> void:
	var slot := Unit.WeaponSlot.CROSSBOW if scenario == "crossbow" else Unit.WeaponSlot.BOW
	var distances: Array[float] = [10.0, 30.0, 60.0]
	var lateral: Array[float] = [-3.0, 0.0, 3.0]
	var controller: UnitController
	if autoplay:
		controller = ScriptedController.new()
	else:
		_controller = PlayerController.new()
		controller = _controller
	_player = _archer(SPAWN, 0.0, 1, 0, controller, slot, 2000.0)
	for i: int in distances.size():
		var target := _dummy(Vector3(lateral[i], 0.0, -distances[i]), 100 + i)
		_targets.append(target)
		_post(Vector3(lateral[i] - 1.6, 0.0, -distances[i]), "%d m" % int(distances[i]))
	add_box(Vector3(-9.0, 1.5, -45.0), Vector3(0.6, 3.0, 8.0), Vector3.ZERO, Color(0.45, 0.4, 0.34))
	_post(Vector3(-9.0, 0.0, -41.0), "wall")
	_shield_unit = _dummy(Vector3(5.0, 0.0, -20.0), 110, 1, true)
	_post(Vector3(3.4, 0.0, -20.0), "shield 20 m")
	if autoplay:
		var script := controller as ScriptedController
		var t: int = 40
		var order: Array[int] = []
		if slot == Unit.WeaponSlot.BOW:
			order.append_array([0, 1, 2, 1, 2, 0])
		else:
			order.append_array([1, 1, 2])
		for index: int in order:
			var target: Unit = _targets[index]
			var angles := _aim(SPAWN, target.global_position, slot)
			script.look(t, angles.x, angles.y)
			script.block(t + 1, true)
			if slot == Unit.WeaponSlot.BOW:
				script.attack(t + 14, 112)
				t += 14 + 112 + 70
			else:
				script.attack(t + 14, 1)
				t += 14 + 20 + 250
			script.block(t - 5, false)
		_make_rig(_player, start_first_person)
		_rig.settings.shake_enabled = false
	else:
		_make_rig(_player, false)
	if autoplay and switch_tick > 0:
		_rig_switch_at = switch_tick
	_caption_setup()


var _rig_switch_at: int = -1


func _caption_setup() -> void:
	caption("")


func _setup_shield() -> void:
	var archer_script := ScriptedController.new()
	var guard_script := ScriptedController.new().look(0, PI).block(0, true)
	var archer_pos := SPAWN
	var guard_pos := Vector3(0.0, 0.0, -16.0)
	_enemy = _archer(archer_pos, 0.0, 2, 1, archer_script, Unit.WeaponSlot.BOW, 4000.0)
	_player = UnitSpawner.spawn(self, guard_pos, PI, 1, 0, guard_script, 0, true, _tough(4000.0))
	_shield_unit = _player
	_player.ranged.set_ammo(&"arrow", 10)
	var angles := _aim(archer_pos, guard_pos + Vector3(0.0, 0.0, 0.0), Unit.WeaponSlot.BOW)
	# Aim at the middle of the raised shield, a little below the chest of a standing man.
	var t: int = 30
	for i: int in 6:
		archer_script.look(t, angles.x, angles.y - 0.004)
		archer_script.attack(t + 6, 112)
		t += 6 + 112 + 40
	guard_script.block(t + 20, false)
	guard_script.at(t + 100, {"interact": true})
	look_camera(Vector3(-2.6, 1.7, -13.2), Vector3(0.0, 1.2, -16.0))
	_hud = RangedHud.new()
	add_child(_hud)
	_hud.bind(_player)


func _setup_duel_player() -> void:
	_controller = PlayerController.new()
	_player = UnitSpawner.spawn(self, Vector3(0.0, 0.0, 14.0), 0.0, 1, 0, _controller, 0, true, _tough(300.0))
	_spawns[_player] = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 14.0))
	_enemy = _make_archer_ai(Vector3(0.0, 0.0, -22.0), PI, 2, 1)
	_make_rig(_player, false)
	caption("F1 sword   F2 bow   F3 crossbow   F6 opponent   F9 difficulty")


func _make_archer_ai(at: Vector3, yaw: float, unit_id: int, army: int) -> Unit:
	var ai := RangedAIController.new()
	ai.difficulty = load("res://game/data/ai/ranged_ai_%s.tres" % ["easy", "normal", "hard"][ai_difficulty]) as RangedAIDifficulty
	ai.rng_seed = 900 + unit_id
	ai.ranged_slot = Unit.WeaponSlot.CROSSBOW if archer_crossbow else Unit.WeaponSlot.BOW
	return _archer(at, yaw, unit_id, army, ai, ai.ranged_slot, 300.0)


func _setup_duel_ai() -> void:
	var duel_ai := DuelAIController.new()
	duel_ai.difficulty = load("res://game/data/ai/duel_ai_%s.tres" % ["easy", "normal", "hard"][ai_difficulty]) as DuelAIDifficulty
	duel_ai.rng_seed = 31
	_player = UnitSpawner.spawn(self, Vector3(0.0, 0.0, 24.0), 0.0, 1, 0, duel_ai, 0, true, _tough(300.0))
	_spawns[_player] = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 24.0))
	_enemy = _make_archer_ai(Vector3(0.0, 0.0, -22.0), PI, 2, 1)
	if first_person_view:
		_make_rig(_player, true)
	else:
		camera.fov = 52.0


func _setup_volley() -> void:
	var slot := Unit.WeaponSlot.BOW
	var rows: int = 5
	var columns: int = 5
	var block_centre := Vector3(0.0, 0.0, -55.0)
	for i: int in 25:
		var column := i % columns
		var row := i / columns
		var from := Vector3(-4.0 + 2.0 * column, 0.0, 2.0 * row)
		var to := block_centre + Vector3((column - 2) * 1.8, 0.0, (row - 2) * 1.5)
		var angles := _aim(from, to, slot)
		var script := ScriptedController.new().look(0, angles.x + 0.003 * (column - 2), angles.y)
		script.block(1, true)
		script.attack(60 + (i % 5) * 3, 112)
		script.attack(300 + (i % 4) * 4, 112)
		var unit := _archer(from, 0.0, 10 + i, 0, script, slot, 600.0)
		_volley_archers.append(unit)
	for row: int in 5:
		for column: int in 5:
			_targets.append(_dummy(block_centre + Vector3((column - 2) * 1.8, 0.0, (row - 2) * 1.5), 100 + row * 5 + column, 1, false, 4000.0))
	look_camera(Vector3(14.0, 6.0, 12.0), Vector3(0.0, 5.0, -20.0))


# --- Per tick ----------------------------------------------------------------------------------------------

func _physics_process(delta: float) -> void:
	super(delta)
	if _rig != null and _rig_switch_at > 0 and tick() == _rig_switch_at:
		_rig.set_mode(UnitCameraRig.Mode.THIRD_PERSON)
	match scenario:
		"duel_ai":
			_follow_spectator()
			_respawn_if_dead()
		"duel_player":
			_respawn_if_dead()
			if _enemy != null and _player != null:
				var ai := _enemy.controller as RangedAIController
				caption("%s   you %d   %s %d" % ["", int(_player.health_value), ai.debug_text() if ai != null else "swordsman", int(_enemy.health_value)])
		"shield":
			if _shield_unit != null:
				caption("quiver %d   stuck in the shield %d" % [_shield_unit.ranged.ammo_count(&"arrow"), _stuck_in(_shield_unit)])
		"volley":
			_follow_volley()
		"pose":
			_follow_pose()
		"aim_all":
			_follow_aim_all()
		"range", "crossbow":
			_respawn_targets()
			if _player != null and autoplay:
				caption("%s   %s" % ["FIRST PERSON" if _rig.mode == UnitCameraRig.Mode.FIRST_PERSON else "THIRD PERSON", _hud.status_text().replace("\n", " - ")])


func _stuck_in(unit: Unit) -> int:
	var count := 0
	for item: ProjectileSystem.Stuck in ProjectileSystem.stuck:
		if item.host_unit == unit:
			count += 1
	return count


func _respawn_if_dead() -> void:
	for unit: Unit in [_player, _enemy]:
		if unit == null or not unit.is_dead:
			continue
		_dead_ticks[unit] = int(_dead_ticks.get(unit, 0)) + 1
		if int(_dead_ticks[unit]) >= 150:
			_dead_ticks[unit] = 0
			unit.respawn(_spawns[unit])


func _respawn_targets() -> void:
	for unit: Unit in _targets:
		if unit.is_dead:
			_dead_ticks[unit] = int(_dead_ticks.get(unit, 0)) + 1
			if int(_dead_ticks[unit]) >= 150:
				_dead_ticks[unit] = 0
				unit.respawn(_spawns[unit])


func _follow_spectator() -> void:
	if first_person_view or _player == null or _enemy == null:
		return
	_spectator_angle += 0.0025
	var a := _player.global_position
	var b := _enemy.global_position
	var middle := (a + b) * 0.5 + Vector3(0.0, 1.5, 0.0)
	var line := b - a
	line.y = 0.0
	var side := Vector3(-line.z, 0.0, line.x).normalized()
	var distance := clampf(line.length() * 0.55 + 4.0, 6.0, 40.0)
	camera.global_position = middle + side.rotated(Vector3.UP, sin(_spectator_angle) * 0.6) * distance + Vector3(0.0, 3.0 + distance * 0.12, 0.0)
	camera.look_at(middle, Vector3.UP)


func _follow_volley() -> void:
	var t := tick()
	if t < 60:
		look_camera(Vector3(9.0, 4.0, 14.0), Vector3(0.0, 2.0, -10.0))
	elif t < 220:
		# From the side, wide: the whole flight and its arcs are in the picture.
		look_camera(Vector3(30.0, 9.0, -26.0), Vector3(0.0, 7.0, -27.0))
	else:
		# The block that took the volley, close, with the arrows stuck in it.
		look_camera(Vector3(9.0, 3.0, -41.0), Vector3(0.0, 1.2, -55.0))


func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	match scenario:
		"duel_player":
			if _controller != null:
				if key.keycode == KEY_F1:
					_controller.request_weapon(Unit.WeaponSlot.SWORD)
				elif key.keycode == KEY_F2:
					_controller.request_weapon(Unit.WeaponSlot.BOW)
				elif key.keycode == KEY_F3:
					_controller.request_weapon(Unit.WeaponSlot.CROSSBOW)
			if key.keycode == KEY_F6:
				archer_crossbow = not archer_crossbow
				_swap_opponent(false)
			elif key.keycode == KEY_F9:
				ai_difficulty = (ai_difficulty + 1) % 3
				_swap_opponent(false)
				print("AI difficulty: ", ["easy", "normal", "hard"][ai_difficulty])
			elif key.keycode == KEY_F7:
				_swap_opponent(true)
		"range", "crossbow":
			if _controller != null:
				if key.keycode == KEY_F1:
					_controller.request_weapon(Unit.WeaponSlot.SWORD)
				elif key.keycode == KEY_F2:
					_controller.request_weapon(Unit.WeaponSlot.BOW)
				elif key.keycode == KEY_F3:
					_controller.request_weapon(Unit.WeaponSlot.CROSSBOW)
			if key.keycode == KEY_F5 and _player != null:
				_player.ranged.set_ammo(&"arrow", 30)
				_player.ranged.set_ammo(&"bolt", 24)
				ProjectileSystem.reset()


## F6 / F9: another archer (weapon or difficulty); F7: the swordsman AI instead.
func _swap_opponent(swordsman: bool) -> void:
	var at := _enemy.global_position
	_enemy.queue_free()
	if swordsman:
		var duel_ai := DuelAIController.new()
		duel_ai.difficulty = load("res://game/data/ai/duel_ai_%s.tres" % ["easy", "normal", "hard"][ai_difficulty]) as DuelAIDifficulty
		_enemy = UnitSpawner.spawn(self, at, PI, 2, 1, duel_ai, 0, true, _tough(300.0))
		_spawns[_enemy] = Transform3D(Basis(Vector3.UP, PI), at)
	else:
		_enemy = _make_archer_ai(at, PI, 2, 1)


# --- Pose and aim demos ------------------------------------------------------------------------------------

var _pose_unit: Unit


func _setup_pose() -> void:
	var script := ScriptedController.new().look(0, 0.0, 0.0)
	# Two arrows, the string bare at the start: the hand goes to the bag, nocks, draws, holds, looses.
	script.attack(20, 270).attack(420, 262)
	_pose_unit = _archer(SPAWN, 0.0, 1, 0, script, Unit.WeaponSlot.BOW, 2000.0)
	_pose_unit.ranged.set_nocked(false)
	_dummy(Vector3(0.0, 0.0, -30.0), 100)
	look_camera(Vector3(2.4, 1.4, 0.4), Vector3(0.0, 1.25, -0.3))
	_hud = RangedHud.new()
	add_child(_hud)
	_hud.bind(_pose_unit)
	_hud.force_reticle = false


func _follow_pose() -> void:
	var t := tick()
	var ranged := _pose_unit.ranged
	caption("%s   nock %d%%   tension %d%%" % [UnitRanged.State.keys()[ranged.state], roundi(ranged.nock_progress() * 100.0), roundi(ranged.tension * 100.0)])
	if t < 330:
		look_camera(Vector3(2.4, 1.4, 0.2), Vector3(0.0, 1.25, -0.4)) # from its right: the string hand and the bag
	elif t < 560:
		look_camera(Vector3(-2.2, 1.5, -0.6), Vector3(0.0, 1.3, -0.5)) # from its left: the bow hand, the arrow on the rest
	else:
		look_camera(Vector3(0.9, 1.7, 1.9), Vector3(0.0, 1.3, -0.4)) # from behind, as in third person


func _setup_aim_all() -> void:
	var script := ScriptedController.new()
	var pitches: Array[float] = [0.0, 0.7, 1.15, -0.5, -0.95, 0.0]
	var yaws: Array[float] = [0.0, 0.0, -0.5, 0.6, 0.0, 0.0]
	var t := 20
	script.attack(t, 5000)
	for i: int in pitches.size():
		script.look(t, yaws[i], pitches[i])
		t += 150
	script.attack(t + 100, 1)
	_player = _archer(SPAWN, 0.0, 1, 0, script, Unit.WeaponSlot.BOW, 2000.0)
	_player.ranged.set_nocked(true)
	_make_rig(_player, false)
	_rig.settings.shake_enabled = false


func _follow_aim_all() -> void:
	caption("pitch %d deg   yaw %d deg" % [roundi(rad_to_deg(_player.look_pitch)), roundi(rad_to_deg(_player.look_yaw))])
