class_name FakeUnit
extends Unit
## A real `Unit` (same class, same public state and signals as the simulation, contract in
## docs/TECH.md §5.1) that the simulation does not drive: the presentation (UnitVisual) can be built,
## tested and filmed without the combat machine. Its components are plain nodes created here (no scene),
## and the state is written straight into them: `combat.state`, `combat.state_progress`,
## `locomotion.is_crouching`... `set_combat_state()` does it with the signals the real unit emits.
## It moves itself from `velocity`, turns itself to `look_yaw` like the real unit, and can run a list of
## timed steps (see `play()`). Like the real unit it calls the visual's `advance_pose()` at the end of
## each `simulate_tick()`; `auto_tick` ticks it from physics.
## Contract conventions: Vector2 directions have forward = +y; forward in the world is -Z.

## Emitted when a scripted step starts (label of the step), for the showcase caption.
signal step_started(label: String)
signal script_finished

## Floor contact is a flag here (a CharacterBody3D cannot be pushed off its floor without physics).
class FakeLocomotion extends UnitLocomotion:
	var grounded: bool = true

	func on_floor() -> bool:
		return grounded


## The unit is in the air: the animation shows a fall after a short while.
var airborne: bool:
	get:
		return not _locomotion().grounded
	set(value):
		_locomotion().grounded = not value

var _steps: Array[Dictionary] = []
var _step_index: int = -1
var _step_time: float = 0.0
var _step: Dictionary = {}


func _init() -> void:
	_add_component("Locomotion", FakeLocomotion.new())
	_add_component("Health", UnitHealth.new())
	_add_component("Stamina", UnitStamina.new())
	_add_component("Equipment", UnitEquipment.new())
	_add_component("CombatController", UnitCombat.new())
	_add_component("Hitboxes", UnitHitboxes.new())


func _add_component(component_name: String, component: Node) -> void:
	component.name = component_name
	add_child(component)


func _locomotion() -> FakeLocomotion:
	return get_node("Locomotion") as FakeLocomotion


## The simulation is not run: the unit is built by hand (`_init`) and stays as the test leaves it.
func _ready() -> void:
	pass


## Gives the unit the speeds and the arming sword the presentation takes from a real one (walk 2, run
## 5 and crouch 1.2 m/s; grip 0.2 m and blade 0.9 m), which a test may then change.
func give_gear(grip: float = 0.2, blade: float = 0.9) -> void:
	stats = UnitStats.new()
	stats.walk_speed = 2.0
	stats.run_speed = 5.0
	stats.crouch_speed = 1.2
	var weapon := WeaponData.new()
	weapon.grip_length = grip
	weapon.blade_length = blade
	equipment.weapon = weapon


func set_combat_state(state: Unit.CombatState, kind: Unit.AttackKind = Unit.AttackKind.LIGHT, combo: int = 0, dodge: Vector2 = Vector2.ZERO) -> void:
	var changed: bool = state != combat.state
	combat.state = state
	combat.attack_kind = kind
	combat.combo_index = combo
	combat.dodge_direction = dodge
	combat.state_progress = 0.0
	if changed:
		combat_state_changed.emit(state)
	if state == Unit.CombatState.WINDUP:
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
	var state: Unit.CombatState = int(_step.get("state", Unit.CombatState.IDLE)) as Unit.CombatState
	set_combat_state(state, int(_step.get("kind", Unit.AttackKind.LIGHT)) as Unit.AttackKind, int(_step.get("combo", 0)), _step.get("dodge", Vector2.ZERO))
	locomotion.is_crouching = bool(_step.get("crouch", false))
	locomotion.is_sprinting = bool(_step.get("sprint", false))
	if _step.has("airborne"):
		airborne = bool(_step["airborne"])
	if _step.get("jump", false):
		airborne = true
		jumped.emit()
	if _step.get("land", false):
		airborne = false
		landed.emit(float(_step.get("fall_speed", 3.0)))
	if _step.get("upgrade", false):
		attack_upgraded.emit(combat.attack_kind)
	if _step.has("hit_from"):
		hit_received.emit(FakeHitInfo.make(_step["hit_from"], false, _step.get("attacker")))
	if _step.get("block_hit", false):
		var blocked_info: FakeHitInfo = FakeHitInfo.make(Vector3.FORWARD, true, _step.get("attacker"))
		hit_received.emit(blocked_info) # the real unit emits hit_received for blocked hits too
		blocked.emit(blocked_info)
	if _step.get("die", false):
		# Order of the real unit: health, DEAD, blocked, hit_received, died.
		health.value = 0.0
		set_combat_state(Unit.CombatState.DEAD)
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
	var delta: float = Unit.TICK_DELTA
	rotation.y = look_yaw
	if _step.is_empty():
		_apply_velocity(delta)
	else:
		_step_time += delta
		var duration: float = maxf(float(_step.get("duration", 1.0)), 0.001)
		if _step.has("hold_progress"):
			combat.state_progress = float(_step["hold_progress"])
		elif _step.get("ramp", true):
			combat.state_progress = clampf(_step_time / duration, 0.0, 1.0)
		var move: Vector2 = _step.get("move", Vector2.ZERO)
		# Contract: Vector2 (right, forward), forward = +y; forward in the world is -Z.
		velocity = Basis(Vector3.UP, look_yaw) * Vector3(move.x, 0.0, -move.y)
		if _step_time >= duration - 0.0001:
			_next_step()
		_apply_velocity(delta)
	sim_tick += 1
	if visual == null:
		visual = get_node_or_null("Visual") as Node3D
	if visual != null:
		visual.call("advance_pose")


func _apply_velocity(delta: float) -> void:
	position += velocity * delta
