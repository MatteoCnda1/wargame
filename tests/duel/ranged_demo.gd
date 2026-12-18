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
##   fist          close-ups of the bow hand on the handle, from the side and from the front: at rest, at half and full draw,
##                 aiming high and aiming low (the camera follows the bow, caption: state, tension, elevation).
##   elbow         (views `hand_side`, `hand_front`, `hand_front_left`: close-ups of the string hand along the whole gesture, from the right, from
##                 the front and from the front left) the string arm: three draws (level, +40 and -30 degrees), seen from the side, from above, from behind or over
##                 the shoulder with the aim button held, from the front or three quarters from behind (`elbow_view`); caption: state, tension, elevation.
##   blocked       the player's archer aims over the shoulder at a man 24 m away: the reticle is the kit's see-through plus; a pillar stands up beside the bow (the camera
##                 sees past its edge, the arrow cannot pass): the reticle becomes the kit's barred circle; the pillar goes down again; then the same on the grass 11 m ahead (caption: what the reticle says).
##   aim_all       an archer shoots up and down and to both sides (the body follows), in third person over the shoulder.
##   volley        25 archers loose two arrows each at a block of men 55 m away: a 50-arrow volley (dotted trails).
##   trajectories  twelve archers side by side loose once each (bow at 50, 75 and 100 % tension, crossbow; three elevations),
##                 filmed from the side with an orthographic camera: the dots trace the arcs, posts mark 10, 30, 60, 100 and 200 m.
## Film with:
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tests/duel/<scene>.tscn <dir> <frames> 30

@export_enum("range", "crossbow", "shield", "duel_player", "duel_ai", "volley", "pose", "aim_all", "trajectories", "fist", "elbow", "blocked") var scenario: String = "range"
## The shot of the scenario `elbow`: the camera at the side of the archer (his right), above him, behind him, or over his shoulder
## (aim button held); `gesture` and `gesture_first`: the whole gesture (the arrow taken from the bag, nocked, drawn, held, loosed) seen
## three quarters from the front in the third person, or through his eyes.
@export_enum("side", "top", "back", "shoulder", "gesture", "gesture_first", "front", "back3q", "hand_side", "hand_front", "hand_front_left") var elbow_view: String = "side"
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
var _pose_rig: UnitCameraRig
var _tracers: MultiMeshInstance3D
var _tracer_count: int = 0
var _tracer_colors: Dictionary = {}
var _tracer_every: int = 2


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
		"trajectories":
			_setup_trajectories()
		"fist":
			_setup_fist()
		"elbow":
			_setup_elbow()
		"blocked":
			_setup_blocked()


# --- Building blocks ---------------------------------------------------------------------------------------

func _tough(health: float = 600.0) -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = health
	return stats


func _archer(at: Vector3, yaw: float, unit_id: int, army: int, controller: UnitController, slot: int = Unit.WeaponSlot.BOW, health: float = 600.0) -> Unit:
	var unit := UnitSpawner.spawn(self, at, yaw, unit_id, army, controller, 0, true, _tough(health))
	unit.equipment.slot = slot
	unit.ranged.reset()
	unit.ranged.set_nocked(true) # the first arrow is already on the string; the next ones come from the bag (nocking, 90 ticks)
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
		var first_shot := true
		for index: int in order:
			var target: Unit = _targets[index]
			var angles := _aim(SPAWN, target.global_position, slot)
			script.look(t, angles.x, angles.y)
			script.block(t + 1, true)
			if slot == Unit.WeaponSlot.BOW:
				# After a shot the hand goes to the bag first (nocking, 90 ticks), then draws (96 ticks), then holds a little.
				var hold: int = 112 if first_shot else 202
				first_shot = false
				script.attack(t + 14, hold)
				t += 14 + hold + 70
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
	for i: int in 4:
		var hold: int = 112 if i == 0 else 202 # after the first, the hand takes the next arrow from the bag first
		archer_script.look(t, angles.x, angles.y - 0.004)
		archer_script.attack(t + 6, hold)
		t += 6 + hold + 40
	# Three arrows are in the raised shield when the bearer turns his back on the archer, walks away (they follow the
	# shield), then takes the bow: the shield goes on his back, the fourth arrow (loosed at ~t 890) strikes it there.
	for step: int in 6:
		guard_script.look(650 + step * 12, PI - PI * float(step + 1) / 6.0)
	guard_script.move(740, Vector2(0.0, 1.0))
	guard_script.stop(800)
	guard_script.block(820, false)
	guard_script.at(830, {"select_weapon": Unit.WeaponSlot.BOW})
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
		script.attack(200 + (i % 4) * 4, 202) # bag, nock, draw, hold
		var unit := _archer(from, 0.0, 10 + i, 0, script, slot, 600.0)
		_volley_archers.append(unit)
	for row: int in 5:
		for column: int in 5:
			_targets.append(_dummy(block_centre + Vector3((column - 2) * 1.8, 0.0, (row - 2) * 1.5), 100 + row * 5 + column, 1, false, 4000.0))
	_setup_tracers(6000, 0.22)
	_tracer_every = 3
	for unit: Unit in _volley_archers:
		_tracer_colors[unit.unit_id] = Color(1.0, 0.85, 0.2)
	look_camera(Vector3(14.0, 6.0, 12.0), Vector3(0.0, 5.0, -20.0))


func _setup_tracers(capacity: int, dot: float) -> void:
	var mesh := SphereMesh.new()
	mesh.radius = dot
	mesh.height = dot * 2.0
	mesh.radial_segments = 6
	mesh.rings = 3
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.vertex_color_use_as_albedo = true
	mesh.material = material
	var multi := MultiMesh.new()
	multi.transform_format = MultiMesh.TRANSFORM_3D
	multi.use_colors = true
	multi.mesh = mesh
	multi.instance_count = capacity
	multi.visible_instance_count = 0
	_tracers = MultiMeshInstance3D.new()
	_tracers.multimesh = multi
	_tracers.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_tracers)
	_tracer_count = 0


## One dot per flying projectile, every `_tracer_every` ticks: the arcs stay on screen. Colour by owner (default: white).
func _trace_flying() -> void:
	if _tracers == null or tick() % _tracer_every != 0:
		return
	var multi := _tracers.multimesh
	for shot: ProjectileSystem.Shot in ProjectileSystem.flying:
		if _tracer_count >= multi.instance_count:
			return
		multi.set_instance_transform(_tracer_count, Transform3D(Basis.IDENTITY, shot.position))
		multi.set_instance_color(_tracer_count, _tracer_colors.get(shot.owner_unit_id, Color.WHITE))
		_tracer_count += 1
	multi.visible_instance_count = _tracer_count


func _setup_trajectories() -> void:
	# Four weapons, three elevations each, one arrow per archer, all loosed at the same tick.
	var weapons: Array[Dictionary] = [
		{"slot": Unit.WeaponSlot.BOW, "hold": 48, "color": Color(0.1, 1.0, 0.2), "name": "bow 50 %"},
		{"slot": Unit.WeaponSlot.BOW, "hold": 72, "color": Color(1.0, 0.95, 0.0), "name": "bow 75 %"},
		{"slot": Unit.WeaponSlot.BOW, "hold": 100, "color": Color(1.0, 0.0, 0.0), "name": "bow 100 %"},
		{"slot": Unit.WeaponSlot.CROSSBOW, "hold": 1, "color": Color(0.1, 0.95, 1.0), "name": "crossbow"},
	]
	var id := 1
	var column := 0
	for weapon: Dictionary in weapons:
		var crossbow: bool = int(weapon["slot"]) == Unit.WeaponSlot.CROSSBOW
		var pitches: Array[float] = []
		pitches.append_array([0.0, 0.15, 0.4] if crossbow else [0.0, 0.3, 0.7])
		for pitch: float in pitches:
			var script := ScriptedController.new().look(0, 0.0, pitch)
			script.block(1, true)
			script.attack(20, int(weapon["hold"]))
			var unit := _archer(Vector3(-7.0 + 1.3 * column, 0.0, 0.0), 0.0, id, 0, script, int(weapon["slot"]), 2000.0)
			_tracer_colors[id] = weapon["color"]
			id += 1
			column += 1
	_setup_tracers(8000, 0.5)
	_tracer_every = 2
	# The posts, behind the archers' line (the camera looks along -x from the +x side).
	for distance: int in [10, 30, 60, 100, 200]:
		var label := Label3D.new()
		label.text = "%d m" % distance
		label.font_size = 96
		label.pixel_size = 0.07
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		label.outline_size = 24
		label.modulate = Color(1.0, 1.0, 1.0)
		label.no_depth_test = true
		label.position = Vector3(-12.0, 18.0, -float(distance))
		add_child(label)
		add_box(Vector3(-12.0, 6.0, -float(distance)), Vector3(0.5, 12.0, 0.5), Vector3.ZERO, Color(0.95, 0.85, 0.3))
	# A height scale on the archers' line: a mast with a tick every 10 m.
	for height: int in range(10, 70, 10):
		add_box(Vector3(-12.0, float(height), 0.5), Vector3(0.5, 0.25, 3.0), Vector3.ZERO, Color(0.9, 0.9, 0.95))
		var tag := Label3D.new()
		tag.text = "%d m" % height
		tag.font_size = 96
		tag.pixel_size = 0.05
		tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		tag.outline_size = 20
		tag.position = Vector3(-12.0, float(height), 3.0)
		add_child(tag)
	# A dark background and a slab for the ground: seen edge-on, the sky of the stage would hide where the ground is.
	for child: Node in get_children():
		var world := child as WorldEnvironment
		if world != null:
			world.environment.background_mode = Environment.BG_COLOR
			world.environment.background_color = Color(0.1, 0.13, 0.2)
	add_box(Vector3(0.0, -1.02, -110.0), Vector3(60.0, 2.0, 360.0), Vector3.ZERO, Color(0.28, 0.4, 0.2))
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.keep_aspect = Camera3D.KEEP_HEIGHT
	camera.size = 130.0
	camera.far = 600.0
	look_camera(Vector3(120.0, 45.0, -105.0), Vector3(0.0, 45.0, -105.0))
	caption("green: bow 50 %   yellow: bow 75 %   red: bow 100 %   cyan: crossbow   (three elevations each)")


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
				var at := _shield_unit.global_position
				look_camera(at + Vector3(-2.6, 0.6, 2.8), at + Vector3(0.0, 1.2, 0.0))
				var where := "on the arm" if not _shield_unit.solid.slung else "on the back"
				caption("shield %s, %s   arrows stuck in it: %d" % ["raised" if _shield_unit.combat.is_blocking() else "down", where, _stuck_in(_shield_unit)])
		"volley":
			_follow_volley()
			if tick() < 560:
				_trace_flying()
			elif _tracers != null:
				_tracers.visible = false # no dots in the close view of the block: the arrows stuck in it are what counts
		"trajectories":
			_trace_flying()
		"fist":
			_follow_fist()
		"elbow":
			_follow_elbow()
		"blocked":
			_follow_blocked()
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
	# Two volleys: the first loosed at tick ~175 (the arrows are already nocked), the second at ~410 (bag, nock, draw).
	var t := tick()
	if t < 150:
		look_camera(Vector3(9.0, 3.2, 8.0), Vector3(0.0, 1.8, -8.0)) # the line of archers drawing
	elif t < 330:
		look_camera(Vector3(34.0, 14.0, -29.0), Vector3(0.0, 2.0, -29.0)) # from the side, wide: the arcs of the first volley
	elif t < 420:
		look_camera(Vector3(9.0, 3.2, 8.0), Vector3(0.0, 1.8, -8.0)) # the archers: the hand goes to the bag, nocks, draws
	elif t < 560:
		look_camera(Vector3(34.0, 14.0, -29.0), Vector3(0.0, 2.0, -29.0)) # the arcs of the second volley
	else:
		look_camera(Vector3(7.0, 2.4, -44.0), Vector3(0.0, 1.2, -55.0)) # the block that took the volley, with the arrows in it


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
	script.attack(20, 270).attack(420, 262).attack(790, 262)
	_pose_unit = _archer(SPAWN, 0.0, 1, 0, script, Unit.WeaponSlot.BOW, 2000.0)
	_pose_unit.ranged.set_nocked(false)
	_dummy(Vector3(0.0, 0.0, -30.0), 100)
	look_camera(Vector3(2.4, 1.4, 0.4), Vector3(0.0, 1.25, -0.3))
	_hud = RangedHud.new()
	add_child(_hud)
	_hud.bind(_pose_unit)
	_hud.force_reticle = false
	# A rig through its eyes for the last arrow (first person); the fixed cameras film the first two.
	_pose_rig = UnitCameraRig.new()
	_pose_rig.target = _pose_unit
	add_child(_pose_rig)
	_pose_rig.settings.shake_enabled = false
	camera.current = true


func _follow_pose() -> void:
	var t := tick()
	var ranged := _pose_unit.ranged
	var view := "FIRST PERSON" if t >= 740 else "THIRD PERSON"
	caption("%s   %s   nock %d%%   tension %d%%" % [view, UnitRanged.State.keys()[ranged.state], roundi(ranged.nock_progress() * 100.0), roundi(ranged.tension * 100.0)])
	if t == 740:
		_pose_rig.set_mode(UnitCameraRig.Mode.FIRST_PERSON)
		_pose_rig.camera.current = true
	elif t < 330:
		look_camera(Vector3(2.4, 1.4, 0.2), Vector3(0.0, 1.25, -0.4)) # from its right: the string hand and the bag
	elif t < 560:
		look_camera(Vector3(-2.2, 1.5, -0.6), Vector3(0.0, 1.3, -0.5)) # from its left: the bow hand, the arrow on the rest
	elif t < 740:
		look_camera(Vector3(0.9, 1.7, 1.9), Vector3(0.0, 1.3, -0.4)) # from behind, as in third person


func _setup_fist() -> void:
	var script := ScriptedController.new().look(0, 0.0, 0.0).look(250, 0.0, 1.1).look(330, 0.0, -1.0)
	script.attack(70, 350)
	_pose_unit = _archer(SPAWN, 0.0, 1, 0, script, Unit.WeaponSlot.BOW, 2000.0)
	_dummy(Vector3(0.0, 0.0, -30.0), 100)
	camera.fov = 38.0
	_hud = RangedHud.new()
	add_child(_hud)
	_hud.bind(_pose_unit)
	_hud.force_reticle = false


## (from tick, until tick, "side" or "front") : the camera alternates between the left of the bow and its front.
const FIST_SHOTS: Array = [[0, 35, "side"], [35, 70, "front"], [70, 135, "side"], [135, 166, "front"], [166, 215, "side"], [215, 250, "front"],
		[250, 290, "side"], [290, 330, "front"], [330, 370, "side"], [370, 440, "front"]]


func _follow_fist() -> void:
	var t := tick()
	var ranged := _pose_unit.ranged
	var view: RangedView = (_pose_unit.visual as UnitVisual)._ranged_view
	caption("%s   tension %d%%   elevation %d deg" % [UnitRanged.State.keys()[ranged.state], roundi(ranged.tension * 100.0), roundi(rad_to_deg(_pose_unit.look_pitch))])
	if view == null or view.shapes.is_empty() or (view.shapes["limbs"] as Array).is_empty():
		return
	var bow_basis: Basis = view._bow.global_transform.basis
	var grip: Vector3 = (view.shapes["limbs"][0] as Array)[0] + bow_basis * Vector3(0.0, -RangedView.GRIP_BELOW_REST, 0.0)
	var angle := "side"
	for shot: Array in FIST_SHOTS:
		if t >= int(shot[0]) and t < int(shot[1]):
			angle = String(shot[2])
	if angle == "side":
		look_camera(grip + bow_basis * Vector3(-0.62, 0.08, 0.28), grip + bow_basis * Vector3(0.0, 0.0, 0.1))
	else:
		look_camera(grip + bow_basis * Vector3(0.22, 0.1, -0.6), grip + bow_basis * Vector3(0.0, -0.02, 0.1))


const ELBOW_PITCHES: Array[float] = [0.0, 0.6981, -0.5236] # level, +40 and -30 degrees
const ELBOW_SEGMENT := 260


func _setup_elbow() -> void:
	var script := ScriptedController.new()
	for i: int in ELBOW_PITCHES.size():
		var t := 10 + i * ELBOW_SEGMENT
		script.look(t, 0.0, ELBOW_PITCHES[i])
		if elbow_view.begins_with("gesture") or elbow_view.begins_with("hand"):
			script.attack(t + 20, 215) # the nocking (90 ticks), the draw (96 ticks), the hold, the shot
		elif archer_crossbow and elbow_view == "shoulder":
			script.attack(t + 200, 2) # the crossbow stays armed and aimed (the sheets), then the shot at the end of the segment
		else:
			script.attack(t + 20, 110) # 96 ticks of draw, then the hold
	if elbow_view == "shoulder":
		script.block(5, true)
	_pose_unit = _archer(SPAWN, 0.0, 1, 0, script, Unit.WeaponSlot.CROSSBOW if archer_crossbow else Unit.WeaponSlot.BOW, 2000.0)
	_dummy(Vector3(0.0, 0.0, -30.0), 100)
	if elbow_view == "shoulder" or elbow_view == "gesture_first":
		_make_rig(_pose_unit, elbow_view == "gesture_first")
		_rig.settings.shake_enabled = false
		return
	camera.fov = 38.0
	_hud = RangedHud.new()
	add_child(_hud)
	_hud.bind(_pose_unit)
	_hud.force_reticle = false


var _hand_focus: Vector3 = Vector3.INF


func _follow_elbow() -> void:
	var ranged := _pose_unit.ranged
	if tick() > 0 and tick() % ELBOW_SEGMENT == 5:
		# Every draw starts from a ready bow with an arrow on the string (the nocking after a shot takes five seconds).
		ranged.reset()
		ranged.set_nocked(not (elbow_view.begins_with("gesture") or elbow_view.begins_with("hand")))
	caption("%s   tension %d%%   elevation %d deg   %s" % [UnitRanged.State.keys()[ranged.state], roundi(ranged.tension * 100.0), roundi(rad_to_deg(_pose_unit.look_pitch)), elbow_view])
	if elbow_view == "shoulder" or elbow_view == "gesture_first":
		return
	var eye := ranged.eye_point()
	var yaw := Basis(Vector3.UP, _pose_unit.look_yaw)
	var focus := eye + yaw * Vector3(0.12, -0.12, 0.3) # the right shoulder and the elbow behind it
	match elbow_view:
		"side":
			look_camera(focus + yaw * Vector3(2.0, 0.1, 0.0), focus)
		"top":
			look_camera(focus + yaw * Vector3(0.0, 2.4, 0.35), focus)
		"back":
			look_camera(focus + yaw * Vector3(0.45, 0.25, 2.0), focus + yaw * Vector3(0.0, 0.0, -0.6))
		"gesture":
			look_camera(eye + yaw * Vector3(2.3, 0.15, -1.6), eye + yaw * Vector3(0.0, -0.35, 0.1))
		"front":
			look_camera(eye + yaw * Vector3(0.5, 0.1, -2.4), eye + yaw * Vector3(0.0, -0.3, 0.1))
		"back3q":
			look_camera(eye + yaw * Vector3(1.7, 0.35, 1.7), eye + yaw * Vector3(0.0, -0.3, 0.1))
		"hand_side", "hand_front", "hand_front_left":
			# Close-ups of the string hand, which the camera follows (the hand goes from the hip to the bag, to the string and back).
			var skeleton := (_pose_unit.visual as UnitVisual).get_skeleton()
			var hand: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("RightHand")).origin
			_hand_focus = hand if _hand_focus == Vector3.INF else _hand_focus.lerp(hand, 0.25)
			camera.fov = 24.0
			var offset := Vector3(0.62, 0.08, 0.18)
			if elbow_view == "hand_front":
				offset = Vector3(0.18, 0.05, -0.62)
			elif elbow_view == "hand_front_left":
				offset = Vector3(-0.42, 0.1, -0.5)
			look_camera(_hand_focus + yaw * offset, _hand_focus + yaw * Vector3(0.0, 0.0, -0.06))


func _setup_aim_all() -> void:
	var script := ScriptedController.new()
	# From -57 to +75 degrees: the aim button (block) is HELD all along, so the camera is the over-the-shoulder aim one.
	var pitches: Array[float] = [0.0, 0.7, 1.3, -0.5, -1.0, 0.0]
	var yaws: Array[float] = [0.0, 0.0, -0.5, 0.6, 0.0, 0.0]
	var t := 20
	script.block(t, true)
	script.attack(t, 5000)
	for i: int in pitches.size():
		script.look(t, yaws[i], pitches[i])
		t += 150
	script.attack(t + 100, 1)
	script.block(t + 100, false)
	_player = _archer(SPAWN, 0.0, 1, 0, script, Unit.WeaponSlot.BOW, 2000.0)
	_player.ranged.set_nocked(true)
	_make_rig(_player, false)
	_rig.settings.shake_enabled = false


func _follow_aim_all() -> void:
	caption("%s   pitch %d deg   yaw %d deg" % ["AIMING" if _player.ranged.is_aiming else "not aiming", roundi(rad_to_deg(_player.look_pitch)), roundi(rad_to_deg(_player.look_yaw))])


var _pillar: StaticBody3D


## `blocked`: a player controller with its camera, the aim button held by the script (a pressed action, as a player's finger would).
func _setup_blocked() -> void:
	_controller = PlayerController.new()
	_controller.capture_mouse = false
	_player = _archer(SPAWN, 0.0, 1, 0, _controller, Unit.WeaponSlot.BOW, 2000.0)
	_dummy(Vector3(0.6, 0.0, -24.0), 100, 1, false, 2000.0)
	_make_rig(_player, false)
	_rig.settings.shake_enabled = false
	_hud.force_reticle = true
	# A green ground over the pale grid, to see the reticle on grass (a picture only: no collision).
	var grass := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(300.0, 300.0)
	var green := StandardMaterial3D.new()
	green.albedo_color = Color(0.30, 0.50, 0.17)
	plane.material = green
	grass.mesh = plane
	grass.position = Vector3(0.0, 0.02, -60.0)
	add_child(grass)


func _follow_blocked() -> void:
	var t := tick()
	if t == 5:
		Input.action_press("block")
	# Two passes: the reticle on a red enemy 24 m away (0 to 290), then on the grass 11 m ahead (the look goes down at 290).
	if t == 290:
		_controller._pitch = deg_to_rad(-10.0)
	var pillar_up := (t >= 120 and t < 240) or (t >= 410 and t < 530)
	if pillar_up and _pillar == null:
		_pillar = _make_pillar(Vector3(-0.125, 1.5, -2.0), Vector3(0.75, 3.0, 1.0))
	if not pillar_up and _pillar != null:
		_pillar.queue_free()
		_pillar = null
	var says := "barred circle: the arrow is blocked" if _hud != null and _hud.reticle_blocked() else "kit reticle (a plus without a bottom arm): the arrow can go there"
	caption("%s   %s   pillar %s" % [says, "red enemy" if t < 290 else "grass", "up" if _pillar != null else "down"])


## A pillar placed BEFORE it enters the tree: a box that starts at the origin pushes the archer standing there out of its way.
func _make_pillar(centre: Vector3, size: Vector3) -> StaticBody3D:
	var body := StaticBody3D.new()
	body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	shape.shape = box
	body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var box_mesh := BoxMesh.new()
	box_mesh.size = size
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.55, 0.5, 0.42)
	box_mesh.material = material
	mesh.mesh = box_mesh
	body.add_child(mesh)
	body.position = centre
	add_child(body)
	return body
