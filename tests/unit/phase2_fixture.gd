class_name Phase2Fixture
extends RefCounted
## Shared helper of the phase 2 suites: a flat floor, unit spawning, and two ways to advance time.
##  - step(): units are ticked by hand, thousands of ticks in no time (state machine, stamina).
##  - run_ticks(): real physics frames at 60 Hz (movement, full duels).

var tree: SceneTree
var root: Node3D
## Spawn the greybox variant (capsule-and-boxes visual) instead of the mannequin. Suites that check
## the greybox geometry set it; contract tests leave it off and run on the default unit.
var greybox: bool = false
## The mannequin carries the grey disc of the greybox as its shield (no `model_id`): for the suites that test what the grey shield is made of
## (materials of BaseMaterial3D, first person overdraw of the flags of a StandardMaterial3D). The modelled shields have their own tests
## (test_phase2b_weapons_in_hand.gd).
var grey_shield: bool = false


func setup(scene_tree: SceneTree) -> void:
	tree = scene_tree
	root = Node3D.new()
	root.name = "Phase2Fixture"
	tree.root.add_child(root)
	var floor_body := StaticBody3D.new()
	floor_body.collision_layer = 1
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(6000.0, 1.0, 6000.0)
	shape.shape = box
	floor_body.add_child(shape)
	floor_body.position = Vector3(0.0, -0.5, 0.0)
	root.add_child(floor_body)
	await tree.physics_frame
	await tree.physics_frame


func teardown() -> void:
	root.queue_free()
	await tree.process_frame


## `manual` units are ticked by step(); others tick themselves in the physics loop.
func spawn(position: Vector3, yaw: float, unit_id: int, controller: UnitController = null,
		army_id: int = 0, stats: UnitStats = null, manual: bool = true) -> Unit:
	var scene: PackedScene = UnitSpawner.GREYBOX_SCENE if greybox else UnitSpawner.UNIT_SCENE
	if grey_shield and not greybox and (stats == null or stats.shield == null):
		stats = stats if stats != null else (load("res://game/data/units/infantry_stats.tres") as UnitStats).duplicate() as UnitStats
		stats.shield = grey_shield_data()
	return UnitSpawner.spawn(root, position, yaw, unit_id, army_id, controller, 0, not manual, stats, scene)


## Ticks every unit by hand `count` times, in list order. After each round the hits found by the
## weapon traces are resolved (CombatResolver.end_tick) and the hitbox transforms are published to
## the physics server, exactly what the engine does at the end of a physics frame.
func step(units: Array[Unit], count: int = 1) -> void:
	for i: int in count:
		for unit: Unit in units:
			unit.simulate_tick()
		CombatResolver.end_tick()
		for unit: Unit in units:
			unit.hitboxes.flush_transforms()


func run_ticks(count: int) -> void:
	for i: int in count:
		await tree.physics_frame


## Records the state after each of `count` manual ticks of one unit, as [state, ...].
func record_states(units: Array[Unit], unit: Unit, count: int) -> Array[int]:
	var states: Array[int] = []
	for i: int in count:
		step(units, 1)
		states.append(unit.combat_state)
	return states


## Run-length encoding of a state list: [[state, length], ...].
static func runs(states: Array[int]) -> Array:
	var out: Array = []
	for state: int in states:
		if not out.is_empty() and out[-1][0] == state:
			out[-1][1] += 1
		else:
			out.append([state, 1])
	return out


## The round shield of the data without its model: the grey disc.
static func grey_shield_data() -> ShieldData:
	var data := (load("res://game/data/combat/round_shield.tres") as ShieldData).duplicate() as ShieldData
	data.model_id = &""
	data.width = 0.66
	data.height = 0.66
	return data
