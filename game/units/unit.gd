class_name Unit
extends CharacterBody3D
## One fighter: player or bot, same scene. Only the controller differs.
##
## The simulation lives in simulate_tick(), called from _physics_process at 60 Hz. A controller
## produces a UnitCommand each tick; the unit applies it, then emits signals. Visuals, sounds and
## UI only read the public state and react to the signals (contract: docs/TECH.md 5.1).

enum CombatState { IDLE, WINDUP, ACTIVE, RECOVERY, BLOCKING, BLOCK_IMPACT, DODGING, STAGGERED, DEAD, BOUND }
enum AttackKind { LIGHT, HEAVY }
enum Zone { HEAD, TORSO, ARMS, LEGS }
enum DamageType { SLASH, BLUNT, PIERCE }
## What is in the hands: the sword with the shield, the bow, the crossbow (UnitEquipment.slot).
enum WeaponSlot { SWORD, BOW, CROSSBOW }

## Physics layer 3 `units` (value 4): the capsule of a living unit. A corpse leaves it (collision_layer 0).
const COLLISION_LAYER: int = 4
const TICK_RATE: int = 60
const TICK_DELTA: float = 1.0 / 60.0

## Setup mistakes (no hitbox, no trace points...) are reported with push_error. Tests that build
## broken units on purpose turn this off and read `setup_errors` instead.
static var report_setup_errors: bool = true
## unit_id -> instance id of the live unit that owns it: the resolver orders blows by unit_id, so two
## units sharing one would make the order depend on the scene tree (validate_setup reports it).
static var _owners: Dictionary = {}

signal combat_state_changed(state: CombatState)
## Emitted once per attack, at the press (kind LIGHT, even if the swing later becomes a heavy one).
signal attack_started(kind: AttackKind, combo_index: int)
## A held light attack became a heavy one (kind is always HEAVY). The state stays WINDUP: no
## combat_state_changed. `attack_kind` is already HEAVY, `combo_index` 0, `state_progress` restarts.
signal attack_upgraded(kind: AttackKind)
signal hit_landed(info: HitInfo)
signal hit_received(info: HitInfo)
signal blocked(info: HitInfo)
signal jumped
signal landed(fall_speed: float)
## foot is 0 or 1 (alternating).
signal footstep(foot: int)
signal health_changed(value: float, max_value: float)
signal stamina_changed(value: float, max_value: float)
signal exhausted
signal died(info: HitInfo)
signal controller_changed(controller: UnitController)
## This unit's shield met the shield of `other` at speed (see UnitContacts). `point` is where, `strength` how hard
## (1.0 is a clash at ContactRules.clash_reference_speed). Emitted on both units, at the end of the round.
signal shield_clashed(other: Unit, point: Vector3, strength: float)
## This unit's blade met the blade of `other` (a parry, or two blows that cross: docs/TECH.md 5.13). `point` is where, `strength` how hard (1.0 is
## a contact at 20 m/s), `u_self` and `u_other` where on each blade (0 the guard, 1 the tip). Emitted on both units at the end of the round.
signal blades_met(other: Unit, point: Vector3, strength: float, u_self: float, u_other: float)
## This unit's blade is bound to the blade of `other` (docs/TECH.md 5.13), at `point`.
signal bind_started(other: Unit, point: Vector3)
## This unit made its choice in the bind (a `Bind.Choice`).
signal bind_choice_made(choice: int)
## The bind of this unit is over, with this `Bind.Result` for it (the bind may also end by a death or a stagger: `Bind.Result.STAND`).
signal bind_ended(result: int)
## A bow or a crossbow was brought out (or the sword): `slot` is the new Unit.WeaponSlot, emitted half way through the change.
signal weapon_slot_changed(slot: int)
## The state of the bow or the crossbow changed (UnitRanged.State).
signal ranged_state_changed(state: int)
## A projectile left the weapon: its number, the tension it was loosed at, where from, and its velocity (m/s).
signal projectile_loosed(shot_index: int, tension: float, muzzle: Vector3, velocity: Vector3)
## A draw was let down without a shot (released too early, interrupted).
signal draw_cancelled
## The hand has put an arrow on the string (bow): the draw can start.
signal arrow_nocked
signal reload_interrupted
signal reload_finished
## An attack was asked with no arrow or bolt left.
signal ranged_dry
signal ammo_changed(ammo_id: StringName, count: int)
## An arrow or a bolt loosed by this unit reached a body, once its damage is applied (`info.lethal`, `info.zone`...). Emitted
## on the shooter, the way `hit_landed` is for a blow; the shooter may be dead by then (not emitted when it is gone).
signal projectile_landed(info: HitInfo)
## The Favor of the crowd of this fighter changed (docs/TECH.md 5.7): `delta` is what was really added or removed,
## `reason` a UnitFavor.Reason. Nothing is emitted for a loss at zero or a capped gain.
signal favor_changed(value: float, delta: float, reason: int)
## The fighter reached the tier `tier` (1 for the first) of the Favor scale. Once per tier and per game.
signal favor_tier_reached(tier: int, value: float)

@export var unit_id: int = 0
@export var player_id: int = 0
@export var army_id: int = 0
@export var stats: UnitStats
## Tests that step units by hand turn this off and call simulate_tick() themselves.
@export var auto_tick: bool = true

# Simulation state (read-only for the presentation).
var look_yaw: float = 0.0
var look_pitch: float = 0.0
var sim_tick: int = 0
## Global round (CombatResolver.tick) in which this unit last ticked: lets the resolver notice a second tick before end_tick().
var round_seen: int = -1
var last_command: UnitCommand = UnitCommand.new()
var controller: UnitController
## The solid gear of the unit (its shield), as the simulation knows it. See UnitSolid.
var solid: UnitSolid = UnitSolid.new()
## Problems found when the unit was built (see validate_setup). Empty = the visual is complete.
var setup_errors: PackedStringArray = PackedStringArray()
## True once a dead unit has stopped simulating for good (respawn() wakes it up).
var is_settled: bool = false
## The Favor of the crowd (docs/TECH.md 5.7). Simulation state, read by the HUD and the sponsors.
var favor: UnitFavor = UnitFavor.new()
## Hook for a future knock-down state (nothing sets it yet): whether this unit lies on the ground. Finishing a
## downed enemy costs Favor and earns dishonour (GDD 6). A stagger is not being downed.
var is_downed: bool = false

var _dead_ticks: int = 0
var _idle_command: UnitCommand = UnitCommand.new()
## What the other units see of this one (see seen()): the state published at the end of this unit's
## latest tick, and the one before it. False until the first tick (and again after respawn()).
var _snap_now: UnitSnapshot = UnitSnapshot.new()
var _snap_before: UnitSnapshot = UnitSnapshot.new()
var _snap_ticked: bool = false
## The game (CombatResolver.game_epoch) in which `_snap_ticked` was set: a new game makes every unit "not ticked yet" again.
var _snap_epoch: int = 0

@onready var locomotion: UnitLocomotion = $Locomotion
@onready var health: UnitHealth = $Health
@onready var stamina: UnitStamina = $Stamina
@onready var equipment: UnitEquipment = $Equipment
@onready var combat: UnitCombat = $CombatController
## Bow and crossbow. Part of the scene; a scene without the node gets one.
@onready var ranged: UnitRanged = _find_ranged()
@onready var hitboxes: UnitHitboxes = $Hitboxes
@onready var visual: Node3D = get_node_or_null("Visual") as Node3D

## The transform of the unit when its tick began: MeleeSweep carries the baked blade from it to the transform at the end of the tick.
var tick_start_transform: Transform3D = Transform3D.IDENTITY

# Micro-profiling of the tick, enabled by benches only.
static var profiling: bool = false
static var profile_usec: int = 0
static var profile_ticks: int = 0


func _ready() -> void:
	assert(Engine.physics_ticks_per_second == TICK_RATE, "Unit durations assume %d physics ticks per second" % TICK_RATE)
	if stats == null:
		stats = UnitStats.new()
	if stats.shield != null:
		equipment.shield = stats.shield # the kind of soldier decides the shield (data, not code)
	look_yaw = rotation.y
	locomotion.setup(self)
	health.setup(self)
	stamina.setup(self)
	combat.setup(self)
	ranged.setup(self)
	solid.setup(self)
	favor.setup(self)
	hitboxes.setup(self)
	if visual != null and visual.has_method("bind_unit"):
		visual.call("bind_unit", self)
	hitboxes.collect()
	for child: Node in get_children():
		if child is UnitController:
			controller = child as UnitController
			controller.attached_unit = self
			controller.on_attached(self)
			break
	var owner_id: int = _owners.get(unit_id, 0)
	var duplicate: bool = owner_id != 0 and owner_id != get_instance_id() and is_instance_id_valid(owner_id)
	if not duplicate:
		_owners[unit_id] = get_instance_id()
	setup_errors = validate_setup()
	if duplicate:
		setup_errors.append("Unit %d: unit_id already used by another live unit (the order of simultaneous blows would depend on the scene tree)." % unit_id)
	if report_setup_errors:
		for message: String in setup_errors:
			push_error(message)
	combat_state_changed.connect(_on_state_for_threats)
	UnitContacts.register(self)
	CombatResolver.ensure(get_tree())
	set_physics_process(auto_tick)


func _find_ranged() -> UnitRanged:
	var node := get_node_or_null("Ranged") as UnitRanged
	if node == null:
		node = UnitRanged.new()
		node.name = "Ranged"
		add_child(node)
	return node


func _exit_tree() -> void:
	ProjectileSystem.release_host(self)
	UnitThreats.set_threat(self, false)
	UnitContacts.unregister(self)
	if _owners.get(unit_id, 0) == get_instance_id():
		_owners.erase(unit_id)


## Tells the damage zones of the units next to us that a blade is coming (see UnitThreats).
func _on_state_for_threats(state: CombatState) -> void:
	UnitThreats.set_threat(self, state == CombatState.WINDUP or state == CombatState.ACTIVE)


func _physics_process(_delta: float) -> void:
	simulate_tick()


# --- Public state (contract 5.1) ---------------------------------------------------------------

var combat_state: CombatState:
	get:
		return combat.state

var attack_kind: AttackKind:
	get:
		return combat.attack_kind

var combo_index: int:
	get:
		return combat.combo_index

var state_progress: float:
	get:
		return combat.state_progress

var dodge_direction: Vector2:
	get:
		return combat.dodge_direction

var is_crouching: bool:
	get:
		return locomotion.is_crouching

var is_sprinting: bool:
	get:
		return locomotion.is_sprinting

var is_dead: bool:
	get:
		return combat.state == CombatState.DEAD

## No ground contact for more than `stats.airborne_grace_ticks` ticks: attack and dodge are held
## back (unless `stats.attack_in_air` / `dodge_in_air`).
var is_airborne: bool:
	get:
		return locomotion.is_airborne()

var health_value: float:
	get:
		return health.value

var stamina_value: float:
	get:
		return stamina.value


# --- Simulation --------------------------------------------------------------------------------

## One 60 Hz tick: command -> state machine -> movement -> stamina -> pose. Weapon hits found by
## the blade trace are only queued: the CombatResolver applies them once every unit has ticked.
func simulate_tick() -> void:
	var started_usec := Time.get_ticks_usec() if profiling else 0
	CombatResolver.begin_unit_tick(self)
	tick_start_transform = global_transform # where the blade of a blow starts this round (MeleeSweep)
	if not _has_ticked():
		_snap_ticked = true
		_snap_epoch = CombatResolver.game_epoch
		_snap_now.take(self, CombatResolver.tick - 1) # as it was before its first tick
	if combat.state == CombatState.DEAD:
		_tick_dead()
	else:
		var cmd := _fetch_command()
		last_command = cmd
		_turn_towards(cmd.look_yaw)
		look_pitch = cmd.look_pitch
		basis = Basis(Vector3.UP, look_yaw) # the soldier only turns about the vertical, with a scale of exactly 1: `rotation.y = ...` derived the scale of the node from its basis again at every tick and it drifted by a millionth in a few hundred turns (a basis that differs between compilers, and one the engine refuses as a rotation)
		combat.tick(cmd)
		ranged.tick(cmd)
		locomotion.tick(cmd)
		stamina.tick()
		favor.tick()
		solid.update()
		if visual != null and visual.has_method("advance_pose"):
			visual.call("advance_pose")
	_publish_snapshot()
	sim_tick += 1
	if profiling:
		profile_usec += Time.get_ticks_usec() - started_usec
		profile_ticks += 1


## The unit as the others may see it: its state at the end of the latest round that closed before the
## current one (the end of the previous round, for a unit that ticks every round). Identical for every
## reader, whether this unit has already ticked in the current round or not: nobody sees a neighbour
## one tick fresher because of the processing order (docs/TECH.md 5.3). A unit that has not ticked yet is
## read live (nothing changes it before its first tick).
func seen() -> UnitSnapshot:
	if not _has_ticked():
		_snap_before.take(self, CombatResolver.tick - 1)
		return _snap_before
	if _snap_now.round_index < CombatResolver.tick:
		return _snap_now
	return _snap_before


## Whether this unit has ticked in the current game (`CombatResolver.new_game()` starts a new one).
func _has_ticked() -> bool:
	return _snap_ticked and _snap_epoch == CombatResolver.game_epoch


## Publishes the state of this tick. The first publication of a round pushes the previous one back.
func _publish_snapshot() -> void:
	var round_now := CombatResolver.tick
	if _snap_now.round_index != round_now:
		var older := _snap_before
		_snap_before = _snap_now
		_snap_now = older
	_snap_now.take(self, round_now)


## A corpse falls to the ground and plays its fall; once it has lain down (`corpse_settle_ticks`,
## on the floor, not moving) it stops simulating altogether. Its controller is never asked, its
## stamina never regenerates (no more stamina_changed).
func _tick_dead() -> void:
	_dead_ticks += 1
	locomotion.tick(_idle_command)
	if visual != null and visual.has_method("advance_pose"):
		visual.call("advance_pose")
	if _dead_ticks >= stats.corpse_settle_ticks and is_on_floor() and velocity.length_squared() < 0.0001:
		is_settled = true
		set_physics_process(false)


## The body turns to the commanded yaw, at most `max_turn` per tick during a swing's windup and
## active phases (UnitStats): a unit cannot spin round mid-blow.
func _turn_towards(wanted_yaw: float) -> void:
	var rate_deg := -1.0
	match combat.state:
		CombatState.WINDUP:
			rate_deg = stats.windup_turn_rate_deg
		CombatState.ACTIVE:
			rate_deg = stats.active_turn_rate_deg
		CombatState.BOUND:
			rate_deg = combat.parry.bind_turn_degrees
	if rate_deg < 0.0:
		look_yaw = wanted_yaw
		return
	var step := deg_to_rad(rate_deg) * TICK_DELTA
	var difference := angle_difference(look_yaw, wanted_yaw)
	if absf(difference) <= step:
		look_yaw = wanted_yaw
	else:
		look_yaw += signf(difference) * step


func _fetch_command() -> UnitCommand:
	var cmd: UnitCommand = null
	if controller != null:
		cmd = controller.produce(self, sim_tick)
	if cmd == null:
		cmd = UnitCommand.new()
		cmd.look_yaw = look_yaw
		cmd.look_pitch = look_pitch
	cmd.sanitize()
	cmd.tick = sim_tick
	cmd.unit_id = unit_id
	return cmd


## Replaces the controller. The old one is detached (and returned) but not freed. Inputs held
## by the previous controller are released; nothing else about the unit changes. A controller that
## still drives another unit is detached from it first (a controller drives one unit at a time).
func set_controller(new_controller: UnitController) -> UnitController:
	var old := controller
	if old == new_controller:
		return old
	if new_controller != null and new_controller.attached_unit != null \
			and is_instance_valid(new_controller.attached_unit) and new_controller.attached_unit != self:
		new_controller.attached_unit.set_controller(null)
	if old != null:
		old.on_detached(self)
		old.attached_unit = null
		if old.get_parent() == self:
			remove_child(old)
	controller = new_controller
	combat.release_inputs()
	if new_controller != null:
		if new_controller.get_parent() == null:
			new_controller.name = "Controller"
			add_child(new_controller)
		new_controller.attached_unit = self
		new_controller.on_attached(self)
	controller_changed.emit(new_controller)
	return old


## Puts the unit back on its feet with full health and stamina (training dummies, tests).
func respawn(at: Transform3D) -> void:
	global_transform = at
	look_yaw = rotation.y
	look_pitch = 0.0
	collision_layer = COLLISION_LAYER
	_dead_ticks = 0
	is_settled = false
	set_physics_process(auto_tick)
	health.reset()
	stamina.reset()
	combat.reset()
	ranged.reset()
	_snap_ticked = false
	UnitThreats.set_threat(self, false)
	locomotion.reset()
	solid.reset()
	favor.on_respawn()
	is_downed = false
	hitboxes.set_enabled(true)
	if controller != null:
		controller.on_respawn(self)
	if visual != null and visual.has_method("reset_visual"):
		visual.call("reset_visual")


# --- Presentation interface (calls into the visual) -------------------------------------------

## The visual's socket (`weapon_r`, `shield_l`, `head`...), or null (also when there is no visual).
func get_socket(socket_name: StringName) -> Node3D:
	if visual == null or not visual.has_method("get_socket"):
		return null
	return visual.call("get_socket", socket_name) as Node3D


## [guard, tip] of the blade, followed by the weapon traces.
func weapon_trace_points() -> Array[Node3D]:
	var points: Array[Node3D] = []
	if visual != null and visual.has_method("weapon_trace_points"):
		var raw: Array = visual.call("weapon_trace_points")
		for item: Variant in raw:
			points.append(item as Node3D)
	return points


## Optional visual interface: `count` blades between the previous tick's pose and the current one,
## as world positions [guard, tip] x count, oldest first. Empty when the visual has none (the
## unit then interpolates the blade itself).
func weapon_blade_samples(count: int) -> PackedVector3Array:
	if visual != null and visual.has_method("weapon_blade_samples"):
		return visual.call("weapon_blade_samples", count) as PackedVector3Array
	return PackedVector3Array()


func get_look_direction() -> Vector3:
	return Basis.from_euler(Vector3(look_pitch, look_yaw, 0.0)) * Vector3.FORWARD


## What is wrong with the unit as built: a unit that cannot be hit or cannot hit anything is
## otherwise silent. Checked once at the end of _ready (and callable by tests).
func validate_setup() -> PackedStringArray:
	var errors := PackedStringArray()
	var who := "Unit %d" % unit_id
	# A unit with no visual at all (a server, a bench) is valid: the simulation reads the hit volumes and the baked blows, never the
	# skeleton (docs/TECH.md 5.10). A visual, when there is one, must give the sockets the presentation needs.
	if visual != null:
		if not visual.has_method("get_socket"):
			errors.append("%s: the Visual must implement get_socket(name) (docs/TECH.md 5.1)." % who)
		elif get_socket(&"head") == null:
			errors.append("%s: the Visual has no `head` socket (the first person camera needs it)." % who)
	if equipment.weapon != null and (equipment.weapon.baked_blows == null or equipment.weapon.baked_blows.blows.is_empty()):
		errors.append("%s has a weapon without baked blows (WeaponData.baked_blows, tools/bake_blades.gd): it can never hit anything." % who)
	elif equipment.weapon != null:
		# The baked data is whole, and as long as the weapon says its blows last (else the last ticks of a blow have no blade).
		var weapon := equipment.weapon
		for blow: BakedBlow in weapon.baked_blows.blows:
			for problem: String in blow.problems():
				errors.append("%s: the baked blow (kind %d, combo %d) of '%s' is not whole: %s (tools/bake_blades.gd)." % [who, blow.kind, blow.combo, weapon.display_name, problem])
			var asked := weapon.active_ticks(blow.kind, blow.combo)
			if asked > blow.active_ticks:
				errors.append("%s: the blow (kind %d, combo %d) of '%s' is active for %d ticks, its bake for %d: the last ticks would have no blade (tools/bake_blades.gd)." % [who, blow.kind, blow.combo, weapon.display_name, asked, blow.active_ticks])
	return errors
