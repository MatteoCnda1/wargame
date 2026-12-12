extends Node3D
## Runs a FakeUnit through every state UnitVisual draws: locomotion in all directions,
## sprint, crouch, jump, three light attacks, heavy attack, block, dodges, hits, stun, death.
##
## Film it:   tools/render_offscreen.sh capture res://tests/visual/unit_visual_showcase.tscn <dir> <frames> 30
## Stills:    tools/render_offscreen.sh run res://tests/visual/unit_visual_showcase.tscn 100000 --fixed-fps 60 -- --shots <dir>
##            (--fixed-fps 60 gives one physics tick per rendered frame: no duplicated or skipped stills)
##            (one PNG per step, taken at 60 % of the step; optional --only a,b to filter by label prefix,
##             --cam front|side|back|close|fps to change the view; default is a 3/4 view)
## `--burst N` takes a still every N physics ticks instead (a sequence of the filtered steps).
## `--only a,b` keeps only the steps whose label starts with a or b (short runs).
## `--tune "name=Vector3(0,0,-90);other=1.5"` overrides fields of the UnitVisualTuning.

const VISUAL_SCENE: PackedScene = preload("res://game/units/visual/unit_visual.tscn")
const CHECKER: Shader = preload("res://tests/visual/checker.gdshader")

var _unit: FakeUnit
var _visual: UnitVisual
var _camera: Camera3D
var _caption: Label
var _shots_dir: String = ""
var _only: PackedStringArray = []
var _cam_mode: String = "front"
var _tune: String = ""
var _burst: int = 0
var _burst_tick: int = 0
var _step_label: String = ""
var _step_duration: float = 0.0
var _step_clock: float = 0.0
var _shot_taken: bool = true
var _shot_counter: int = 0
var _frame_after_end: int = 0
var _warmup: int = 0
var _camera_snapped: bool = false


func _ready() -> void:
	var args: PackedStringArray = OS.get_cmdline_user_args()
	var i: int = 0
	while i < args.size():
		match args[i]:
			"--shots": _shots_dir = args[i + 1]
			"--only": _only = args[i + 1].split(",")
			"--cam": _cam_mode = args[i + 1]
			"--tune": _tune = args[i + 1]
			"--burst": _burst = int(args[i + 1])
		i += 2
	_build_world()
	_unit = FakeUnit.new()
	_unit.stats = FakeStats.new()
	_unit.equipment = FakeEquipment.new()
	add_child(_unit)
	_visual = VISUAL_SCENE.instantiate()
	_visual.name = "Visual" # FakeUnit.simulate_tick() advances the pose of its child `Visual`
	if _tune != "":
		var tuning: UnitVisualTuning = _visual.tuning.duplicate()
		for pair: String in _tune.split(";"):
			var kv: PackedStringArray = pair.split("=", true, 1)
			tuning.set(kv[0], str_to_var(kv[1]))
		_visual.tuning = tuning
	_unit.add_child(_visual)
	_visual.bind_unit(_unit)
	if _cam_mode == "fps":
		_visual.set_first_person(true)
	_unit.step_started.connect(_on_step_started)
	_unit.script_finished.connect(_on_finished)
	# A few frames of warm-up (the viewport is black at first), then the script starts.
	_warmup = 12


func _build_world() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color(0.62, 0.7, 0.8)
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(0.75, 0.75, 0.8)
	env.environment.ambient_light_energy = 0.7
	add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-50, -30, 0)
	sun.shadow_enabled = true
	add_child(sun)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(400, 2, 400)
	shape.shape = box
	shape.position = Vector3(0, -1, 0)
	floor_body.add_child(shape)
	var mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(200, 200)
	mesh.mesh = plane
	var material := ShaderMaterial.new()
	material.shader = CHECKER
	mesh.material_override = material
	floor_body.add_child(mesh)
	add_child(floor_body)
	_camera = Camera3D.new()
	_camera.fov = 45.0
	add_child(_camera)
	var layer := CanvasLayer.new()
	_caption = Label.new()
	_caption.position = Vector2(24, 18)
	_caption.add_theme_font_size_override("font_size", 28)
	_caption.add_theme_color_override("font_color", Color.BLACK)
	layer.add_child(_caption)
	add_child(layer)


func _steps() -> Array[Dictionary]:
	var S := FakeUnit.CombatState
	var steps: Array[Dictionary] = []
	steps.append({"label": "idle", "duration": 1.2})
	# Locomotion: 8 directions at walk speed, then run speed. Forward is +y of `move`.
	var directions: Array = [["forward", Vector2(0, 1)], ["forward-right", Vector2(1, 1)], ["right", Vector2(1, 0)],
		["back-right", Vector2(1, -1)], ["back", Vector2(0, -1)], ["back-left", Vector2(-1, -1)],
		["left", Vector2(-1, 0)], ["forward-left", Vector2(-1, 1)]]
	for entry: Array in directions:
		steps.append({"label": "walk %s" % entry[0], "duration": 1.4, "move": (entry[1] as Vector2).normalized() * 1.5})
	for entry: Array in directions:
		steps.append({"label": "run %s" % entry[0], "duration": 1.4, "move": (entry[1] as Vector2).normalized() * 3.8})
	steps.append({"label": "sprint", "duration": 1.6, "move": Vector2(0, 5.2), "sprint": true})
	steps.append({"label": "crouch idle", "duration": 1.2, "crouch": true})
	steps.append({"label": "crouch walk", "duration": 1.6, "crouch": true, "move": Vector2(0, 0.85)})
	steps.append({"label": "idle", "duration": 0.6})
	steps.append({"label": "jump start", "duration": 0.35, "jump": true, "move": Vector2(0, 2.0)})
	steps.append({"label": "jump fall", "duration": 0.5, "move": Vector2(0, 2.0)})
	steps.append({"label": "jump land", "duration": 0.5, "land": true})
	# Light combo with the arming sword timings: windup [10, 10, 14], active [6, 6, 7], recovery [16, 16, 34] ticks.
	var windups: Array[float] = [10.0, 10.0, 14.0]
	var actives: Array[float] = [6.0, 6.0, 7.0]
	var recoveries: Array[float] = [16.0, 16.0, 34.0]
	for combo in 3:
		steps.append({"label": "light %d windup" % (combo + 1), "duration": windups[combo] / 60.0, "state": S.WINDUP, "kind": 0, "combo": combo})
		steps.append({"label": "light %d active" % (combo + 1), "duration": actives[combo] / 60.0, "state": S.ACTIVE, "kind": 0, "combo": combo})
		steps.append({"label": "light %d recovery" % (combo + 1), "duration": recoveries[combo] / 60.0, "state": S.RECOVERY, "kind": 0, "combo": combo})
	steps.append({"label": "idle", "duration": 0.5})
	# Heavy: starts as a light windup (held), then upgraded: 24 ticks of charge, hold, 9 active, 40 recovery.
	steps.append({"label": "heavy windup light", "duration": 0.3, "state": S.WINDUP, "kind": 0, "combo": 0, "hold_progress": 1.0})
	steps.append({"label": "heavy charge", "duration": 24.0 / 60.0, "state": S.WINDUP, "kind": 1, "upgrade": true})
	steps.append({"label": "heavy hold", "duration": 0.5, "state": S.WINDUP, "kind": 1, "hold_progress": 1.0})
	steps.append({"label": "heavy active", "duration": 9.0 / 60.0, "state": S.ACTIVE, "kind": 1})
	steps.append({"label": "heavy recovery", "duration": 40.0 / 60.0, "state": S.RECOVERY, "kind": 1})
	steps.append({"label": "idle", "duration": 0.4})
	# Block: 6 ticks to raise, hold, impact (8 ticks), hold.
	steps.append({"label": "block raise", "duration": 6.0 / 60.0, "state": S.BLOCKING})
	steps.append({"label": "block hold", "duration": 1.0, "state": S.BLOCKING, "hold_progress": 1.0})
	steps.append({"label": "block impact", "duration": 8.0 / 60.0, "state": S.BLOCK_IMPACT, "block_hit": true})
	steps.append({"label": "block hold", "duration": 0.6, "state": S.BLOCKING, "hold_progress": 1.0})
	steps.append({"label": "idle", "duration": 0.4})
	# Dodges last 20 ticks. Vector2 is (right, forward) with forward = +y.
	var dodges: Array = [["forward", Vector2(0, 1), Vector2(0, 8.0)], ["back", Vector2(0, -1), Vector2(0, -8.0)],
		["left", Vector2(-1, 0), Vector2(-8.0, 0)], ["right", Vector2(1, 0), Vector2(8.0, 0)]]
	for entry: Array in dodges:
		steps.append({"label": "dodge %s" % entry[0], "duration": 20.0 / 60.0, "state": S.DODGING, "dodge": entry[1], "move": entry[2]})
		steps.append({"label": "idle", "duration": 0.5})
	var hits: Array = [["front", Vector3(0, 0, 1)], ["back", Vector3(0, 0, -1)], ["left", Vector3(1, 0, 0)], ["right", Vector3(-1, 0, 0)]]
	for entry: Array in hits:
		steps.append({"label": "hit %s" % entry[0], "duration": 0.7, "hit_from": entry[1]})
	steps.append({"label": "stunned", "duration": 0.8, "state": S.STAGGERED})
	steps.append({"label": "idle", "duration": 0.4})
	steps.append({"label": "death", "duration": 3.0, "die": true, "die_direction": Vector3(0.4, 0.2, -1.0)})
	steps.append({"label": "ragdoll rest", "duration": 2.0, "state": S.DEAD, "hold_progress": 1.0})
	return steps


func _filtered(steps: Array[Dictionary]) -> Array[Dictionary]:
	if _only.is_empty():
		return steps
	var kept: Array[Dictionary] = []
	for step: Dictionary in steps:
		for prefix: String in _only:
			if String(step["label"]).begins_with(prefix):
				kept.append(step)
				break
	return kept


func _on_step_started(label: String) -> void:
	_step_label = label
	_step_clock = 0.0
	var step: Dictionary = _unit._step
	_step_duration = float(step.get("duration", 1.0))
	_shot_taken = false
	_caption.text = label


func _on_finished() -> void:
	get_tree().quit()


func _physics_process(delta: float) -> void:
	if _warmup > 0:
		_warmup -= 1
		if _warmup == 0:
			_unit.play(_filtered(_steps()))
		return
	_step_clock += delta
	_burst_tick += 1
	if _shots_dir != "" and _burst > 0 and _burst_tick % _burst == 0:
		_take_shot()
	if _shots_dir != "" and _burst == 0 and not _shot_taken and _step_clock >= _step_duration * 0.6:
		_shot_taken = true
		_take_shot()


func _take_shot() -> void:
	DirAccess.make_dir_recursive_absolute(_shots_dir)
	var image: Image = get_viewport().get_texture().get_image()
	image.save_png("%s/%03d_%s.png" % [_shots_dir, _shot_counter, _step_label.replace(" ", "_")])
	_shot_counter += 1


func _process(delta: float) -> void:
	if _unit == null:
		return
	var target: Vector3 = _unit.global_position + Vector3(0, 1.0, 0)
	var offset: Vector3
	match _cam_mode:
		"fps":
			# First person: the camera sits on the `head` socket (eyes), looking along the unit's yaw.
			var eyes: Node3D = _visual.get_socket(&"head")
			_camera.fov = 80.0
			_camera.global_position = eyes.global_position
			_camera.global_basis = Basis(Vector3.UP, _unit.look_yaw)
			return
		"close":
			target = _unit.global_position + Vector3(0, 1.2, 0)
			offset = Vector3(1.4, 0.2, -2.0)
		"side": offset = Vector3(4.2, 0.6, 0.0)
		"front": offset = Vector3(0.4, 0.5, -4.4)
		"back": offset = Vector3(1.2, 1.0, 4.0)
		_: offset = Vector3(2.4, 0.9, -3.6)
	var wanted: Vector3 = target + offset
	if not _camera_snapped:
		_camera_snapped = true
		_camera.global_position = wanted
	_camera.global_position = _camera.global_position.lerp(wanted, clampf(delta * 6.0, 0.0, 1.0))
	_camera.look_at(target)
