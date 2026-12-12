class_name FakeUnit
extends Node3D
## Stand-in for the simulation `Unit`: exposes the properties and signals of the contract in
## docs/TECH.md §5.1, so UnitVisual can be built, tested and filmed without the simulation.
## It moves its own position from `velocity`, turns itself to `look_yaw` like the real unit, and
## can run a list of timed steps (see `play()`). Like the real unit it calls the visual's
## `advance_pose()` at the end of each `simulate_tick()`; `auto_tick` ticks it from physics.
## Contract conventions: Vector2 directions have forward = +y; forward in the world is -Z.

enum CombatState { IDLE, WINDUP, ACTIVE, RECOVERY, BLOCKING, BLOCK_IMPACT, DODGING, STAGGERED, DEAD }
enum AttackKind { LIGHT, HEAVY }

signal combat_state_changed(state: int)
signal attack_started(kind: int, combo_index: int)
signal attack_upgraded(kind: int)
signal hit_landed(info: Dictionary)
signal hit_received(info: Variant)
signal blocked(info: Variant)
signal jumped
signal landed(fall_speed: float)
signal footstep(foot: int)
signal health_changed(value: float, max_value: float)
signal stamina_changed(value: float, max_value: float)
signal exhausted
signal died(info: Variant)
## Emitted when a scripted step starts (label of the step), for the showcase caption.
signal step_started(label: String)
signal script_finished

var unit_id: int = 1
var player_id: int = 1
var army_id: int = 1
var velocity: Vector3 = Vector3.ZERO
var is_crouching: bool = false
var is_sprinting: bool = false
var look_yaw: float = 0.0
var look_pitch: float = 0.0
var combat_state: int = CombatState.IDLE
var attack_kind: int = AttackKind.LIGHT
var combo_index: int = 0
var state_progress: float = 0.0
var dodge_direction: Vector2 = Vector2.ZERO
var health: float = 100.0
var stamina: float = 100.0
var airborne: bool = false
var auto_tick: bool = true
var sim_tick: int = 0
## Optional UnitStats-like object (walk_speed, run_speed, crouch_speed) and equipment.
var stats: Object
var equipment: Object
## The visual that `simulate_tick()` advances (found by name `Visual` when left empty).
var visual: Node

var _steps: Array[Dictionary] = []
var _step_index: int = -1
var _step_time: float = 0.0
var _step: Dictionary = {}


func is_on_floor() -> bool:
	return not airborne


func set_combat_state(state: int, kind: int = AttackKind.LIGHT, combo: int = 0, dodge: Vector2 = Vector2.ZERO) -> void:
	var changed: bool = state != combat_state
	combat_state = state
	attack_kind = kind
	combo_index = combo
	dodge_direction = dodge
	state_progress = 0.0
	if changed:
		combat_state_changed.emit(state)
	if state == CombatState.WINDUP:
		attack_started.emit(kind, combo)


## Queues timed steps. Keys: label, duration (s), and any of: state, kind, combo, dodge,
## move (Vector2 right/forward m/s in the look frame), crouch, sprint, jump, land, airborne,
## hit_from (Vector3 direction of the blow), die, ramp (bool: progress runs 0..1 over the step,
## default true), hold_progress (float: progress is fixed).
func play(steps: Array[Dictionary]) -> void:
	_steps = steps
	_step_index = -1
	_step_time = 0.0
	_next_step()


func _next_step() -> void:
	_step_index += 1
	if _step_index >= _steps.size():
		_step = {}
		velocity = Vector3.ZERO
		script_finished.emit()
		return
	_step = _steps[_step_index]
	_step_time = 0.0
	step_started.emit(String(_step.get("label", "")))
	var state: int = int(_step.get("state", CombatState.IDLE))
	set_combat_state(state, int(_step.get("kind", AttackKind.LIGHT)), int(_step.get("combo", 0)), _step.get("dodge", Vector2.ZERO))
	is_crouching = bool(_step.get("crouch", false))
	is_sprinting = bool(_step.get("sprint", false))
	if _step.has("airborne"):
		airborne = bool(_step["airborne"])
	if _step.get("jump", false):
		airborne = true
		jumped.emit()
	if _step.get("land", false):
		airborne = false
		landed.emit(float(_step.get("fall_speed", 3.0)))
	if _step.get("upgrade", false):
		attack_upgraded.emit(attack_kind)
	if _step.has("hit_from"):
		hit_received.emit(FakeHitInfo.make(_step["hit_from"], false, _step.get("attacker")))
	if _step.get("block_hit", false):
		var blocked_info: FakeHitInfo = FakeHitInfo.make(Vector3.FORWARD, true, _step.get("attacker"))
		hit_received.emit(blocked_info) # the real unit emits hit_received for blocked hits too
		blocked.emit(blocked_info)
	if _step.get("die", false):
		# Order of the real unit: health, DEAD, blocked, hit_received, died.
		health = 0.0
		set_combat_state(CombatState.DEAD)
		var info: FakeHitInfo = FakeHitInfo.make(_step.get("die_direction", Vector3(0.3, 0.1, -1.0)), false, _step.get("attacker"))
		info.lethal = true
		if _step.get("die_hit", true):
			hit_received.emit(info)
		died.emit(info if not _step.get("kill", false) else null)


func _physics_process(_delta: float) -> void:
	if auto_tick:
		simulate_tick()


## One 60 Hz tick: scripted step, movement, then the visual's pose (like Unit.simulate_tick()).
func simulate_tick() -> void:
	var delta: float = 1.0 / 60.0
	rotation.y = look_yaw
	if _step.is_empty():
		_apply_velocity(delta)
	else:
		_step_time += delta
		var duration: float = maxf(float(_step.get("duration", 1.0)), 0.001)
		if _step.has("hold_progress"):
			state_progress = float(_step["hold_progress"])
		elif _step.get("ramp", true):
			state_progress = clampf(_step_time / duration, 0.0, 1.0)
		var move: Vector2 = _step.get("move", Vector2.ZERO)
		# Contract: Vector2 (right, forward), forward = +y; forward in the world is -Z.
		velocity = Basis(Vector3.UP, look_yaw) * Vector3(move.x, 0.0, -move.y)
		if _step_time >= duration - 0.0001:
			_next_step()
		_apply_velocity(delta)
	sim_tick += 1
	if visual == null:
		visual = get_node_or_null("Visual")
	if visual != null:
		visual.call("advance_pose")


func _apply_velocity(delta: float) -> void:
	position += velocity * delta
