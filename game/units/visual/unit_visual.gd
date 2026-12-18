class_name UnitVisual
extends Node3D
## Presentation of a unit: humanoid mannequin, AnimationTree, sockets, hit zones, ragdoll.
##
## Contract with the simulation: docs/TECH.md §5.1 / §5.2. The unit calls `bind_unit(self)` in its
## `_ready`, and `advance_pose()` at the end of every `simulate_tick()`; nothing else drives the
## pose. The visual only reads the unit (never writes to it) and reacts to its signals.
##
## The AnimationTree runs in manual mode, advanced by `advance_pose()` (so the blade is where the
## last tick left it, whatever the frame rate, with no frame of latency). Without a bound unit that
## calls `advance_pose()`, the visual ticks itself from `_physics_process` (showcase, tools).
##
## Read from the unit (a `Unit`, typed; the tests drive a `FakeUnit`, which is a real Unit too):
##   velocity, locomotion.on_floor(), is_crouching, is_sprinting, look_yaw, combat_state, attack_kind,
##   combo_index, state_progress, dodge_direction (Vector2: x right, y forward), unit_id, stats
##   (UnitStats: walk/run/crouch speed), equipment.weapon (grip_length, blade_length), equipment.shield.
## Signals used: attack_started, attack_upgraded, hit_received, jumped, landed, died,
##   combat_state_changed.

signal ragdoll_started
## The unit reacts to a blow, a parry or a shield clash (reaction chosen by the HitReactionProfile).
## `push` is the flat way the body is pushed; `scale` is 0..1 (strength of the reaction). The camera
## of the unit the player controls shakes on it, the audio can add a layer.
signal flinched(reaction: HitReaction, push: Vector3, scale: float)

const DEFAULT_TUNING: UnitVisualTuning = preload("res://game/data/visual/unit_visual_tuning.tres")
const DEFAULT_RAGDOLL: RagdollProfile = preload("res://game/data/visual/ragdoll_humanoid.tres")
const DEFAULT_GEAR: DroppedGearProfile = preload("res://game/data/visual/dropped_gear.tres")
const DEFAULT_VIEW: FirstPersonView = preload("res://game/data/visual/first_person_view.tres")
const BODY_CLEARANCE: BodyClearanceProfile = preload("res://game/data/visual/body_clearance_profile.tres")
const DEFAULT_DEATH: DeathProfile = preload("res://game/data/visual/death_profile.tres")
const DEFAULT_REACTIONS: HitReactionProfile = preload("res://game/data/visual/hit_reaction_profile.tres")
const DEFAULT_ARMY_PALETTE: ArmyPalette = preload("res://game/data/visual/army_palette.tres")
const SWORD_SCENE: PackedScene = preload("res://game/units/visual/greybox_sword.tscn")
const SHIELD_SCENE: PackedScene = preload("res://game/units/visual/greybox_shield.tscn")
const HANDS_CLIP: StringName = &"hands_grip"
const LIGHT_STATES: Array[StringName] = [&"Attack1", &"Attack2", &"Attack3"]

enum Ragdoll { NONE, SIMULATING, FROZEN }
enum Corpse { ALIVE, DYING, CLIP_ONLY, DONE }

@export var tuning: UnitVisualTuning = DEFAULT_TUNING
@export var ragdoll_profile: RagdollProfile = DEFAULT_RAGDOLL
@export var gear_profile: DroppedGearProfile = DEFAULT_GEAR
## How this unit dies: the variants and the rules that pick one (game/data/visual/death_profile.tres).
@export var death_profile: DeathProfile = DEFAULT_DEATH
## How the body reacts to blows that do not kill (table of rules, game/data/visual/hit_reaction_profile.tres).
@export var reaction_profile: HitReactionProfile = DEFAULT_REACTIONS
## Where the shield and the sword sit in front of the camera in first person.
@export var first_person_view: FirstPersonView = DEFAULT_VIEW
## The colour of each army on the body and on the face of the shield (game/data/visual/army_palette.tres).
@export var army_palette: ArmyPalette = DEFAULT_ARMY_PALETTE
## Mixed with the number of the unit to draw its height and its skin (SoldierBodyProfile): another value, another crowd.
@export var body_seed: int = 0
@export var show_weapon: bool = true
@export var show_shield: bool = true

## Simulated ragdolls, oldest first (TECH §2.2: 20 at most, further deaths play the death clip).
static var _active_ragdolls: Array[UnitVisual] = []
static var _marker_cache: Dictionary = {}

var _unit: Unit
var _unit_id: int = 0
var _skeleton: Skeleton3D
var _tree: AnimationTree
var _player: AnimationPlayer
var _pivot: Node3D
var _model: Node3D
var _twist: StrafeTwistModifier
var _library: AnimationLibrary
var _playback: AnimationNodeStateMachinePlayback
var _simulator: PhysicalBoneSimulator3D
var _zones: HumanoidHitZones
var _ranged_view: RangedView

var _sockets: Dictionary = {}
var _socket_bones: Dictionary = {} # socket name -> [bone index, local transform]
var _trace_points: Array[Node3D] = []
var _weapon_socket: Node3D
var _shield_socket: Node3D
var _sword: Node3D
## Node whose origin is the centre of the face of the shield (the grey disc, or `ShieldFace` holding the model): what the solid, the baked blows
## and the tools measure. `_shield_model` is the modelled shield below it (null for the grey disc), `_sword_id` the modelled sword (empty: the grey box).
var _shield_node: Node3D
var _shield_model: WeaponModel
var _shield_id: StringName = &""
## Where the grip of the modelled shield is in the frame of its face centre.
var _shield_grip_local: Vector3 = Vector3.ZERO
var _grip_profile: HandPoseProfile = preload("res://game/data/visual/hand_pose_profile.tres")
var _fists: Dictionary = {}
## ShieldData.hold_offset of the shield on the arm.
var _shield_hold_offset: Vector3 = Vector3.ZERO
var _sword_id: StringName = &""
var _shield_slung: bool = false
var _shield_arm_entry: Array = []
## Velocity of the sword hand relative to the skeleton (m/s), for the sword that falls from it.
var _hand_velocity: Vector3 = Vector3.ZERO
var _dropped: Array[DroppedGear] = []
var _shield_size: Vector2 = Vector2(0.66, 0.66)
var _weapon_grip: float = DroppedGear.SWORD_GRIP
var _weapon_blade: float = DroppedGear.SWORD_BLADE

var _walk_speed: float = 0.0
var _run_speed: float = 0.0
var _crouch_speed: float = 0.0

var _externally_driven: bool = false
var _tick: int = 0
var _state: StringName = &"Locomotion"
var _machine: StringName = &"Locomotion"
var _lod: int = 0
var _pending_ticks: int = 0
var _dirty: bool = true
var _params: Dictionary = {}

var _reaction_state: StringName = &""
var _reaction_until: int = 0
var _reaction_restart: bool = false
# Additive flinch: the reaction being played, the tick it started, the way the body is pushed, strength.
var _flinch: HitReaction
var _flinch_start: int = 0
var _flinch_push: Vector3 = Vector3.ZERO
var _flinch_scale: float = 1.0
var _flinch_twist_sign: float = 0.0
var _cut_tick: int = -1000
# Blade stopped or thrown back after a landed or a parried blow (cosmetic, applied in _process).
var _blade_reaction: HitReaction
var _blade_start: int = 0
var _blade_dir: Vector3 = Vector3.ZERO
var _blade_point: Vector3 = Vector3.ZERO
var _weapon_base: Transform3D = Transform3D.IDENTITY
## True while _process has the sword socket shifted from its bone (blade stop and rebound).
var _blade_shifted: bool = false
## Where the last shift of the blade stop asked the hand to be (world), before the body clearance moved it.
var _blade_asked: Vector3 = Vector3.ZERO
var _blade_hold: Transform3D = Transform3D.IDENTITY # the hand at the moment the blade stopped, in the frame of the unit
var _blade_hold_valid: bool = false
var _hold_turn_before: Quaternion = Quaternion.IDENTITY # the turn from the clip to the held hand, as drawn at the tick before and at this one (the side it goes round)
var _hold_turn_now: Quaternion = Quaternion.IDENTITY
var _hold_turn_tick: int = -1
var _hold_turn_valid: bool = false
var _shield_drawn_origin: Vector3 = Vector3.ZERO # where the shield was drawn at the tick before (frame of the unit), for `_limit_shield_travel`
var _shield_drawn_valid: bool = false
var _slow_travel_until: int = 0 # the tick up to which the shield travels at `lod_shield_travel_per_tick` (a change of animation level)
var _shield_clearance_left: int = 0 # ticks the shield arm still has the body clearance pass for (dodge, jump, crouch, blow and a while after)
var _blade_released: float = 0.0 # the age of the stop (s) when the hand was let go
var _blade_releasing: bool = false
var _blade_last_hold: float = 1.0
var _blade_released_from: float = 1.0 # how much was held when it was let go
var _blade_arm: Array[Quaternion] = [] # the pose of the sword arm before the blade stop moved it
var _jump_until: int = 0
var _land_until: int = 0
var _twist_value: float = 0.0
var _lean: Vector2 = Vector2.ZERO
var _first_person: bool = false
var _aim_view: bool = false
## Opacity the slung shield is drawn with now (1 = opaque; DitherFade) and the copies of the materials made for it.
var _slung_opacity: float = 1.0
var _dither_variants: Dictionary = {}
## Shield and sword materials of the player drawn over the world: [material shown, draw order] -> its overdrawn copy.
var _overdraw_cache: Dictionary = {}
var _head_stale: bool = true

# Unit inputs of the current evaluation, read once per tick.
var _in_velocity: Vector3 = Vector3.ZERO
var _in_yaw: float = 0.0
var _in_pitch: float = 0.0
## First person arms: how much of the right arm, of the left arm and of the shield raise (0..1) the
## view pose has taken over from the animation.
var _fp_right: float = 0.0
var _fp_left: float = 0.0
var _carry_weight: float = 1.0 # see `_step_carry_weight`
var _chest_mean: Transform3D = Transform3D.IDENTITY # the trunk in the frame of the unit, averaged over `carry_mean_seconds`
var _chest_mean_valid: bool = false
var _carry_base: Transform3D = Transform3D.IDENTITY # the carried pose of the shield in the frame of the unit, as the solid had it when the soldier last only carried it
var _carry_base_valid: bool = false
var _carry_follow: float = 1.0 # how much of the follow of the trunk the carried shield gets: none while the solid itself is moving (crouching, standing up)
var _elbow_turn_known: bool = false # false until the first turn is solved (it then starts from the solved one, not from 0)
var _elbow_turn: float = 0.0 # the turn of the elbow of the shield arm of the tick before (`_hold_shield_grip`)
var _fp_block: float = 0.0
var _fp_shield: Transform3D = Transform3D.IDENTITY
var _in_progress: float = 0.0
var _in_kind: int = 0
var _in_combo: int = 0
var _in_crouch: bool = false
var _in_floor: bool = true
var _in_sprint: bool = false

var _last_seek: float = 0.0
var _last_seek_clip: String = ""
var _blade_from: float = -1.0
var _grip_bones: PackedInt32Array = PackedInt32Array()
## What weapon_blade_samples() needs: the seek state of the last ACTIVE evaluation and the clip times
## of the previous and of the current tick (empty state = no samples).
var _sample_state: StringName = &""
var _sample_to: float = 0.0
## The unit's own transform at the end of the previous tick and of this one (a swing is traced while
## the unit also moves and turns): the blade samples interpolate both.
var _global_before: Transform3D = Transform3D.IDENTITY
var _global_now: Transform3D = Transform3D.IDENTITY
var _global_tracked: bool = false
var _threat_hold: int = 0
## Physics frame of the last advance_pose(): the visual never steps twice in a frame.
var _advanced_frame: int = -1

var _dead: bool = false
var _died: bool = false
var _corpse: Corpse = Corpse.ALIVE
var _death_ticks: int = 0
var _death_impulse: Vector3 = Vector3.ZERO
## The death chosen when the unit died (a fallback one until `died` arrives), the bone the blow hit and
## where on it (bone space), and what decided it (facts of the last death, kept for tools and tests).
var _variant: DeathVariant
var _impact_bone: StringName = &""
var _impact_local: Vector3 = Vector3.ZERO
## Change of speed (m/s) that the push gave to the bone that was hit, once capped (tests).
var _impact_speed: float = 0.0
var _facts: DeathFacts
var _death_restart: bool = false
## Combat state of the last tick the unit was alive in (the state it was in when the blow landed).
## World transforms of the ragdoll's bones at the last two evaluations of the death clip, and the ticks
## of those evaluations: what the bodies inherit when physics takes over.
var _body_bones: PackedInt32Array = PackedInt32Array()
var _pose_before: Dictionary = {}
var _pose_now: Dictionary = {}
var _pose_before_tick: int = -1
var _pose_now_tick: int = -1
var _ragdoll: Ragdoll = Ragdoll.NONE
var _ragdoll_ticks: int = 0
var _rest_ticks: int = 0


func _ready() -> void:
	_pivot = $Pivot
	_model = $Pivot/Model
	_player = $AnimationPlayer
	_tree = $AnimationTree
	_skeleton = _model.find_child("GeneralSkeleton", true, false) as Skeleton3D
	assert(_skeleton != null, "UnitVisual: the model needs a Skeleton3D named GeneralSkeleton (humanoid retarget)")
	# Manual: poses are advanced by advance_pose(), the AnimationTree and the modifiers together.
	_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	_library = _player.get_animation_library(&"")
	assert(death_profile != null and death_profile.is_complete(), "UnitVisual: the death profile needs variants and a fallback variant that exists")
	if not death_profile.is_complete():
		push_error("UnitVisual: the death profile has no variant named '%s': deaths use a plain collapse" % death_profile.fallback)
	for clip_name: String in death_profile.clips():
		if not _library.has_animation(clip_name):
			push_error("UnitVisual: the death profile uses the clip '%s' which the animation library does not have" % clip_name)
	_twist = StrafeTwistModifier.new()
	_twist.name = "StrafeTwist"
	_skeleton.add_child(_twist)
	_build_sockets()
	_apply_grip()
	_build_tree(-1.0, -1.0, -1.0)
	_apply_proximity_fade()
	_zones = HumanoidHitZones.new()
	set_physics_process(true)
	set_process(false) # only while a blade is stopped or thrown back, or the slung shield fades (_process)


func _exit_tree() -> void:
	_active_ragdolls.erase(self)
	_set_threat(false)


func _build_tree(walk: float, run: float, crouch: float) -> void:
	_walk_speed = walk if walk > 0.0 else tuning.walk_ring_speed
	_run_speed = run if run > 0.0 else tuning.run_ring_speed
	_crouch_speed = crouch if crouch > 0.0 else tuning.crouch_ring_speed
	_tree.tree_root = UnitAnimationTree.get_root(tuning, _walk_speed, _run_speed, _crouch_speed, death_profile.clips())
	_tree.anim_player = _tree.get_path_to(_player)
	_tree.root_node = _tree.get_path_to(_model)
	_tree.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_tree.active = true
	_params.clear()
	_playback = _tree.get("parameters/playback") as AnimationNodeStateMachinePlayback
	_playback.start(&"Locomotion", true)
	_state = &"Locomotion"
	_machine = &"Locomotion"


## Finger poses of the sword hand and the shield hand (a one-frame clip of the library). A near unit that holds a modelled sword or shield
## has the fist closed on that handle (`HandPoseProfile.sword_grip` / `shield_grip`: the tips on the handle), the others keep the clip's fist.
func _apply_grip() -> void:
	if not _library.has_animation(HANDS_CLIP):
		return
	var sword_fist: bool = _lod == 0 and _sword_id != &"" and not _grip_profile.sword_grip.is_empty()
	var shield_fist: bool = _lod == 0 and _shield_model != null and not _grip_profile.shield_grip.is_empty()
	if not (sword_fist and shield_fist):
		var clip: Animation = _library.get_animation(HANDS_CLIP)
		for i: int in clip.get_track_count():
			var bone: int = _skeleton.find_bone(str(clip.track_get_path(i)).get_slice(":", 1))
			if bone >= 0 and clip.track_get_type(i) == Animation.TYPE_ROTATION_3D:
				_skeleton.set_bone_pose_rotation(bone, clip.rotation_track_interpolate(i, 0.0))
	if sword_fist:
		_fist("Right").apply_fixed(&"sword_grip", _grip_profile.sword_grip)
	if shield_fist:
		_fist("Left").apply_fixed(&"shield_grip", _grip_profile.shield_grip)


## The fingers of the hand of `side`, set up on first use.
func _fist(side: String) -> HandPose:
	if not _fists.has(side):
		var fist := HandPose.new()
		fist.setup(_skeleton, side)
		_fists[side] = fist
	return _fists[side]


## The shield drawn goes no further than the solid does (`ShieldStance.move_per_tick`, 0.09 and 0.14 m) from where it was drawn at the tick before: whatever changes the pose it is drawn in at once (the carry
## that falls in two ticks when a blow starts, the far soldier's shield put on his fist, back to the arm solved) goes there in a few ticks instead of in one. The solid of the
## simulation moves by its own stance (0.09 and 0.14 m a tick) and is not touched.
func _shield_travel_limit() -> float:
	if _tick < _slow_travel_until:
		return tuning.lod_shield_travel_per_tick
	var combat: int = _unit.combat.state
	if combat == Unit.CombatState.WINDUP or combat == Unit.CombatState.ACTIVE or combat == Unit.CombatState.RECOVERY:
		# The blows are baked from the drawn pose of a soldier at rest (BladeBake): the limit leaves what a blow draws from rest alone, and only holds the shield that a moving soldier
		# has carried steady (the carry falls into the swinging pose of the clip in two ticks: 18 to 21 cm in one tick when a blow starts running).
		if Vector2(_unit.velocity.x, _unit.velocity.z).length() < tuning.blow_travel_min_speed:
			return 1000.0
	return _unit.solid.stance.move_per_tick


func _limit_shield_travel() -> void:
	if _unit == null or _unit.solid == null or _unit.solid.stance == null:
		return
	var to_unit: Transform3D = _unit.global_transform.affine_inverse() # in the frame of the unit: the soldier who runs does not drag the shield behind him
	var drawn: Vector3 = to_unit * _shield_node.global_position
	if _shield_drawn_valid:
		var limited: Vector3 = _shield_drawn_origin + (drawn - _shield_drawn_origin).limit_length(_shield_travel_limit() * _evaluated_delta / Unit.TICK_DELTA)
		if not limited.is_equal_approx(drawn):
			var moved: Transform3D = _shield_node.global_transform
			moved.origin = _unit.global_transform * limited
			_shield_node.global_transform = moved
			drawn = limited
	_shield_drawn_origin = drawn
	_shield_drawn_valid = true


## The shield arm is kept out of the body by its elbow pole alone while the soldier walks, runs and turns; where the body moves hard (a dodge, a
## jump and its landing, crouching and standing up, a blow, a stagger) the clearance pass runs too, and for `shield_clearance_seconds` after.
func _step_shield_clearance(combat: int) -> void:
	var hard: bool = combat != Unit.CombatState.IDLE or _unit == null or _unit.locomotion.is_crouching or not _unit.locomotion.on_floor()
	if hard:
		_shield_clearance_left = ceili(tuning.shield_clearance_seconds / Unit.TICK_DELTA)
	elif _shield_clearance_left > 0:
		_shield_clearance_left -= 1


## The shield hand closes on the handle of the shield model: the left arm is solved so that the middle of the fist is on the `Grip` of the
## model and the fingers wrap the bar (the curl axis of the hand along the bar, the palm towards the face). Presentation only: the hit zones
## were placed from the animation before this, and the shield stays where `_upright_shield` drew it (the socket does not follow the bones
## until the next `_update_sockets`). The collar stays where the animation has it (the shoulder is where the simulation has it). Not in first person (the view holds the shield by its grip there), not for a slung or dropped shield.
func _hold_shield_grip() -> void:
	if _shield_model == null or _dead or _shield_slung or _fp_left > 0.001 or not _shield_node.visible:
		_shield_drawn_valid = false
		return
	if _lod != 0:
		# The arm of a far soldier is not solved: the shield stays on the forearm in the pose of the clip, moved as it is (no turn) until the handle is in the fist.
		var left: int = _skeleton.find_bone("LeftHand")
		if left >= 0:
			var fist_far: Vector3 = (_skeleton.global_transform * _skeleton.get_bone_global_pose(left)) * _grip_profile.fist_centre
			var far_placed: Transform3D = _shield_node.global_transform
			far_placed.origin += fist_far - far_placed * _shield_grip_local
			_shield_node.global_transform = far_placed
		_limit_shield_travel()
		return
	_limit_shield_travel()
	var placed: Transform3D = _shield_node.global_transform
	var grip_world: Vector3 = placed * _shield_grip_local
	var left_hand: int = _skeleton.find_bone("LeftHand")
	var upper: int = _skeleton.find_bone("LeftUpperArm")
	if left_hand < 0 or upper < 0:
		return
	var lower: int = _skeleton.find_bone("LeftLowerArm")
	if lower < 0:
		return
	var to_world: Transform3D = _skeleton.global_transform
	var shoulder: Vector3 = to_world * _skeleton.get_bone_global_pose(upper).origin
	var elbow: Vector3 = to_world * _skeleton.get_bone_global_pose(lower).origin
	var wrist0: Vector3 = to_world * _skeleton.get_bone_global_pose(left_hand).origin
	var upper_length: float = shoulder.distance_to(elbow)
	var lower_length: float = elbow.distance_to(wrist0)
	var normal: Vector3 = placed.basis.z
	var bar: Vector3 = placed.basis.x
	var fist: Vector3 = _grip_profile.fist_centre
	# Where the elbow of a shield arm goes: behind, outside and a little down, in the frame of the soldier (x right, y up, z back). The animation has it
	# behind and inside, at the back of the trunk (the shield was strapped on the forearm), which hid the upper arm behind the shoulder.
	var carry_blend: float = _carry_weight * _carry_weight * (3.0 - 2.0 * _carry_weight)
	var clip_pole: Vector3 = (global_basis * _grip_profile.shield_elbow_pole_raised.lerp(_grip_profile.shield_elbow_pole, carry_blend)).normalized()
	var hint: Vector3 = clip_pole
	var forearm: Vector3 = (grip_world - shoulder).normalized()
	var across: Vector3 = Vector3.RIGHT
	var hand_basis: Basis = Basis.IDENTITY
	var skew: float = sin(deg_to_rad(_grip_profile.grip_skew_degrees))
	var last_turn: float = _elbow_turn
	# The bar behind the shield is along the x axis of the face; the hand closes on it with its x axis (the palm, z, turned towards the face, the
	# fingers, y, along the forearm). The fist closes round the bar when the forearm is square to it (the wrist gives `grip_skew_degrees` at most):
	# of the two-bone arm reaching the wrist, the elbow lies on a circle round the line shoulder-wrist, and it is put on the point of that circle
	# nearest to the elbow of the soldier (`shield_elbow_pole`) where the forearm is square enough (`ArmReach.elbow_turn`): never on the other side of the body, never
	# folded into the shoulder, whatever the height and the turn of the shield.
	for round_number: int in 3:
		across = bar if bar.cross(forearm).dot(normal) >= 0.0 else -bar
		hand_basis = ArmReach.straight_hand(forearm, across, to_world.basis * _skeleton.get_bone_global_pose(left_hand).basis)
		var wrist: Vector3 = grip_world - hand_basis * fist
		var axis: Vector3 = wrist - shoulder
		var reach_length: float = minf(axis.length(), upper_length + lower_length - 0.001)
		axis = axis.normalized()
		var along: float = (reach_length * reach_length + upper_length * upper_length - lower_length * lower_length) / (2.0 * reach_length)
		var height: float = sqrt(maxf(upper_length * upper_length - along * along, 0.000001))
		var toward: Vector3 = clip_pole - axis * clip_pole.dot(axis)
		if toward.length_squared() < 0.000001:
			toward = Vector3.DOWN - axis * Vector3.DOWN.dot(axis)
		toward = toward.normalized()
		var sideways: Vector3 = axis.cross(toward)
		var turn: float = ArmReach.elbow_turn(wrist - shoulder - axis * along, toward, sideways, height, bar, lower_length, skew)
		# The elbow turns continuously: from one evaluation to the next it moves by at most `elbow_turn_degrees_per_second` (the nearest
		# place of the circle can jump to the other side of it when the target moves, and the arm must not follow the jump).
		var most: float = deg_to_rad(tuning.elbow_turn_degrees_per_second) * _evaluated_delta
		if _elbow_turn_known:
			turn = _elbow_turn + clampf(wrapf(turn - _elbow_turn, -PI, PI), -most, most)
		last_turn = turn
		hint = toward * cos(turn) + sideways * sin(turn)
		var elbow_point: Vector3 = shoulder + axis * along + hint * height
		forearm = (wrist - elbow_point).normalized()
	_elbow_turn = last_turn
	_elbow_turn_known = true
	# A handle the arm cannot reach (the soldier crouches or dodges faster than the shield, which the simulation moves by its own stance, can
	# follow his arm) is not stretched for: the shield is brought towards the shoulder, along the line, until the fist closes on it.
	var wrist_end: Vector3 = grip_world - hand_basis * fist
	var reach_now: float = wrist_end.distance_to(shoulder)
	var reach_most: float = (upper_length + lower_length) * tuning.shield_reach_share
	if reach_now > reach_most:
		var bring: Vector3 = (shoulder - wrist_end).normalized() * (reach_now - reach_most)
		grip_world += bring
		placed.origin += bring
	# One pass: the hand basis and the elbow are worked out above (the fist is then where the wrist is put plus the hand's own offset), the solve
	# turns the elbow out of the trunk and the head only where the body moves hard (dodge, jump, crouch, blow: `_shield_clearance_left`); walking,
	# running and turning keep it out by the pole alone (0.0 cm of penetration, 27 microseconds less per soldier).
	_pose_arm("Left", grip_world - hand_basis * fist, hand_basis, -1.0, Basis.IDENTITY, 1.0, to_world.affine_inverse(), hint, Vector2.ZERO, _shield_clearance_left > 0)
	_skeleton.force_update_all_bone_transforms()
	_shield_node.global_transform = placed


# ---------------------------------------------------------------- sockets

func _build_sockets() -> void:
	# Right hand: the grip, with the greybox sword. The socket origin is the pommel, the blade runs
	# along +Y: guard at grip_length, tip at grip_length + blade_length (the WeaponData geometry).
	_weapon_socket = _make_socket(&"weapon_r", "RightHand", Transform3D(Basis.from_euler(tuning.weapon_rotation_degrees * PI / 180.0), tuning.weapon_offset))
	_sword = SWORD_SCENE.instantiate()
	_sword.visible = show_weapon
	_weapon_socket.add_child(_sword)
	_trace_points = [_sword.get_node("TraceGuard") as Node3D, _sword.get_node("TraceTip") as Node3D]
	_sockets[&"weapon_guard"] = _trace_points[0]
	_sockets[&"weapon_tip"] = _trace_points[1]
	# Left forearm: the shield on the outside of the arm.
	_shield_socket = _make_socket(&"shield_l", "LeftLowerArm", Transform3D(Basis.from_euler(tuning.shield_rotation_degrees * PI / 180.0), tuning.shield_offset))
	_shield_node = SHIELD_SCENE.instantiate()
	ShieldBack.build(_shield_node)
	_shield_node.visible = show_shield
	_shield_node.scale = Vector3(_shield_size.x, _shield_size.y, 1.0)
	_shield_socket.add_child(_shield_node)
	_shield_arm_entry = _socket_bones[&"shield_l"]
	# Eyes: first person camera anchor, on the Neck bone (the Head bone is scaled down in first
	# person). The offset is given in model space from the Head bone at rest.
	var neck: int = _skeleton.find_bone("Neck")
	var head: int = _skeleton.find_bone("Head")
	var neck_rest: Transform3D = _skeleton.get_bone_global_rest(neck)
	var eye_world := Transform3D(Basis.IDENTITY, _skeleton.get_bone_global_rest(head).origin + tuning.eye_offset)
	_make_socket(&"head", "Neck", neck_rest.affine_inverse() * eye_world)


func _make_socket(socket_name: StringName, bone_name: String, local: Transform3D) -> Node3D:
	var socket := Node3D.new()
	socket.name = String(socket_name)
	_skeleton.add_child(socket)
	_sockets[socket_name] = socket
	_socket_bones[socket_name] = [_skeleton.find_bone(bone_name), local]
	return socket


## Puts the sockets on their bones. BoneAttachment3D would follow one frame late, after the
## physics tick that reads the blade: the sockets are placed by hand here.
func _update_sockets(elapsed: float = Unit.TICK_DELTA) -> void:
	var hand_before: Vector3 = _weapon_socket.position
	_place_socket(&"weapon_r")
	_weapon_base = _weapon_socket.transform
	_hand_velocity = (_weapon_socket.position - hand_before) / maxf(elapsed, 0.0001)
	_place_socket(&"shield_l")
	if _lod == 0 or _head_stale: # eyes of the camera: LOD 1 and 2 only refresh them on demand
		_head_stale = false
		_place_socket(&"head")


## The face of a modelled shield is drawn upright: the clip holds the shield wherever the forearm points (a disc does not mind, a pointed shield
## would lie on its side), so the node takes the direction the face looks along (the clip's, or the first person view's), no roll, like the solid
## shield of the simulation (UnitSolid, ProjectileSystem.shield_frame: the up of the face is the up of the world tilted by the pitch). Its centre is
## the centre of the round shield held by the same hand, moved by `hold_offset` (the other grip) turned with the face, the sum the simulation
## makes from the baked blows. The grey disc is round: left as it is.
func _upright_shield(combat: int = Unit.CombatState.IDLE, step: bool = false) -> void:
	if _shield_model == null or _dead or _shield_slung:
		return
	var socket: Transform3D = _shield_socket.global_transform
	if _fp_left > 0.001:
		# First person: the view put the socket where the centre of the face is (`_first_person_shield_transform`), upright already: only the
		# hold offset of this shield (the face is lower than the grip of the round one) goes, as the view lets go of the shield.
		_shield_node.global_transform = Transform3D(socket.basis, socket.origin + socket.basis * (_shield_hold_offset * (1.0 - _fp_left)))
		return
	var normal: Vector3 = (socket.basis * Vector3(0.0, 0.0, 1.0)).normalized()
	# In guard the shield looks where the guard of the simulation has it (ShieldStance.raised_*): the arm that lifts it turns the clip's shield
	# by up to 30 degrees, which the simulation does not do (its solid stays straight, TECH 5.10); the drawn shield follows the solid, by the guard.
	var guard: float = 0.0
	if combat == Unit.CombatState.BLOCK_IMPACT:
		guard = 1.0
	elif combat == Unit.CombatState.BLOCKING:
		guard = clampf(_in_progress, 0.0, 1.0)
	if guard > 0.0 and _unit != null and _unit.solid != null:
		var stance: ShieldStance = _unit.solid.stance
		var yaw: float = deg_to_rad(stance.raised_yaw_degrees)
		var pitch: float = deg_to_rad(stance.raised_pitch_degrees)
		# The unit frame has z forward and a yaw to the left; the node has -z forward: the face of the solid looks along (-sin yaw, sin pitch, cos yaw)
		# in the frame of the unit with the z flipped.
		var wanted_local := Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
		var wanted: Vector3 = (global_basis * wanted_local).normalized()
		normal = normal.slerp(wanted, guard * guard * (3.0 - 2.0 * guard)).normalized()
	var across: Vector3 = Vector3.UP.cross(normal)
	if across.length_squared() < 0.0001:
		return
	across = across.normalized()
	var upright := Basis(across, normal.cross(across), normal)
	var placed := Transform3D(upright, socket.origin + upright * _shield_hold_offset)
	# Walking, running, turning, standing: the shield is carried, not swung. The clip swings the forearm with the stride (the shield swept arcs of
	# 40 cm and 40 degrees and jumped 20 cm in a turn), a man who carries a shield holds it steady against his left flank: it is drawn where the
	# solid of the simulation has it (the carry stance), moved with the trunk by what the stride adds to it (`_carried_shield_pose`).
	var carried: float = _step_carry_weight(combat) if step else _carry_weight
	if carried > 0.0 and _unit != null and _unit.solid != null:
		placed = placed.interpolate_with(_carried_shield_pose(step, _is_carrying(combat)), carried * carried * (3.0 - 2.0 * carried))
	_shield_node.global_transform = placed


## The states in which the simulation has the shield in its carry stance (`UnitSolid._aim`: idle, walking, dodging, staggered; crouched it is lower).
static func _is_carrying(combat: int) -> bool:
	return combat == Unit.CombatState.IDLE or combat == Unit.CombatState.DODGING or combat == Unit.CombatState.STAGGERED


## How much of the shield is drawn as carried (1) rather than as the clip has it (0): it rises in `carry_rise_seconds` once the soldier is only
## carrying it (no blow, guard, dodge or stagger) and falls in `carry_fall_seconds` when he does something with it.
func _step_carry_weight(combat: int) -> float:
	var wanted: float = 1.0 if _is_carrying(combat) and _lod == 0 else 0.0 # far from the camera the arm is not solved: the shield stays on the forearm, where the clip has it
	var seconds: float = tuning.carry_rise_seconds if wanted > _carry_weight else tuning.carry_fall_seconds
	_carry_weight = move_toward(_carry_weight, wanted, _evaluated_delta / seconds)
	return _carry_weight


## The shield of the carry stance of the solid (the face centre and the way the face looks, in the frame of the unit), moved by what the trunk
## does at the rhythm of the stride: the trunk (UpperChest) against its own mean pose, high-passed and limited.
func _carried_shield_pose(step: bool, idle: bool) -> Transform3D:
	if (idle and step) or not _carry_base_valid:
		# Only while he carries it (not in a blow, where the solid heads for the baked pose of the animation: the bake would feed itself).
		var frame: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO]
		ProjectileSystem.shield_frame(_unit.solid, frame)
		var normal: Vector3 = frame[3].normalized()
		var across: Vector3 = Vector3.UP.cross(normal).normalized()
		var base := Transform3D(Basis(across, normal.cross(across), normal), frame[0])
		if _carry_base_valid:
			# The solid moves by its own stance (`move_per_tick`) when the soldier crouches or stands up: the trunk's follow comes on top of that only once it stops.
			var moving: bool = base.origin.distance_to(_carry_base.origin) > tuning.carry_follow_still_metres
			_carry_follow = move_toward(_carry_follow, 0.0 if moving else 1.0, _evaluated_delta / (tuning.carry_follow_fall_seconds if moving else tuning.carry_follow_rise_seconds))
		_carry_base = base
		_carry_base_valid = true
	var in_unit: Transform3D = _carry_base
	var unit_frame: Transform3D = _unit.global_transform
	var chest: int = _skeleton.find_bone("UpperChest")
	if chest >= 0:
		var now: Transform3D = unit_frame.affine_inverse() * _skeleton.global_transform * _skeleton.get_bone_global_pose(chest)
		if not _chest_mean_valid:
			_chest_mean = now
			_chest_mean_valid = true
		if step:
			var keep: float = 1.0 - exp(-_evaluated_delta / tuning.carry_mean_seconds)
			_chest_mean = Transform3D(_chest_mean.basis.get_rotation_quaternion().slerp(now.basis.get_rotation_quaternion(), keep), _chest_mean.origin.lerp(now.origin, keep))
		var move: Vector3 = (now.origin - _chest_mean.origin).limit_length(tuning.carry_follow_metres * _carry_follow)
		var turn: Quaternion = now.basis.get_rotation_quaternion() * _chest_mean.basis.get_rotation_quaternion().inverse()
		turn = turn.normalized()
		if turn.w < 0.0:
			turn = -turn # the short way round
		var angle: float = turn.get_angle()
		if angle > 0.0001:
			var limited: float = minf(angle, deg_to_rad(tuning.carry_follow_degrees * _carry_follow))
			turn = Quaternion(turn.get_axis().normalized(), limited)
		var rotation := Basis(turn)
		in_unit = Transform3D(rotation * in_unit.basis, _chest_mean.origin + rotation * (in_unit.origin - _chest_mean.origin) + move)
	return unit_frame * in_unit


func _place_socket(socket_name: StringName) -> void:
	var entry: Array = _socket_bones[socket_name]
	var pose: Transform3D = _skeleton.get_bone_global_pose(entry[0])
	var placed: Transform3D = pose * (entry[1] as Transform3D)
	(_sockets[socket_name] as Node3D).transform = _unscaled(placed)


## The transform of a socket (a child of the skeleton) that has the position of `placed` and a world scale of exactly 1: a taller or a shorter soldier (the model
## is scaled by his height, `SoldierBody`) holds the same sword, the same shield, with the hand where it is on his body.
func _unscaled(placed: Transform3D) -> Transform3D:
	var factor: float = _model.scale.x
	if is_equal_approx(factor, 1.0):
		return placed
	return Transform3D(placed.basis.scaled(Vector3.ONE / factor), placed.origin)


## The `head` socket is the eye point of the first person camera, not the head bone: it keeps the
## height and the heading of the neck but never leaves a cylinder of `eye_max_offset` around the
## axis of the unit's capsule, whatever the animation does with the upper body (a lunge, a dodge,
## a fall), so the camera does not go through a wall the capsule stands against. The head bone and
## the head hit zone stay free. A dead unit is not limited: its camera follows the falling head. Call
## after the pivot lean is applied (it moves the skeleton).
func _stabilize_eyes() -> void:
	if _dead:
		return # a dying player's camera goes where the head goes (the body has left the capsule's axis)
	var eyes: Node3D = _sockets[&"head"]
	var origin: Vector3 = eyes.global_position
	var axis: Vector3 = global_position
	var flat := Vector2(origin.x - axis.x, origin.z - axis.z)
	if flat.length_squared() > tuning.eye_max_offset * tuning.eye_max_offset:
		flat = flat.limit_length(tuning.eye_max_offset)
		eyes.global_position = Vector3(axis.x + flat.x, origin.y, axis.z + flat.y)


func _update_weapon_socket() -> void:
	var entry: Array = _socket_bones[&"weapon_r"]
	_weapon_socket.transform = _unscaled(_skeleton.get_bone_global_pose(entry[0]) * (entry[1] as Transform3D))


## Sizes the sword from the weapon data (node transforms: the meshes are shared resources).
## Sizes the shield from its data (the shield model is a disc of 1 m).
func _set_shield(width: float, height: float) -> void:
	if width > 0.0 and height > 0.0:
		_shield_size = Vector2(width, height)
		_shield_node.scale = Vector3(width, height, 1.0)


## Puts the sword of model `id` in the hand in place of the one it holds (`&""`: the grey box sword). The model keeps the origin of the socket
## at its pommel, moved along the blade so that its `Grip` is where the grip of the grey sword was (tuning.weapon_hold_along): the hand does not
## move, the guard and the tip are the `TraceGuard` and `TraceTip` markers of the model.
func _use_sword(id: StringName) -> void:
	if _sword != null and id == _sword_id:
		return
	var fresh: Node3D = null
	if id != &"":
		var model := WeaponModel.instantiate_for_unit(id)
		if model == null:
			push_error("UnitVisual: no model '%s' for the sword: the grey sword stays" % id)
			return
		var grip := model.marker(&"Grip")
		model.position = Vector3(0.0, tuning.weapon_hold_along - (grip.position.y if grip != null else tuning.weapon_hold_along), 0.0)
		fresh = model
	else:
		fresh = SWORD_SCENE.instantiate()
	if _sword != null:
		fresh.visible = _sword.visible
		_weapon_socket.remove_child(_sword)
		_sword.free()
	else:
		fresh.visible = show_weapon
	_weapon_socket.add_child(fresh)
	_sword = fresh
	_sword_id = id
	_trace_points = [_sword.get_node("TraceGuard") as Node3D, _sword.get_node("TraceTip") as Node3D]
	_sockets[&"weapon_guard"] = _trace_points[0]
	_sockets[&"weapon_tip"] = _trace_points[1]


## Puts the shield of `data` on the forearm: the modelled one (held by its `Grip`, see tuning.shield_hold_point) or the grey disc (no `model_id`).
func _use_shield(data: ShieldData) -> void:
	if _shield_node != null and data.model_id == _shield_id:
		if data.model_id == &"":
			_set_shield(data.width, data.height)
		return
	var fresh: Node3D = null
	var model: WeaponModel = null
	if data.model_id != &"":
		model = WeaponModel.instantiate_for_unit(data.model_id)
		if model == null:
			push_error("UnitVisual: no model '%s' for the shield: the grey disc stays" % data.model_id)
			return
		var grip := model.marker(&"Grip")
		model.position = -data.face_in_model
		_shield_grip_local = (grip.position if grip != null else tuning.shield_hold_point) - data.face_in_model
		fresh = Node3D.new()
		fresh.name = "ShieldFace"
		# Placed every tick by `_upright_shield` (the centre of the face, upright, where the simulation has it).
		fresh.add_child(model)
	else:
		fresh = SHIELD_SCENE.instantiate()
		ShieldBack.build(fresh)
		fresh.scale = Vector3(data.width, data.height, 1.0)
	if _shield_node != null:
		fresh.visible = _shield_node.visible
		_shield_socket.remove_child(_shield_node)
		_shield_node.free()
	_shield_socket.add_child(fresh)
	_shield_socket.move_child(fresh, 0)
	_shield_node = fresh
	_shield_model = model
	_shield_id = data.model_id
	_shield_size = Vector2(data.width, data.height)
	_shield_hold_offset = data.hold_offset if model != null else Vector3.ZERO


func _set_blade(grip: float, blade: float) -> void:
	DroppedGear.fit_sword(_sword, grip, blade, _trace_points)


## Socket node by name: `weapon_r` (right hand, origin at the pommel), `shield_l` (left forearm),
## `head` (eyes). Also `weapon_guard` and `weapon_tip`. Null when unknown. Their transforms are
## up to date as soon as `advance_pose()` returns.
func get_socket(socket_name: StringName) -> Node3D:
	return _sockets.get(socket_name) as Node3D


## Guard and tip of the blade, tracked by the weapon traces.
func weapon_trace_points() -> Array[Node3D]:
	return _trace_points


## `count` blades between the pose of the previous tick and the pose of this one, as world positions
## [guard, tip] x count, oldest first, the final pose excluded (that one is `weapon_trace_points()`).
## This is the optional interface of the weapon trace (docs/TECH.md §5.1): the swept blade follows the
## real arc of the clip instead of a straight interpolation. Only while the swing is ACTIVE and the
## pose was evaluated this tick (animation LOD 0); empty otherwise (the unit then interpolates). The
## clip is sampled again between the two times and put back, so this costs a few tree evaluations
## per swinging unit, once per tick.
func weapon_blade_samples(count: int) -> PackedVector3Array:
	var samples := PackedVector3Array()
	var guard_local: Vector3 = _trace_points[0].position
	var tip_local: Vector3 = _trace_points[1].position
	for frame: Transform3D in weapon_blade_frames(count):
		samples.append(frame * guard_local)
		samples.append(frame * tip_local)
	return samples


## The world transform of the weapon (origin at the pommel, blade along +Y, edges along the local X) at `count` instants between the
## previous tick's pose and this one, the final pose excluded, oldest first: what `weapon_blade_samples` and the bake of the blows
## (tools/bake_blades.gd) are made of. Same conditions as `weapon_blade_samples`: only while the swing is ACTIVE at animation level 0.
func weapon_blade_frames(count: int) -> Array[Transform3D]:
	var frames: Array[Transform3D] = []
	if count < 1 or _sample_state == &"" or _blade_from < 0.0 or _blade_from >= _sample_to:
		return frames
	var seek: StringName = UnitAnimationTree.seek_path(_sample_state)
	# Every advance of the tree puts back the pose of the clips on every bone it animates: the fingers
	# (grip) and the arms the first person view poses are not its own, so they are saved here and
	# restored with the pose of the tick (a fist opened and a forearm jumping during every swing).
	var kept_bones: PackedInt32Array = _bones_outside_the_tree()
	var kept: Array[Quaternion] = []
	for bone: int in kept_bones:
		kept.append(_skeleton.get_bone_pose_rotation(bone))
	for k: int in range(1, count + 1):
		_tree.set(seek, lerpf(_blade_from, _sample_to, float(k) / float(count + 1)))
		_tree.advance(0.0)
		if _twist.active:
			_skeleton.advance(0.0)
		_update_weapon_socket()
		# The blade in the unit's space, carried by the unit's place between the two ticks.
		var in_unit: Transform3D = global_transform.affine_inverse() * _weapon_socket.global_transform
		frames.append(_global_before.interpolate_with(global_transform, float(k) / float(count + 1)) * in_unit * _sword.transform)
	_tree.set(seek, _sample_to)
	_tree.advance(0.0)
	if _twist.active:
		_skeleton.advance(0.0)
	for i: int in kept_bones.size():
		_skeleton.set_bone_pose_rotation(kept_bones[i], kept[i])
	_skeleton.force_update_all_bone_transforms()
	_update_weapon_socket()
	return frames


## Bones whose pose is not the tree's: the fingers (`hands_grip`) and, while the first person view
## holds an arm, that arm. Cached: the finger list is the same for every evaluation.
func _bones_outside_the_tree() -> PackedInt32Array:
	if _grip_bones.is_empty():
		var clip: Animation = _library.get_animation(HANDS_CLIP)
		for i: int in clip.get_track_count():
			var bone: int = _skeleton.find_bone(str(clip.track_get_path(i)).get_slice(":", 1))
			if bone >= 0 and clip.track_get_type(i) == Animation.TYPE_ROTATION_3D:
				_grip_bones.append(bone)
	var bones: PackedInt32Array = _grip_bones.duplicate()
	if _fp_right > 0.001:
		bones.append_array(ArmReach.bones_of(_skeleton, "Right"))
	if _fp_left > 0.001:
		bones.append_array(ArmReach.bones_of(_skeleton, "Left"))
	return bones


## Bone name -> hit zone (`Unit.Zone` value).
func hitbox_bones() -> Dictionary:
	return HumanoidHitZones.zone_by_bone(tuning.hit_zones)


## The `Hitbox` areas on collision layer 4 (built at bind, or on first call).
func create_hitboxes() -> Array[Hitbox]:
	if _zones.nodes.is_empty():
		_zones.model_scale = _model.scale.x
		_zones.build(_skeleton, tuning.hit_zones, _unit)
	return _zones.nodes


## First person: the head is scaled away (the arms and the weapon stay in view) and the `head`
## socket, on the Neck, stays where the eyes are.
func is_first_person() -> bool:
	return _first_person


func set_first_person(enabled: bool) -> void:
	_first_person = enabled
	_head_stale = true
	_apply_head_scale()
	_apply_proximity_fade()


## Third person, aiming a bow or a crossbow: the camera sits over the right shoulder, beside the head (UnitCameraRig, aim_shoulder_offset),
## and the shield slung on the back becomes see-through (see `_slung_opacity_target`). The head is NOT touched: it stays full size,
## opaque and undithered (the developer refused a shrunk, see-through or faded head on 15/12/2026, "la tête est rentrée dans le
## corps"); the camera is placed so that it never covers the reticle (test_phase2b_aim_camera). Only the unit the camera follows
## is ever called with `true`.
func set_aim_view(enabled: bool) -> void:
	if enabled == _aim_view:
		return
	_aim_view = enabled
	_retarget_slung_fade()


## The camera must never end up inside a body: the body and the gear dissolve below a distance from the
## camera (ProximityFade). The unit the camera looks through has its own, larger distances for the body
## (its shoulders and upper arms are right behind the lens during a blow) and smaller for the gear.
func _apply_proximity_fade() -> void:
	if _skeleton == null:
		return
	var body: Vector2 = Vector2(tuning.own_body_fade_min_distance, tuning.own_body_fade_max_distance) if _first_person \
			else Vector2(tuning.fade_min_distance, tuning.fade_max_distance)
	var gear: Vector2 = Vector2(tuning.own_gear_fade_min_distance, tuning.own_gear_fade_max_distance) if _first_person \
			else Vector2(tuning.fade_min_distance, tuning.fade_max_distance)
	ProximityFade.apply(_skeleton, body.x, body.y)
	ProximityFade.apply(_weapon_socket, gear.x, gear.y)
	ProximityFade.apply(_shield_socket, gear.x, gear.y)
	if _first_person and tuning.own_shield_overdraw:
		_overdraw_own_gear()
	# The fade above put the shared materials back on the shield: the opacity of the aim goes on top again.
	if _slung_opacity < 1.0:
		_apply_slung_opacity()


## The opacity the slung shield goes towards: the tuned opacity while the view aims over the shoulder and the shield is on the
## back, 1 otherwise (the shield on the forearm and the first person never change: `_aim_view` is third person only).
func _slung_opacity_target() -> float:
	return tuning.aimed_slung_shield_opacity if (_aim_view and _shield_slung) else 1.0


## The view starts or stops aiming, or the shield changes place: the opacity goes towards its new target in `_process`
## (at once when the tuned time is 0).
func _retarget_slung_fade() -> void:
	if _shield_node == null or is_equal_approx(_slung_opacity, _slung_opacity_target()):
		return
	if tuning.slung_shield_fade_seconds <= 0.0:
		_slung_opacity = _slung_opacity_target()
		_apply_slung_opacity()
	else:
		set_process(true)


## One step of the fade of the slung shield, `delta` seconds long. Returns true while it is not at its target.
func _step_slung_fade(delta: float) -> bool:
	var target: float = _slung_opacity_target()
	if is_equal_approx(_slung_opacity, target):
		return false
	var full_swing: float = 1.0 - clampf(tuning.aimed_slung_shield_opacity, 0.0, 1.0)
	var speed: float = full_swing / maxf(tuning.slung_shield_fade_seconds, 0.001)
	_slung_opacity = move_toward(_slung_opacity, target, maxf(speed, 0.001) * delta)
	_apply_slung_opacity()
	return not is_equal_approx(_slung_opacity, target)


func _apply_slung_opacity() -> void:
	if _shield_node != null:
		DitherFade.apply(_shield_node, _slung_opacity, _dither_variants)


## The shield and the sword of the player drawn over the world (no depth test, late in the draw order),
## so that nothing of the opponent shows through the shield or in front of it, and the blade is never
## hidden by the shield. Each surface gets a material of its own (the shared ones stay depth tested for
## everyone else); `set_first_person(false)` puts the shared ones back.
func _overdraw_own_gear() -> void:
	# Without a depth test the draw order is all there is. The player looks at the back of the shield (its
	# front, +Z of the model, faces away), so what lies furthest along +Z (boss, then face) is drawn first
	# and the rim, which sits behind the face, last.
	var used: Dictionary = {}
	var order: int = tuning.own_shield_render_priority
	order = _overdraw_parts(_shield_node, func(a: MeshInstance3D, b: MeshInstance3D) -> bool: return a.position.z > b.position.z,
			order, tuning.own_shield_unshaded, used, tuning.own_shield_fill)
	# The sword is drawn after the shield: from behind, the blade is furthest along +Y, the pommel nearest.
	_overdraw_parts(_sword, func(a: MeshInstance3D, b: MeshInstance3D) -> bool: return a.position.y > b.position.y,
			order, false, used)
	_overdraw_cache = used # what is no longer shown is let go


## Gives the surfaces of `gear` an overdrawn copy, `first_priority` for the first part, one more each.
## `unshaded`: the copy ignores the lights (see UnitVisualTuning.own_shield_unshaded); `fill`: it glows with
## its own colour by this much (see own_shield_fill). Returns the next free priority.
func _overdraw_parts(gear: Node3D, before: Callable, first_priority: int, unshaded: bool, used: Dictionary, fill: float = 0.0) -> int:
	var parts: Array[MeshInstance3D] = []
	for node: Node in gear.find_children("*", "MeshInstance3D", true, false):
		if (node as MeshInstance3D).mesh != null:
			parts.append(node as MeshInstance3D)
	parts.sort_custom(before)
	var order: int = first_priority
	for mesh_instance: MeshInstance3D in parts:
		for surface: int in mesh_instance.mesh.get_surface_count():
			var weapon_shader := mesh_instance.get_active_material(surface) as ShaderMaterial
			if weapon_shader != null:
				# A modelled weapon: its own copy of the shader draws without a depth test, at this draw order (WeaponOverdraw).
				var shader_key: Array = [weapon_shader, order]
				var shader_own := _overdraw_cache.get(shader_key) as ShaderMaterial
				if shader_own == null:
					shader_own = WeaponOverdraw.variant(weapon_shader, clampi(order, -128, 127))
				used[shader_key] = shader_own
				mesh_instance.set_surface_override_material(surface, shader_own)
				order += 1
				continue
			var shown := mesh_instance.get_active_material(surface) as BaseMaterial3D
			if shown == null:
				continue
			# The material shown (a shared, already faded copy) has one overdrawn copy per unit and draw
			# order, made once: the next call (a camera switch, a new army) finds it again.
			var key: Array = [shown, order]
			var own := _overdraw_cache.get(key) as BaseMaterial3D
			if own == null:
				own = shown.duplicate() as BaseMaterial3D
				own.no_depth_test = true
				own.render_priority = clampi(order, -128, 127)
				if unshaded:
					own.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
					own.albedo_color = own.albedo_color * Color(tuning.own_shield_brightness, tuning.own_shield_brightness, tuning.own_shield_brightness, 1.0)
				elif fill > 0.0:
					# Lit, but never dark: the part glows with its own colour (and texture), so that the back of the
					# shield keeps its planks and its straps whichever way the sun and the player's shadow fall.
					own.emission_enabled = true
					own.emission = own.albedo_color
					own.emission_texture = own.albedo_texture
					own.emission_energy_multiplier = fill
				# Whatever is applied next starts again from the material this one was made from.
				own.set_meta(ProximityFade.SOURCE_META, ProximityFade.original_of(shown))
			used[key] = own
			mesh_instance.set_surface_override_material(surface, own)
			order += 1
	return order


## The head is scaled away in first person only (the camera is the eyes). The aim view of the third person never touches it.
func _apply_head_scale() -> void:
	var head: int = _skeleton.find_bone("Head")
	var factor: float = tuning.first_person_head_scale if _first_person else 1.0
	_skeleton.set_bone_pose_scale(head, Vector3.ONE * factor)


## Animation level of detail (docs/TECH.md §3). 0: evaluated every tick. 1: every
## `lod_manual_interval_ticks` ticks, staggered by unit id, no strafe twist, the blade moves in
## steps. 2: pose frozen, nothing evaluated (the death countdown still runs).
func set_animation_lod(level: int) -> void:
	if level == _lod:
		return
	_lod = level
	_slow_travel_until = _tick + tuning.lod_shield_travel_ticks # the shield goes to its other pose slowly
	_pending_ticks = 0
	_dirty = true
	_twist.active = level == 0
	if _ragdoll == Ragdoll.NONE and _corpse != Corpse.DONE:
		_tree.active = level < 2


func get_skeleton() -> Skeleton3D:
	return _skeleton


func get_animation_tree() -> AnimationTree:
	return _tree


## Logical state being played (the V1 list, e.g. "Attack2", "Block"); see UnitAnimationTree.LOGICAL.
func current_state() -> StringName:
	return _state


## The death this unit plays (null while alive), and the facts that decided it.
func death_variant() -> DeathVariant:
	return _variant if _dead else null


## Change of speed the push of the fatal blow gave to the bone it hit, after the cap (m/s).
func impact_speed() -> float:
	return _impact_speed


## The push (N·s) chosen for the fatal blow, before the ragdoll starts (tests).
func death_impulse() -> Vector3:
	return _death_impulse


## Bone the fatal blow hit (empty before a death, or for a death without a blow).
func impact_bone() -> StringName:
	return _impact_bone


func death_facts() -> DeathFacts:
	return _facts


func hit_zones() -> HumanoidHitZones:
	return _zones


# ---------------------------------------------------------------- binding

## Starts reading `unit` (contract: docs/TECH.md §5.1), connects its signals, takes the speeds of
## its UnitStats and the blade of its weapon, and builds the hit zones (before returning, so the
## unit finds them).
func bind_unit(unit: Unit) -> void:
	unbind()
	_unit = unit
	_unit_id = unit.unit_id
	var body := _model as SoldierBody
	if body != null:
		body.setup(body.profile, unit.unit_id, body_seed)
	if _zones != null and _model != null:
		_zones.model_scale = _model.scale.x # a new soldier has another height: the zones stay at the base height (physics shapes cannot be scaled)
	_dead = false
	_died = false
	_corpse = Corpse.ALIVE
	for pair: Array in _signal_table():
		(pair[0] as Signal).connect(pair[1] as Callable)
	var stats := unit.stats
	if stats != null and stats.walk_speed > 0.0:
		_build_tree(stats.walk_speed, stats.run_speed, stats.crouch_speed)
	var equipment := unit.equipment
	var weapon := equipment.weapon
	if weapon != null:
		_weapon_grip = weapon.grip_length
		_weapon_blade = weapon.blade_length
		_use_sword(weapon.model_id)
		if weapon.model_id == &"":
			_set_blade(_weapon_grip, _weapon_blade)
	var shield := equipment.shield
	if shield != null:
		_use_shield(shield)
	create_hitboxes()
	for node: Hitbox in _zones.nodes:
		node.unit = unit
	if _ranged_view == null:
		_ranged_view = RangedView.new()
		add_child(_ranged_view)
		_ranged_view.setup(self, _skeleton)
	_ranged_view.bind(unit)
	if _clash_view == null:
		_clash_view = BladeClashView.new()
		add_child(_clash_view)
	_clash_view.bind(unit)
	apply_army_colors(unit.army_id)
	_dirty = true
	_prime_pose()
	# Sockets last, so the first tick already finds them on their bones (not at the unit's feet).
	_update_sockets()
	_upright_shield()
	_stabilize_eyes()


## Paints the body and the shield face in the colour of `army_id` (the palette's), then puts the
## proximity fade back on top of it. Called by bind_unit with the army of the unit.
func apply_army_colors(army_id: int) -> void:
	if army_palette == null or _skeleton == null:
		return
	var color: Color = army_palette.color_for(army_id)
	var mixes: Array[float] = [army_palette.body_mix, army_palette.joints_mix]
	for node: Node in _skeleton.find_children("*", "MeshInstance3D", false, false):
		var body := node as MeshInstance3D
		if body.mesh == null:
			continue
		for surface: int in body.mesh.get_surface_count():
			var mix: float = mixes[mini(surface, mixes.size() - 1)]
			if body.has_meta(SoldierBody.TINT_META): # the soldier: only the clothes take the colour, not the skin nor the face
				mix = army_palette.body_mix if body.get_meta(SoldierBody.TINT_META) else 0.0
			ArmyTint.paint_surface(body, surface, color, mix)
	if _shield_model != null:
		# The modelled shield: the colours are parameters of this one shield (instance uniforms), no copy of the material.
		_shield_model.set_army(color, army_palette.charge_color_for(army_id), army_palette.charge_cell_for(army_id))
	else:
		var face := _shield_node.get_node_or_null("Face") as MeshInstance3D
		if face != null:
			ArmyTint.paint_surface(face, 0, color, army_palette.shield_mix)
	_apply_proximity_fade()


## Poses the skeleton once from the tree as it stands (idle, time zero), so that the binding pose (a T)
## is never drawn before the first tick. The tree does not move on: the first tick finds it where it was.
func _prime_pose() -> void:
	if not _tree.active:
		return
	_tree.advance(0.0)
	if _twist.active:
		_skeleton.advance(0.0)
	_apply_grip()


func unbind() -> void:
	if _unit == null:
		return
	if is_instance_valid(_unit):
		for pair: Array in _signal_table():
			var unit_signal := pair[0] as Signal
			if unit_signal.is_connected(pair[1] as Callable):
				unit_signal.disconnect(pair[1] as Callable)
	if _ranged_view != null:
		_ranged_view.unbind()
	_unit = null


## [signal of the bound unit, handler] pairs.
func _signal_table() -> Array:
	return [[_unit.jumped, _on_jumped], [_unit.landed, _on_landed], [_unit.hit_received, _on_hit_received],
			[_unit.hit_landed, _on_hit_landed], [_unit.shield_clashed, _on_shield_clashed],
			[_unit.died, _on_died], [_unit.combat_state_changed, _on_combat_state_changed],
			[_unit.attack_started, _on_attack_started], [_unit.attack_upgraded, _on_attack_upgraded],
			[_unit.bind_started, _on_bind_started]]


func _combat_state() -> Unit.CombatState:
	return _unit.combat_state


func _ticks(seconds: float) -> int:
	return maxi(1, ceili(seconds * 60.0 - 0.001))


func _on_jumped() -> void:
	_jump_until = _tick + _ticks(tuning.jump_start_time)
	_land_until = 0
	_dirty = true


func _on_landed(fall_speed: float) -> void:
	_jump_until = 0
	var duration: float = tuning.land_min_time
	if absf(fall_speed) > tuning.land_hard_speed:
		duration *= tuning.land_hard_factor
	_land_until = _tick + _ticks(duration)
	_dirty = true


func _on_attack_started(_kind: Unit.AttackKind, _combo: int) -> void:
	_dirty = true


func _on_attack_upgraded(_kind: Unit.AttackKind) -> void:
	_dirty = true


## Two blades are bound (docs/TECH.md 5.13): the sword hand stays where the blow left it and the blade is held through the
## point of contact, in the frame of the unit (the unit may turn, the pair is pushed apart only when the bind ends).
func _on_bind_started(_other: Unit, point: Vector3) -> void:
	var to_local: Transform3D = _unit.global_transform.affine_inverse()
	_bind_pommel = to_local * _weapon_socket.global_position
	_bind_point = to_local * point
	_dirty = true


func _on_combat_state_changed(state: Unit.CombatState) -> void:
	_dirty = true
	if state == Unit.CombatState.WINDUP:
		_cut_tick = _tick
	if state == Unit.CombatState.DEAD and not _dead:
		_dead = true
		_enter_dead()


## `hit_received` arrives for blocked hits too (info.blocked) and, for the blow that kills, after
## `combat_state_changed(DEAD)` and before `died`: it then still steers the ragdoll push.
func _on_hit_received(info: HitInfo) -> void:
	_dirty = true
	if _dead:
		# The fatal blow steers the push until `died`; any later blow (a corpse struck again) is ignored.
		if _ragdoll == Ragdoll.NONE and not _died:
			_death_impulse = _push_from(info)
		return
	var role: int = HitReactionRule.Role.PARRIED_BY_ME if info.blocked else HitReactionRule.Role.STRUCK
	var reaction: HitReaction = _react(role, info, _away_from_attacker(info), info.direction)
	if info.blocked:
		return # the shield took it: the body only gives (additive push), the clip does not play
	var state_name: String = Unit.CombatState.keys()[_combat_state()]
	if tuning.hit_ignored_states.has(state_name):
		return
	if reaction != null and reaction.clip_state != &"" and UnitAnimationTree.LOGICAL.has(String(reaction.clip_state)):
		_reaction_state = reaction.clip_state
	else:
		_reaction_state = _hit_state(info.direction)
	_reaction_until = _tick + _ticks(tuning.hit_reaction_time)
	_reaction_restart = true


## This unit's blade landed (or was parried): the blade stops at the surface it met, or is thrown back.
func _on_hit_landed(info: HitInfo) -> void:
	if _dead or info.target == null or not is_instance_valid(info.target):
		return
	var role: int = HitReactionRule.Role.MY_BLADE_PARRIED if info.blocked else HitReactionRule.Role.MY_BLADE_LANDED
	# The body is pulled back, away from the target; the blade stops against the target.
	var toward_me: Vector3 = global_position - info.target.global_position
	var reaction: HitReaction = _react(role, info, toward_me, Vector3.ZERO)
	if reaction != null and (reaction.blade_stop_seconds > 0.0 or reaction.blade_rebound > 0.0):
		# The way the blade was travelling (a chop comes down: the blade must stop on the shield, not slide
		# through it, so the height of the blow counts).
		var blow: Vector3 = info.direction
		if blow.length() < 0.1:
			blow = -toward_me
			blow.y = 0.0
		_blade_dir = blow.normalized() if blow.length() > 0.001 else Vector3.ZERO
		_blade_point = info.point if info.point.is_finite() else info.target.global_position + Vector3.UP
		_blade_reaction = reaction
		_blade_start = _tick
		_blade_hold_valid = false
		_hold_turn_valid = false
		_blade_releasing = false
		_blade_last_hold = 1.0
		_blade_released = 0.0
		set_process(true)


func _on_shield_clashed(other: Unit, _point: Vector3, strength: float) -> void:
	if _dead or other == null or not is_instance_valid(other):
		return
	var info := HitInfo.new()
	info.attacker = other
	info.target = _unit
	info.tick = CombatResolver.tick
	_react(HitReactionRule.Role.CLASH, info, global_position - other.global_position, Vector3.ZERO, clampf(strength, 0.3, 1.0))


## Picks the reaction for a blow (or a clash) and starts it: the additive push on the body (not while
## a swing is being prepared or performed: the blade is traced from the pose) and the signal for the
## camera and the sound. Returns the reaction, or null when no rule holds.
func _react(role: int, info: HitInfo, away: Vector3, blade: Vector3, scale: float = 1.0) -> HitReaction:
	if reaction_profile == null:
		return null
	var facts := HitReactionFacts.new()
	facts.role = role
	facts.zone = info.zone
	facts.heavy = reaction_profile.is_heavy(info.damage, info.attack_kind)
	facts.seed_value = hash([_unit_id, info.tick])
	facts.push = reaction_profile.push_direction(blade.normalized(), away)
	if facts.push == Vector3.ZERO:
		facts.push = global_basis * Vector3.BACK
		facts.push.y = 0.0
		facts.push = facts.push.normalized()
	facts.sector = reaction_profile.sector_of(facts.push, _unit.look_yaw)
	var reaction: HitReaction = reaction_profile.choose(facts)
	if reaction == null:
		return null
	var combat: Unit.CombatState = _combat_state()
	var swinging: bool = combat == Unit.CombatState.WINDUP or combat == Unit.CombatState.ACTIVE
	if not swinging and combat != Unit.CombatState.DODGING and (reaction.lean_degrees > 0.0 or reaction.head_degrees > 0.0 or reaction.arm_degrees > 0.0):
		_flinch = reaction
		_flinch_start = _tick
		_flinch_push = facts.push
		_flinch_scale = scale
		var local: Vector3 = _facing_basis().inverse() * facts.push
		_flinch_twist_sign = -clampf(local.x, -1.0, 1.0)
	flinched.emit(reaction, facts.push, scale)
	return reaction


func _on_died(info: HitInfo) -> void:
	_died = true
	if _ranged_view != null:
		_ranged_view.on_died()
	if not _dead:
		_dead = true
		_enter_dead()
	if _ragdoll == Ragdoll.NONE:
		_choose_death(info)
	_drop_gear()


## The sword leaves the hand when the unit dies and falls as a rigid body, with the velocity of the
## blade plus a share of the death push. The shield stays strapped to the forearm: it follows the
## ragdoll (or the death clip) with its bone. Visual only: nothing here touches the simulation.
func _drop_gear() -> void:
	if not show_weapon or not _sword.visible or gear_profile == null:
		return
	var parent: Node = _gear_parent()
	if parent == null:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([_unit_id, gear_profile.seed_salt])
	var launch: Vector3 = _unit_velocity() + (_skeleton.global_basis * _hand_velocity) * gear_profile.hand_velocity_share \
			+ _death_impulse / ragdoll_profile.total_mass() * gear_profile.push_velocity_scale
	var tumble := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)).normalized() * gear_profile.sword_spin
	_dropped.append(DroppedGear.drop_sword(parent, _weapon_socket.global_transform * _sword.transform, _weapon_grip, _weapon_blade, launch, tumble, gear_profile, _sword_id))
	_sword.visible = false


func _gear_parent() -> Node:
	if _unit.get_parent() != null:
		return _unit.get_parent()
	return get_parent()


func _release_gear() -> void:
	for piece: DroppedGear in _dropped:
		if is_instance_valid(piece):
			piece.queue_free()
	_dropped.clear()
	_sword.visible = show_weapon


func _enter_dead() -> void:
	_fp_right = 0.0
	_fp_left = 0.0
	_fp_block = 0.0
	_corpse = Corpse.DYING
	_death_ticks = 0
	_variant = death_profile.fallback_variant()
	_pose_before.clear()
	_pose_now.clear()
	_pose_before_tick = -1
	_pose_now_tick = -1
	_set_threat(false)
	_threat_hold = 0
	_zones.set_active(false) # a corpse is not hit again (the simulation also switches the zones off)
	_dirty = true
	# The simulation stops ticking a corpse once it has settled: the visual finishes its own death
	# (clip, ragdoll, freeze) from its physics process.
	set_physics_process(true)


## Momentum of the fatal blow, always with a horizontal push (a chop from above would only drive
## the body into the floor). The horizontal direction is the one of DeathProfile.push_direction (the
## way from the attacker plus the way the blade travelled). Zero without a blow (`kill()` with no
## info): the body just collapses.
func _push_from(info: HitInfo) -> Vector3:
	if info == null:
		return Vector3.ZERO
	var direction: Vector3 = info.direction.normalized()
	var flat: Vector3 = death_profile.push_direction(direction, _away_from_attacker(info))
	var flat_length: float = Vector3(direction.x, 0.0, direction.z).length()
	if flat == Vector3.ZERO:
		# Neither an attacker nor a sweep: the way the unit was facing.
		flat = global_basis * Vector3.FORWARD
		flat.y = 0.0
		flat = flat.normalized()
		flat_length = 0.0
	var share: float = tuning.ragdoll_min_horizontal
	var horizontal: Vector3 = flat * maxf(flat_length, share)
	var vertical: float = maxf(direction.y, -0.2) * (1.0 if flat_length >= share else 0.4)
	return (horizontal + Vector3.UP * vertical).normalized() * tuning.ragdoll_impulse


## The way from the attacker to this unit, or zero when the attacker is not known.
func _away_from_attacker(info: HitInfo) -> Vector3:
	if info.attacker != null and is_instance_valid(info.attacker):
		return global_position - info.attacker.global_position
	return Vector3.ZERO


# ---------------------------------------------------------------- how it dies

## Picks the death from the fatal blow and the state of the victim, and aims the push. Deterministic: the
## same blow on the same unit always gives the same death (docs/TECH.md §5.2).
func _choose_death(info: HitInfo) -> void:
	_facts = _gather_death_facts(info)
	_variant = death_profile.choose(_facts)
	_death_impulse = death_profile.varied_push(_push_from(info), _facts.seed_value) * _variant.push_scale
	_locate_impact(info)
	if _state == &"Death":
		_death_restart = true # the fallback clip already started: play the chosen one from its first frame
	_dirty = true


func _gather_death_facts(info: HitInfo) -> DeathFacts:
	var facts := DeathFacts.new()
	facts.has_blow = info != null
	var tick_of_blow: int = info.tick if info != null else 0
	facts.seed_value = hash([_unit_id, tick_of_blow])
	if info == null:
		return facts
	facts.zone = info.zone
	facts.damage = info.damage
	facts.heavy = death_profile.is_heavy(facts.damage, info.attack_kind)
	facts.push = death_profile.push_direction(info.direction.normalized(), _away_from_attacker(info))
	if facts.push != Vector3.ZERO:
		facts.sector = death_profile.sector_of(facts.push, _unit.look_yaw)
	facts.moving = _horizontal_velocity().length() >= death_profile.run_speed
	return facts


## The bone the blow hit and where on it, from the world point of the impact (the pose is still the
## living one: the ragdoll has not started). Without a point, the first bone of the hit zone.
func _locate_impact(info: HitInfo) -> void:
	_impact_bone = &""
	_impact_local = Vector3.ZERO
	if info == null:
		return
	if info.point.is_finite():
		var local_point: Vector3 = _skeleton.global_transform.affine_inverse() * info.point
		var best: float = INF
		for body: RagdollBodyData in ragdoll_profile.bodies:
			var bone: int = _skeleton.find_bone(String(body.bone))
			if bone < 0:
				continue
			var from: Vector3 = _skeleton.get_bone_global_pose(bone).origin
			var length: float = UnitRagdoll.body_length(_skeleton, bone, body)
			var to: Vector3 = _skeleton.get_bone_global_pose(bone) * Vector3(0.0, length, 0.0)
			var closest: Vector3 = Geometry3D.get_closest_point_to_segment(local_point, from, to)
			var distance: float = closest.distance_to(local_point) - body.radius
			if distance < best:
				best = distance
				_impact_bone = body.bone
				# On the surface of the body: a point far from the bone would give the push an arm of
				# lever that no blow has.
				var on_surface: Vector3 = closest + (local_point - closest).limit_length(body.radius)
				_impact_local = _skeleton.get_bone_global_pose(bone).affine_inverse() * on_surface
		return
	for data: HitZoneData in tuning.hit_zones:
		if data.zone == info.zone:
			_impact_bone = data.bone
			_impact_local = Vector3(0.0, 0.1, 0.0)
			return


## Hit reaction for a blow travelling along `direction` (world space): front, back, sides.
func _hit_state(direction: Vector3) -> StringName:
	if direction.length() < 0.01:
		return &"HitFront"
	var local: Vector3 = _facing_basis().inverse() * (-direction.normalized())
	# local points to where the blow comes from; the unit looks along -Z.
	if absf(local.z) >= absf(local.x):
		return &"HitFront" if local.z < 0.0 else &"HitBack"
	return &"HitRight" if local.x > 0.0 else &"HitLeft"


func _facing_basis() -> Basis:
	return Basis(Vector3.UP, _unit.look_yaw)


# ---------------------------------------------------------------- per tick

func _physics_process(_delta: float) -> void:
	if _externally_driven:
		# Driven by the unit while it lives. A dead body is no longer ticked for long (the unit
		# settles after `corpse_settle_ticks`), but its ragdoll and its death clip must go on to the
		# end: the visual steps itself, except in a frame where the unit already did.
		if not _dead or _corpse == Corpse.DONE or _ragdoll == Ragdoll.FROZEN:
			set_physics_process(false)
			return
		if _advanced_frame == Engine.get_physics_frames():
			return
	_step()


## Called by the unit at the end of every tick (and by anything that ticks the visual itself).
## When it returns the pose, the sockets, the trace points and the hit zones are those of the tick.
func advance_pose() -> void:
	if not _externally_driven:
		_externally_driven = true
		set_physics_process(_dead)
	_advanced_frame = Engine.get_physics_frames()
	_step()


func _step() -> void:
	_tick += 1
	if _blade_shifted:
		# The blade stop and rebound are drawn per frame by _process; whatever the animation level (a pose
		# evaluated one tick in four, or never), the simulation reads the blade of the pose, not the shifted one.
		_unshift_blade()
		_blade_shifted = false
	if _ragdoll != Ragdoll.NONE:
		_ragdoll_step()
		return
	if _unit == null or not is_instance_valid(_unit):
		return
	_sample_state = &""
	var combat := _combat_state()
	_track_threat(combat)
	if combat == Unit.CombatState.WINDUP or combat == Unit.CombatState.ACTIVE:
		_global_before = _global_now if _global_tracked else global_transform
		_global_now = global_transform
		_global_tracked = true
	else:
		_global_tracked = false
	if _corpse != Corpse.ALIVE:
		_death_step()
		if _corpse == Corpse.DONE or _ragdoll != Ragdoll.NONE:
			return
	if _lod >= 2:
		# The pose is frozen, but the unit stays hittable next to a blade: its zones wake up where
		# the frozen pose has them.
		if _unit != null and not _dead and (not UnitThreats.attackers.is_empty() or _zones.active):
			_update_zones()
		return
	_pending_ticks += 1
	if _lod == 1 and not _dirty and (_tick + _unit_id) % maxi(tuning.lod_manual_interval_ticks, 1) != 0:
		return
	_evaluate(combat)


## Registers the bound unit as somebody who can hit the units next to it. The real `Unit` does it
## itself (whatever its visual); this covers a unit that is not ticked by `Unit.simulate_tick()`
## (the tests' `FakeUnit`, tools).
func _track_threat(combat: Unit.CombatState) -> void:
	_set_threat((combat == Unit.CombatState.WINDUP or combat == Unit.CombatState.ACTIVE) and not _dead)


func _set_threat(threatening: bool) -> void:
	UnitThreats.set_threat(_unit, threatening)


## Reads what the evaluation needs from the unit, once.
func _pull() -> void:
	var unit := _unit
	_in_velocity = unit.velocity
	_in_velocity.y = 0.0
	_in_yaw = unit.look_yaw
	_in_pitch = unit.look_pitch
	_in_progress = unit.state_progress
	_in_kind = unit.attack_kind
	_in_combo = unit.combo_index
	_in_crouch = unit.is_crouching
	_in_sprint = unit.is_sprinting
	_in_floor = unit.locomotion.on_floor()


func _evaluate(combat: Unit.CombatState) -> void:
	_pull()
	var delta: float = Unit.TICK_DELTA * _pending_ticks
	_pending_ticks = 0
	_dirty = false
	var state: StringName = _desired_state(combat)
	var restart: bool = (_reaction_restart and state == _reaction_state) or (_death_restart and state == &"Death")
	_reaction_restart = false
	_death_restart = false
	if state != _state or restart or not _playback.is_playing():
		_enter_state(state, restart)
	var seek_time: float = _drive_parameters(state, combat, delta)
	if combat == Unit.CombatState.ACTIVE and _lod == 0 and UnitAnimationTree.SEEK_STATES.has(state):
		_sample_state = state
		_sample_to = seek_time
	_tree.advance(delta)
	if _twist.active:
		_skeleton.advance(0.0) # runs the strafe twist and settles the bone poses
	_apply_grip() # the mixer puts the fingers back to their rest pose at every advance
	# The hit zones follow the pose of the animation, never the arms the first person view places
	# in front of the camera: whatever the camera mode, the same unit has the same zones (multiplayer).
	_update_zones()
	_apply_flinch(combat)
	_apply_guard_lift(state, combat)
	_apply_sword_ward(combat, delta)
	var view_active: bool = _drive_first_person(combat, delta)
	_evaluated_delta = delta
	_clearance = []
	if _ranged_view != null:
		_ranged_view.update(delta)
	_update_sockets(delta)
	if view_active:
		_place_first_person_shield()
	_apply_shakes(state, combat)
	_upright_shield(combat, true)
	_step_shield_clearance(combat)
	_hold_shield_grip()
	_stabilize_eyes()
	if _dead and _ragdoll == Ragdoll.NONE:
		_record_body_pose()


## Moves the tree to a logical state: the pick of its machine state, then the machine state itself
## (cross-fade through the graph). `restart` plays the same clip again (a second hit).
func _enter_state(state: StringName, restart: bool) -> void:
	var machine_name: StringName = UnitAnimationTree.machine_state(state)
	var pick: String = UnitAnimationTree.pick_of(state)
	if state == &"Death" and _variant != null:
		pick = String(_variant.clip)
	if pick != "":
		_tree.set(UnitAnimationTree.pick_path(machine_name), pick) # not cached: the same pick again restarts it
	if machine_name != _machine or not _playback.is_playing():
		_playback.travel(machine_name)
	elif restart:
		_playback.start(machine_name, true)
	_machine = machine_name
	_state = state


func _desired_state(combat: Unit.CombatState) -> StringName:
	if _dead:
		return &"Death"
	var progress: float = _in_progress
	var kind: int = _in_kind
	match combat:
		Unit.CombatState.WINDUP:
			_reaction_until = 0
			if kind == Unit.AttackKind.HEAVY:
				return &"HeavyHold" if progress >= 0.999 else &"HeavyCharge"
			return _light_state()
		Unit.CombatState.ACTIVE, Unit.CombatState.RECOVERY:
			_reaction_until = 0
			return &"HeavyStrike" if kind == Unit.AttackKind.HEAVY else _light_state()
		Unit.CombatState.BLOCKING, Unit.CombatState.BLOCK_IMPACT, Unit.CombatState.BOUND:
			_reaction_until = 0
			return &"Block"
		Unit.CombatState.DODGING:
			_reaction_until = 0
			return _dodge_state()
		Unit.CombatState.STAGGERED:
			_reaction_until = 0
			return &"Stunned"
		Unit.CombatState.DEAD:
			return &"Death"
	# IDLE: reactions, air, ground locomotion.
	if _reaction_until > _tick:
		return _reaction_state
	if not _in_floor:
		return &"JumpStart" if _jump_until > _tick else &"Fall"
	var speed: float = _in_velocity.length()
	if _land_until > _tick and speed < tuning.land_cancel_speed:
		return &"Land"
	if _in_crouch:
		return &"Crouch"
	if _is_sprinting(speed):
		return &"Sprint"
	return &"Locomotion"


func _light_state() -> StringName:
	return LIGHT_STATES[clampi(_in_combo, 0, 2)]


func _horizontal_velocity() -> Vector3:
	var velocity: Vector3 = _unit.velocity
	velocity.y = 0.0
	return velocity


func _is_sprinting(speed: float) -> bool:
	return _in_sprint and speed > tuning.idle_speed_threshold


## Dodge direction as (right, forward): the contract's Vector2 has forward = +y.
func _dodge_direction() -> Vector2:
	return _unit.dodge_direction


func _dodge_state() -> StringName:
	var d: Vector2 = _dodge_direction()
	if d.length() < 0.1:
		return &"DodgeBack"
	if absf(d.y) >= absf(d.x):
		return &"DodgeForward" if d.y > 0.0 else &"DodgeBack"
	return &"DodgeRight" if d.x > 0.0 else &"DodgeLeft"


func _set_param(path: StringName, value: Variant) -> void:
	if _params.get(path) != value:
		_params[path] = value
		_tree.set(path, value)


## Writes the tree parameters of `state`; returns the clip time of a seek-driven state (else -1).
func _drive_parameters(state: StringName, combat: Unit.CombatState, delta: float) -> float:
	var velocity: Vector3 = _in_velocity
	var speed: float = velocity.length()
	var local: Vector3 = Basis(Vector3.UP, _in_yaw).inverse() * velocity
	var right: float = local.x
	var forward: float = -local.z
	var twist_target: float = 0.0
	var seek_time: float = -1.0
	var lean := Vector2.ZERO
	match state:
		&"Locomotion":
			_set_param(UnitAnimationTree.P_LOCOMOTION_SPACE, Vector2(right, forward).snappedf(0.01))
			_set_param(UnitAnimationTree.P_LOCOMOTION_SCALE, _loco_scale(speed))
			twist_target = _strafe_twist(right, forward, speed)
		&"Block":
			_set_param(UnitAnimationTree.P_BLOCK_SPACE, Vector2(right, forward).snappedf(0.01))
			_set_param(UnitAnimationTree.P_BLOCK_SCALE, _loco_scale(speed))
			twist_target = _strafe_twist(right, forward, speed)
			var raise: float = 1.0 if combat == Unit.CombatState.BLOCK_IMPACT or combat == Unit.CombatState.BOUND else _in_progress
			_set_param(UnitAnimationTree.P_BLOCK_RAISE, clampf(raise, 0.0, 1.0))
		&"Crouch":
			_set_param(UnitAnimationTree.P_CROUCH_SPACE, minf(speed, _crouch_speed))
			_set_param(UnitAnimationTree.P_CROUCH_SCALE, _clip_scale(speed, tuning.crouch_clip_speed, tuning.crouch_max_time_scale))
			twist_target = _strafe_twist(right, forward, speed)
		&"Sprint":
			_set_param(UnitAnimationTree.P_SPRINT_SCALE, _clip_scale(speed, tuning.sprint_clip_speed, tuning.max_time_scale))
			twist_target = _strafe_twist(right, forward, speed)
	if UnitAnimationTree.SEEK_STATES.has(state):
		seek_time = _seek_time(state, combat)
		_set_seek(state, seek_time)
		if state == &"DodgeLeft" or state == &"DodgeRight":
			twist_target = deg_to_rad(tuning.dodge_twist_degrees) * (-1.0 if state == &"DodgeRight" else 1.0)
		if state.begins_with("Dodge"):
			var lean_amount: float = sin(PI * clampf(_in_progress, 0.0, 1.0)) * deg_to_rad(tuning.dodge_lean_degrees)
			match state:
				&"DodgeForward": lean = Vector2(-lean_amount, 0.0)
				&"DodgeBack": lean = Vector2(lean_amount, 0.0)
				&"DodgeLeft": lean = Vector2(0.0, lean_amount)
				&"DodgeRight": lean = Vector2(0.0, -lean_amount)
	if twist_target != 0.0 or _twist_value != 0.0:
		var k: float = 1.0 - exp(-delta / maxf(tuning.twist_smoothing, 0.001))
		_twist_value = lerpf(_twist_value, twist_target, k)
		if absf(_twist_value) < 0.0005:
			_twist_value = 0.0
		_twist.twist = _twist_value
		_twist.spine_counter = tuning.twist_spine_counter
	if lean != Vector2.ZERO or _lean != Vector2.ZERO:
		var k_lean: float = 1.0 - exp(-delta / maxf(tuning.pivot_smoothing, 0.001))
		_lean = _lean.lerp(lean, k_lean)
		if _lean.length_squared() < 0.0000001:
			_lean = Vector2.ZERO
	return seek_time


func _set_seek(state: StringName, time: float) -> void:
	var clip: String = UnitAnimationTree.SEEK_STATES[state]
	_blade_from = _last_seek if clip == _last_seek_clip else -1.0
	_last_seek_clip = clip
	_last_seek = time
	_tree.set(UnitAnimationTree.seek_path(state), time)


func _clip_scale(speed: float, clip_speed: float, max_scale: float) -> float:
	if speed < tuning.idle_speed_threshold:
		return 1.0
	return clampf(speed / clip_speed, tuning.min_time_scale, max_scale)


## Playback speed of the locomotion blend: the clips of the two rings cover different speeds.
func _loco_scale(speed: float) -> float:
	if speed < tuning.idle_speed_threshold:
		return 1.0
	var reference: float = tuning.walk_clip_speed
	if speed > _walk_speed:
		var t: float = clampf((speed - _walk_speed) / maxf(_run_speed - _walk_speed, 0.01), 0.0, 1.0)
		reference = lerpf(tuning.walk_clip_speed, tuning.run_clip_speed, t)
	return clampf(speed / reference, tuning.min_time_scale, tuning.max_time_scale)


## Pelvis yaw (radians, model space) for sideways and diagonal movement.
func _strafe_twist(right: float, forward: float, speed: float) -> float:
	if speed < tuning.idle_speed_threshold:
		return 0.0
	var angle: float = atan2(right, forward)
	if absf(angle) > PI * 0.5:
		angle -= signf(angle) * PI
	var limit: float = deg_to_rad(tuning.twist_max_degrees)
	# The model faces +Z: turning towards the unit's right is a negative yaw.
	return -clampf(angle * tuning.twist_factor, -limit, limit)


## Clip time of a seek-driven state from the combat state and `state_progress`: the weapon and
## shield data, not the clip, decide how long things last. Attacks use the clip markers
## `windup_end` and `active_end`.
func _seek_time(state: StringName, combat: Unit.CombatState) -> float:
	var clip_name: String = UnitAnimationTree.SEEK_STATES[state]
	var clip: Animation = _library.get_animation(clip_name)
	var progress: float = clampf(_in_progress, 0.0, 1.0)
	var t: float
	if state == &"Stunned" or state.begins_with("Dodge"):
		t = clip.length * progress
	else:
		var marks: Vector2 = _markers(clip_name, clip)
		match combat:
			Unit.CombatState.WINDUP:
				t = lerpf(0.0, marks.x, progress)
			Unit.CombatState.ACTIVE:
				t = lerpf(marks.x, marks.y, progress)
			_:
				t = lerpf(marks.y, clip.length, progress)
		if state == &"HeavyHold":
			t = marks.x
	return clampf(t, 0.0, clip.length - 0.001)


## (windup_end, active_end) of an attack clip, cached.
func _markers(clip_name: String, clip: Animation) -> Vector2:
	if not _marker_cache.has(clip_name):
		var windup: float = clip.get_marker_time(&"windup_end") if clip.has_marker(&"windup_end") else clip.length * 0.3
		var active: float = clip.get_marker_time(&"active_end") if clip.has_marker(&"active_end") else clip.length * 0.6
		_marker_cache[clip_name] = Vector2(windup, active)
	return _marker_cache[clip_name]


# ---------------------------------------------------------------- first person arms

## First person: the arms are not the animation's but the view's. The sword hand and the shield hand
## go to the places of the FirstPersonView (rest, parry) in front of the camera: the shield low on the
## left of the screen, raised in the middle in parry, the sword and its hand low on the right. During
## an attack the right arm is the animation's again (the blow keeps its authored path), then goes
## back to the view's. Returns true when the view holds the shield this tick.
func _drive_first_person(combat: Unit.CombatState, delta: float) -> bool:
	var view: FirstPersonView = first_person_view
	var active: bool = _first_person and not _dead and view != null and _lod == 0 and not (_ranged_view != null and _ranged_view.wants_arms())
	var holding: bool = combat == Unit.CombatState.BLOCKING or combat == Unit.CombatState.BLOCK_IMPACT
	var right_target: float = 1.0 if active and (combat == Unit.CombatState.IDLE or holding) else 0.0
	var left_target: float = 1.0 if active and combat != Unit.CombatState.DODGING and combat != Unit.CombatState.STAGGERED else 0.0
	var block_target: float = 1.0 if active and holding else 0.0
	if view == null:
		return false
	_fp_right = move_toward(_fp_right, right_target, delta / maxf(view.blend_in_seconds if right_target > _fp_right else view.blend_out_seconds, 0.001))
	_fp_left = move_toward(_fp_left, left_target, delta / maxf(view.blend_in_seconds if left_target > _fp_left else view.blend_out_seconds, 0.001))
	_fp_block = move_toward(_fp_block, block_target, delta / maxf(view.parry_raise_seconds if block_target > _fp_block else view.parry_lower_seconds, 0.001))
	if _fp_right <= 0.001 and _fp_left <= 0.001:
		return false
	var view_basis := Basis.from_euler(Vector3(_in_pitch, _in_yaw, 0.0))
	var head_entry: Array = _socket_bones[&"head"]
	var eyes: Vector3 = _skeleton.global_transform * ((_skeleton.get_bone_global_pose(head_entry[0]) * (head_entry[1] as Transform3D)).origin)
	var to_model: Transform3D = _skeleton.global_transform.affine_inverse()
	if _fp_right > 0.001:
		var tilt: Vector3 = view.sword_rest_tilt_degrees.lerp(view.sword_parry_tilt_degrees, _fp_block) * PI / 180.0
		var pommel: Vector3 = eyes + view_basis * view.sword_rest_position.lerp(view.sword_parry_position, _fp_block)
		var socket_local: Transform3D = (_socket_bones[&"weapon_r"] as Array)[1]
		var hand_basis: Basis = view_basis * Basis.from_euler(tilt) * socket_local.basis.inverse()
		_pose_arm("Right", pommel - hand_basis * socket_local.origin, hand_basis, 1.0, view_basis, _fp_right, to_model)
	if _fp_left > 0.001:
		_fp_shield = _first_person_shield_transform(view_basis, eyes)
		# The fist closes on the grip of the modelled shield (the handle behind the face); the grey disc keeps the view's offset.
		var hand_target: Vector3 = (_fp_shield * _shield_grip_local) if _shield_model != null else (_fp_shield.origin + view_basis * view.shield_hand_offset)
		var left_hand: int = _skeleton.find_bone("LeftHand")
		var hand_basis: Basis = _skeleton.global_transform.basis * _skeleton.get_bone_global_pose(left_hand).basis
		if _shield_model != null:
			hand_target -= hand_basis * _grip_profile.fist_centre # the wrist goes where the middle of the fist is on the handle
		_pose_arm("Left", hand_target, hand_basis, -1.0, view_basis, _fp_left, to_model)
	return _fp_left > 0.001


func _first_person_shield_transform(view_basis: Basis, eyes: Vector3) -> Transform3D:
	var view: FirstPersonView = first_person_view
	var tilt: Vector3 = view.shield_rest_tilt_degrees.lerp(view.shield_parry_tilt_degrees, _fp_block) * PI / 180.0
	var facing := Basis(Vector3.UP, PI) # the front of the shield (+Z of its model) looks away from the player
	# The view tuned the centre for a shield of `first_person_reference_half_height`: a taller shield goes down by the difference, so that its upper edge
	# stays under the eyes where the view put it (the view is not the simulation: the guard of the solid, 9 cm above the eyes, is not what the camera draws).
	var drop: float = (_shield_size.y * 0.5 - tuning.first_person_reference_half_height) if _shield_model != null else 0.0
	return Transform3D(view_basis * Basis.from_euler(tilt) * facing, eyes + view_basis * (view.shield_rest_position.lerp(view.shield_parry_position, _fp_block) - Vector3(0.0, drop, 0.0)))


## The raised guard of the shield (TECH 5.10): the clip holds the shield with its top at the chin, the guard of the shield of the XIVth and
## XVth centuries has it at the eyes, to cover the head from an overhead blow. The arm that holds the shield is put `ShieldStance.guard_lift` higher
## as the guard goes up, the same lift the solid shield (`raised_position`) and the hit volumes (`guard_hand_left`) have, so what is drawn is what is hit.
## Near units only: farther away the shield is where the clip has it (a few centimetres, not seen).
func _apply_guard_lift(state: StringName, combat: Unit.CombatState) -> void:
	if _lod > 1 or state != &"Block" or _shield_slung or _unit == null or not show_shield or _unit.solid == null:
		return
	var raise: float = clampf(1.0 if combat == Unit.CombatState.BLOCK_IMPACT or combat == Unit.CombatState.BOUND else _in_progress, 0.0, 1.0)
	var lift: Vector3 = _unit.solid.stance.guard_lift
	if raise < 0.001 or lift == Vector3.ZERO:
		return
	var upper: int = _skeleton.find_bone("LeftUpperArm")
	var lower: int = _skeleton.find_bone("LeftLowerArm")
	var hand: int = _skeleton.find_bone("LeftHand")
	if upper < 0 or lower < 0 or hand < 0:
		return
	_skeleton.force_update_all_bone_transforms()
	var shoulder: Vector3 = _skeleton.get_bone_global_pose(upper).origin
	var elbow: Vector3 = _skeleton.get_bone_global_pose(lower).origin
	var wrist: Transform3D = _skeleton.get_bone_global_pose(hand)
	var to_skeleton: Transform3D = _skeleton.global_transform.affine_inverse() * global_transform
	var target: Vector3 = wrist.origin + to_skeleton.basis * Vector3(lift.x, lift.y, -lift.z) * raise
	var view: FirstPersonView = first_person_view
	ArmReach.reach(_skeleton, "Left", target, wrist.basis, (elbow - (shoulder + wrist.origin) * 0.5).normalized() + Vector3.UP * (-0.3), 0.0, 0.0)


## The sword hand in a guard made with the weapon alone (TECH 5.13: the pose of the weapon's `.tres`, `parry_grip` and `parry_axis`, the one the
## blade of the simulation is on: no clip draws it) and in a bind (the hand where the blow left it, the blade through the point of contact).
## The arm is put there by the same solve as the first person view's, mixed in over `parry_raise_ticks`. A guard with the shield up keeps the
## animation's sword (it parries nothing). First person: the view places the arm afterwards.
func _apply_sword_ward(combat: Unit.CombatState, delta: float) -> void:
	var weapon: WeaponData = _unit.equipment.weapon if _unit != null else null
	var bound: bool = combat == Unit.CombatState.BOUND
	var ward: bool = (combat == Unit.CombatState.BLOCKING or combat == Unit.CombatState.BLOCK_IMPACT) and _unit != null and _unit.equipment.shield == null
	var wanted: float = 1.0 if (bound or ward) and weapon != null and not weapon.parry_segments.is_empty() and not _dead and _lod <= 1 else 0.0
	var seconds: float = maxf(float(weapon.parry_raise_ticks) / 60.0, 0.05) if weapon != null else 0.1
	_ward_weight = move_toward(_ward_weight, wanted, delta / seconds)
	if _ward_weight <= 0.001:
		return
	var pommel: Vector3
	var axis: Vector3
	if bound:
		var to_world: Transform3D = _unit.global_transform
		pommel = to_world * _bind_pommel
		axis = (to_world * _bind_point) - pommel
		axis = axis.normalized() if axis.length() > 0.15 else _unit.global_basis * weapon.parry_axis.normalized()
	else:
		pommel = _unit.global_transform * weapon.parry_grip
		axis = _unit.global_basis * weapon.parry_axis.normalized()
	var across: Vector3 = axis.cross(Vector3.UP)
	if across.length() < 0.05:
		across = _unit.global_basis * Vector3.RIGHT
	var blade_x: Vector3 = across.normalized()
	var blade_basis := Basis(blade_x, axis, blade_x.cross(axis).normalized())
	var socket_local: Transform3D = (_socket_bones[&"weapon_r"] as Array)[1]
	var hand_basis: Basis = blade_basis * socket_local.basis.inverse()
	var to_model: Transform3D = _skeleton.global_transform.affine_inverse()
	_pose_arm("Right", pommel - hand_basis * socket_local.origin, hand_basis, 1.0, Basis(Vector3.UP, _in_yaw), _ward_weight, to_model, Vector3.ZERO, Vector2(-1.0, -1.0), true)


## Solves one arm towards a world target and mixes the result with the animation's pose by `weight`.
func _pose_arm(side: String, world_target: Vector3, world_hand: Basis, mirror: float, view_basis: Basis, weight: float, to_model: Transform3D, hint_override: Vector3 = Vector3.ZERO,
		collar: Vector2 = Vector2(-1.0, -1.0), clear_of_body: bool = false, grip: Array = []) -> void:
	var bones: PackedInt32Array = ArmReach.bones_of(_skeleton, side)
	var animated: Array[Quaternion] = []
	for bone: int in bones:
		animated.append(_skeleton.get_bone_pose_rotation(bone))
	var view: FirstPersonView = first_person_view
	var hint: Vector3 = view_basis * Vector3(view.elbow_hint.x * mirror, view.elbow_hint.y, view.elbow_hint.z)
	if hint_override != Vector3.ZERO:
		hint = view_basis * hint_override
	ArmReach.reach(_skeleton, side, to_model * world_target, to_model.basis * world_hand, to_model.basis * hint,
			view.collar_share if collar.x < 0.0 else collar.x, view.collar_max_degrees if collar.y < 0.0 else collar.y,
			_body_clearance() if clear_of_body and _lod == 0 else [],
			[grip[0], to_model * (grip[1] as Vector3), to_model.basis * (grip[2] as Vector3)] + ([to_model.basis * (grip[3] as Basis), grip[4]] if grip.size() > 4 else []) if not grip.is_empty() else [])
	if weight < 0.999:
		for i: int in bones.size():
			_skeleton.set_bone_pose_rotation(bones[i], animated[i].slerp(_skeleton.get_bone_pose_rotation(bones[i]), weight))
		_skeleton.force_update_all_bone_transforms()


## Puts one arm on a world target for the ranged poses (RangedView): the same solve as the first person view, with
## the hint for the elbow given in the frame of `view_basis` (x right, y up, -z forward).
## `grip` is [point of the hand (frame of the hand bone), where it must be (world), the direction the index side of the hand follows (world), optionally the hand basis of the tick before (world) and the most the hand may turn from it
## (radians)] for a hand held straight on the
## forearm (`ArmReach.reach`): `world_target` and `world_hand` are then only the first guess.
func pose_arm(side: String, world_target: Vector3, world_hand: Basis, mirror: float, view_basis: Basis, weight: float, to_model: Transform3D, elbow_hint: Vector3,
		collar: Vector2 = Vector2(-1.0, -1.0), clear_of_body: bool = true, grip: Array = []) -> void:
	_pose_arm(side, world_target, world_hand, mirror, view_basis, weight, to_model, elbow_hint, collar, clear_of_body, grip)


## Puts the fingers of `hand` in the pose `curls` by `weight` (near units only: the fingers of a far unit stay in the grip of the sword).
func pose_fingers(hand: HandPose, curls: PackedVector3Array, weight: float) -> void:
	if _lod == 0:
		hand.apply(curls, weight)


## The volumes the arms of the ranged poses stay out of, for the arm solve: [profile, body points in the space of the skeleton],
## built once per evaluation (after the trunk is turned and leaned, before the arms are put on their targets).
func _body_clearance() -> Array:
	if _clearance.is_empty():
		var body: Array[Vector3] = BodyClearance.body_points(_skeleton, BODY_CLEARANCE, true)
		if _first_person:
			# The head is shrunk and hidden in first person (the camera is inside it): only the trunk is kept clear of.
			for i: int in 3:
				body[i] = Vector3(0.0, -1000.0, 0.0)
		_clearance = [BODY_CLEARANCE, body, clearance_push, pole_memory, deg_to_rad(BODY_CLEARANCE.solver_elbow_degrees_per_second) * _evaluated_delta]
	return _clearance


## Where the shoulder joint of `side` ends up (world) when the arm is put on `world_target`: the collar swings towards the
## target before the arm is solved, so the shoulder is not where it was. The pose of the arm is put back as it was.
func shoulder_after_reach(side: String, world_target: Vector3, collar: Vector2) -> Vector3:
	var bones: PackedInt32Array = ArmReach.bones_of(_skeleton, side)
	var saved: Array[Quaternion] = []
	for bone: int in bones:
		saved.append(_skeleton.get_bone_pose_rotation(bone))
	var view: FirstPersonView = first_person_view
	var to_model: Transform3D = _skeleton.global_transform.affine_inverse()
	ArmReach.reach(_skeleton, side, to_model * world_target, Basis.IDENTITY, Vector3.DOWN,
			view.collar_share if collar.x < 0.0 else collar.x, view.collar_max_degrees if collar.y < 0.0 else collar.y)
	var shoulder: Vector3 = _skeleton.global_transform * _skeleton.get_bone_global_pose(_skeleton.find_bone(side + "UpperArm")).origin
	for i: int in bones.size():
		_skeleton.set_bone_pose_rotation(bones[i], saved[i])
	_skeleton.force_update_all_bone_transforms()
	return shoulder


## The sword is shown only while the sword slot is in the hands (the bow and the crossbow have their own models). The
## shield stays on the unit: on the forearm with the sword, slung on the back with a bow or a crossbow.
func set_melee_gear_visible(on: bool) -> void:
	if _sword != null:
		_sword.visible = on and show_weapon
	_set_shield_slung(not on)


## Moves the shield between the forearm and the back (the `shield_l` socket changes bone: everything that hangs on it, the
## arrows stuck in the shield, follows). The pose of the back is the one of ShieldStance in the frame of the unit, put on the
## upper chest bone at rest.
func _set_shield_slung(on: bool) -> void:
	if _shield_node == null:
		return
	_shield_node.visible = show_shield
	if on == _shield_slung:
		return
	_shield_slung = on
	_retarget_slung_fade()
	if not on:
		_socket_bones[&"shield_l"] = _shield_arm_entry
		return
	var bone: int = _skeleton.find_bone("UpperChest")
	if bone < 0:
		return
	var stance: ShieldStance = _unit.solid.stance if _unit != null else (load("res://game/data/combat/shield_stance.tres") as ShieldStance)
	# The model of the shield shows its front (the boss) towards +Z: turned by the yaw of the stance, plus half a turn.
	var unit_pose := Transform3D(Basis(Vector3.UP, deg_to_rad(stance.slung_yaw_degrees) + PI),
			Vector3(stance.slung_position.x, stance.slung_position.y, -stance.slung_position.z))
	var to_skeleton: Transform3D = _skeleton.global_transform.affine_inverse() * global_transform
	_socket_bones[&"shield_l"] = [bone, _skeleton.get_bone_global_rest(bone).affine_inverse() * to_skeleton * unit_pose]


## The shield socket follows the view pose (mixed with the forearm's while the arm is handed over).
func _place_first_person_shield() -> void:
	var bone_pose: Transform3D = _shield_socket.global_transform
	_shield_socket.global_transform = bone_pose.interpolate_with(_fp_shield, _fp_left)


# ---------------------------------------------------------------- flinch (additive reaction)

const FLINCH_SPINE: Array = [["Spine", 0.25], ["Chest", 0.35], ["UpperChest", 0.4]]
const FLINCH_HEAD: Array = [["Neck", 0.4], ["Head", 0.6]]
const FLINCH_TWIST: Array = [["Chest", 0.5], ["UpperChest", 0.5]]
const FLINCH_ARM: Array = [["LeftShoulder", 0.3], ["LeftUpperArm", 0.7]]


## Pushes the torso, the head and the shield arm on top of the pose of the animation: a pure function
## of the age of the reaction (ticks), so every animation level and every camera mode gives the same
## pose. It is cut over `cut_ticks` ticks from the start of a wind-up and gone before the swing can be
## traced: the blade of the simulation is read from the pose of the body. First person: not applied
## (the camera shakes instead; the body is not in view).
func _apply_flinch(combat: Unit.CombatState) -> void:
	if _flinch == null:
		return
	var weight: float = _flinch.envelope(_tick - _flinch_start) * _flinch_scale
	if combat == Unit.CombatState.WINDUP or combat == Unit.CombatState.ACTIVE:
		var cut: float = clampf(float(_tick - _cut_tick) / float(maxi(reaction_profile.cut_ticks, 1)), 0.0, 1.0)
		weight *= 1.0 - cut
		if cut >= 1.0:
			_flinch = null
			return
	elif combat == Unit.CombatState.DODGING or combat == Unit.CombatState.DEAD:
		weight = 0.0
	if weight <= 0.0:
		if _tick - _flinch_start >= _flinch.total_ticks():
			_flinch = null
		return
	if _first_person or _lod != 0:
		return
	var push: Vector3 = _flinch_push
	var axis: Vector3 = Vector3.UP.cross(push)
	if axis.length() < 0.001:
		return
	axis = axis.normalized()
	_push_bones(FLINCH_SPINE, axis, deg_to_rad(_flinch.lean_degrees) * weight)
	_push_bones(FLINCH_HEAD, axis, deg_to_rad(_flinch.head_degrees) * weight)
	if _flinch.twist_degrees > 0.0 and _flinch_twist_sign != 0.0:
		_push_bones(FLINCH_TWIST, Vector3.UP, deg_to_rad(_flinch.twist_degrees) * _flinch_twist_sign * weight)
	if _flinch.arm_degrees > 0.0:
		_push_bones(FLINCH_ARM, axis, deg_to_rad(_flinch.arm_degrees) * weight)
	_skeleton.force_update_all_bone_transforms()


const AIM_LEAN: Array = [["Spine", 0.4], ["Chest", 0.35], ["UpperChest", 0.25]]


## The torso bends about the world `axis` by `angle` radians, shared over the spine (an archer aiming up leans back, aiming
## down leans forward). Called by the ranged view before it poses the arms; not in first person (the camera is at the head
## socket and the body is hidden) nor on a far level of detail.
func lean_torso(axis: Vector3, angle: float) -> void:
	if _skeleton == null or _first_person or _lod != 0 or absf(angle) < 1.0e-4:
		return
	_push_bones(AIM_LEAN, axis, angle)
	_skeleton.force_update_all_bone_transforms()


## The bones whose pose position `turn_body` moved ([bone, pose found, pose left]: the spine, the thighs).
var _shifted_bones: Array = []
## The volumes of the body for the arm solve of this evaluation (`_body_clearance`).
var _clearance: Array = []
## How much of the sword ward / bind pose the right arm has (0 = the animation's), and the bind's pommel and contact point (frame of the unit).
var _ward_weight: float = 0.0
## The sparks of the blades that meet (TECH 5.13).
var _clash_view: BladeClashView
var _bind_pommel: Vector3 = Vector3.ZERO
var _bind_point: Vector3 = Vector3.ZERO
## The farthest (m) the arm solve may push a hand out of the body for the weapon in the hands (0 = the profile's): the ranged view sets it.
var clearance_push: float = 0.0
## The bend of the elbow of each arm at the last solve (the ranged view clears it when the arm is not posed), and the seconds of this evaluation.
var pole_memory: Dictionary = {}
var _evaluated_delta: float = Unit.TICK_DELTA


## `upper_body_shift` (world, m) moves the whole upper body as well (the archer sits back, away from the string: `UnitRanged.stance_offset`).
## The archer stands side on: the trunk turns about the vertical by `angle` radians (positive: the left shoulder goes
## forward, the right shoulder back), shared along the body by `profile`. The head turns back by its share and the legs keep
## their orientation, so the look and the feet are the ones of the simulation. Presentation only; called by the ranged view
## before it poses the arms (and before the lean, which then bends the turned trunk); not on a far level of detail. In first person
## the trunk turns as well (the arms hang from it) and the neck stays where it was: the camera does not move.
func turn_body(profile: BodyTurnProfile, angle: float, upper_body_shift: Vector3 = Vector3.ZERO) -> void:
	_restore_spine()
	if _skeleton == null or _lod != 0 or profile == null or absf(angle) < 1.0e-4:
		return
	var trunk: float = profile.pelvis_share + profile.spine_share + profile.chest_share + profile.upper_chest_share + profile.neck_share
	var chain: Array = [["Hips", profile.pelvis_share], ["Spine", profile.spine_share], ["Chest", profile.chest_share],
			["UpperChest", profile.upper_chest_share], ["Neck", profile.neck_share], ["Head", -trunk * profile.head_gaze_share],
			["LeftUpperLeg", -profile.pelvis_share], ["RightUpperLeg", -profile.pelvis_share]]
	var neck: int = _skeleton.find_bone("Neck")
	var spine: int = _skeleton.find_bone("Spine")
	_skeleton.force_update_all_bone_transforms()
	var neck_before: Vector3 = _skeleton.get_bone_global_pose(neck).origin
	var thighs: Array = []
	for thigh_name: String in ["LeftUpperLeg", "RightUpperLeg"]:
		var thigh: int = _skeleton.find_bone(thigh_name)
		if thigh >= 0:
			thighs.append([thigh, _skeleton.get_bone_global_pose(thigh).origin])
	_push_bones(chain, Vector3.UP, -angle)
	_skeleton.force_update_all_bone_transforms()
	# The hips turn about their own centre: the hip joints swing with them and the feet would slide. The thighs are put back where
	# they were (their turn back is in the chain), so the legs stay where the simulation and the animation have them.
	for entry: Array in thighs:
		var hips: Basis = _skeleton.get_bone_global_pose(_skeleton.get_bone_parent(entry[0])).basis
		var found: Vector3 = _skeleton.get_bone_pose_position(entry[0])
		var left: Vector3 = found + hips.inverse() * (entry[1] - _skeleton.get_bone_global_pose(entry[0]).origin)
		_skeleton.set_bone_pose_position(entry[0], left)
		_shifted_bones.append([entry[0], found, left])
	_skeleton.force_update_all_bone_transforms()
	# The turn swings the neck about the axis of the spine, which is not where the head is: the whole upper body is moved back
	# (in the pose of the spine) so that the neck stays where it was, under the eye of the simulation and the arrow line.
	var shift: Vector3 = neck_before - _skeleton.get_bone_global_pose(neck).origin + _skeleton.global_basis.inverse() * upper_body_shift
	var parent_basis: Basis = _skeleton.get_bone_global_pose(_skeleton.get_bone_parent(spine)).basis
	var spine_base: Vector3 = _skeleton.get_bone_pose_position(spine)
	var spine_shifted: Vector3 = spine_base + parent_basis.inverse() * shift
	_skeleton.set_bone_pose_position(spine, spine_shifted)
	_shifted_bones.append([spine, spine_base, spine_shifted])
	_skeleton.force_update_all_bone_transforms()
	if _first_person:
		# The camera is on the neck: the upper body sits back below it, the neck stays where it was.
		var neck_parent: Basis = _skeleton.get_bone_global_pose(_skeleton.get_bone_parent(neck)).basis
		var neck_base: Vector3 = _skeleton.get_bone_pose_position(neck)
		var neck_kept: Vector3 = neck_base + neck_parent.inverse() * (neck_before - _skeleton.get_bone_global_pose(neck).origin)
		_skeleton.set_bone_pose_position(neck, neck_kept)
		_shifted_bones.append([neck, neck_base, neck_kept])
	_skeleton.force_update_all_bone_transforms()


## Puts the bones back where the animation has them after `turn_body` moved them.
func _restore_spine() -> void:
	if _skeleton == null:
		return
	for entry: Array in _shifted_bones:
		if _skeleton.get_bone_pose_position(entry[0]).is_equal_approx(entry[2]):
			_skeleton.set_bone_pose_position(entry[0], entry[1])
	_shifted_bones.clear()


## Rotates each bone of `chain` ([name, share]) about the world `axis` by `angle * share` (radians).
func _push_bones(chain: Array, axis: Vector3, angle: float) -> void:
	var local_axis: Vector3 = (_skeleton.global_basis.inverse() * axis).normalized()
	for entry: Array in chain:
		var bone: int = _skeleton.find_bone(entry[0])
		if bone < 0:
			continue
		var parent: int = _skeleton.get_bone_parent(bone)
		var parent_basis: Basis = _skeleton.get_bone_global_pose(parent).basis if parent >= 0 else Basis.IDENTITY
		var current: Basis = parent_basis * Basis(_skeleton.get_bone_pose_rotation(bone))
		var pushed: Basis = Basis(local_axis, angle * float(entry[1])) * current
		_skeleton.set_bone_pose_rotation(bone, (parent_basis.inverse() * pushed).orthonormalized().get_rotation_quaternion())


## The blade that landed stops at the surface it met and is let go; the blade that was parried is
## thrown back. Cosmetic and after the simulation: the simulation reads the blade at the end of the
## tick (advance_pose), and the next tick puts the socket back on its bone. The same process steps the fade of
## the slung shield (`_step_slung_fade`) and stays on while either has work to do.
func _process(delta: float) -> void:
	var fading: bool = _step_slung_fade(delta)
	if _blade_reaction == null:
		set_process(fading)
		return
	_unshift_blade()
	var age: float = float(_tick - _blade_start) / 60.0
	var reaction: HitReaction = _blade_reaction
	var release: float = tuning.blade_release_seconds
	if _blade_releasing:
		var release_end: float = _blade_released + release
		if age > maxf(release_end + 0.001, reaction.rebound_seconds) or _blade_dir == Vector3.ZERO or _dead:
			_blade_reaction = null
			set_process(fading)
			return
	elif _blade_dir == Vector3.ZERO or _dead:
		_blade_reaction = null
		set_process(fading)
		return
	var tip: Vector3 = _trace_points[1].global_position
	var guard: Vector3 = _trace_points[0].global_position
	# How far the pose of the clip (the sword goes on through the target) has the blade past the surface it stopped on.
	var deepest: float = maxf((tip - _blade_point).dot(_blade_dir), (guard - _blade_point).dot(_blade_dir))
	var recovery: float = 1.0 # how much of the hold is left through the RECOVERY of the blow: it is held whole through the first part of it (`blade_hold_ease_start`), then eases out so that the hand is back on the animation when it ends
	if _unit != null and _unit.combat.state == Unit.CombatState.RECOVERY:
		var eased: float = clampf((_unit.combat.state_progress - tuning.blade_hold_ease_start) / (1.0 - tuning.blade_hold_ease_start), 0.0, 1.0)
		recovery = 1.0 - eased * eased * (3.0 - 2.0 * eased)
	if not _blade_releasing:
		# The hand is held for the blow that landed (its ACTIVE ticks and its RECOVERY, easing out), as long as the clip has the blade in the target (within
		# `blade_hold_max_seconds`): a new wind-up, a stagger or anything else lets it go. Once let go it is never held again.
		var in_blow: bool = _unit != null and (_unit.combat.state == Unit.CombatState.ACTIVE or _unit.combat.state == Unit.CombatState.RECOVERY)
		var inside: bool = age <= reaction.blade_stop_seconds or deepest > 0.0
		if not (in_blow and inside and age <= tuning.blade_hold_max_seconds):
			_blade_releasing = true
			_blade_released = age
			_blade_released_from = _blade_last_hold
	# `hold`: how much the hand stays where the blade stopped; `clamp_share`: how much the blade is kept from going past the plane it stopped on.
	# Both let go over `release` seconds when the blow is over (or `blade_hold_max_seconds` is reached): nothing ever ends with a jump.
	var fade: float = 1.0
	if _blade_releasing:
		fade = smoothstep(0.0, 1.0, clampf(1.0 - (age - _blade_released) / release, 0.0, 1.0)) # the frame it reaches 0 is drawn (on the clip) before the reaction ends
	var hold: float = recovery * fade if not _blade_releasing else _blade_released_from * fade
	var clamp_share: float = fade
	_blade_last_hold = hold
	var offset := Vector3.ZERO
	var held: float = 0.0
	var arm_solved: bool = _lod == 0 and _fp_right <= 0.001 and _ragdoll == Ragdoll.NONE
	if arm_solved and _blade_hold_valid and hold > 0.0:
		held = hold # the hand stays where the blade stopped: the clip goes on through the target, the arm does not
	# What the hand held does not keep out of the target is brought back to the plane of the surface (all of it where there is no arm to solve).
	var plane: float = clamp_share * (1.0 - (held if arm_solved else 0.0))
	var push: Vector3 = _blade_dir * maxf(deepest, 0.0) * plane
	if arm_solved:
		push = push.limit_length(tuning.blade_shift_max if _blade_hold_valid else tuning.blade_shift_first) # the arm gives by this much at most
	offset -= push
	if age < reaction.rebound_seconds:
		offset -= _blade_dir * reaction.blade_rebound * sin(PI * age / reaction.rebound_seconds)
	_shift_blade(offset, held)
	if not _blade_hold_valid and _blade_shifted and arm_solved:
		# The first frame of the stop brought the blade back to the surface: the hand is held there (in the frame of the unit) from now on.
		# The place asked for, not the one the solve gave: the body clearance may have pushed the hand a few centimetres out of the head or the trunk, and a hand
		# held at the pushed place would be pushed again (a second frame of the same tick drew it 39 mm further).
		var bones: PackedInt32Array = ArmReach.bones_of(_skeleton, "Right")
		var drawn: Transform3D = _skeleton.global_transform * _skeleton.get_bone_global_pose(bones[3])
		drawn.origin = _blade_asked
		_blade_hold = _unit.global_transform.affine_inverse() * drawn
		_blade_hold_valid = true


## The sword and the fist that holds it go together: the blade that stops at a surface (or rebounds) stops the hand with it, the arm gives
## (`ArmReach`, kept out of the body), up to `blade_shift_max` metres; the sword never leaves the fist (the follow-through of a heavy blow
## used to leave it more than a metre from the hand). Where the arm is not solved (a far unit, the first person view, the ragdoll) the sword
## alone moves, by `blade_shift_far` at most.


func _shift_blade(offset: Vector3, held: float = 0.0) -> void:
	if offset.length_squared() < 0.000001 and held <= 0.0:
		return
	_blade_shifted = true
	if _lod != 0 or _fp_right > 0.001 or _ragdoll != Ragdoll.NONE:
		# No arm to solve (a far unit, the arm the first person view holds, the ragdoll): the sword alone goes back, the whole way (a far unit has no arm to see).
		_weapon_socket.global_position += offset.limit_length(tuning.blade_shift_far if (_ragdoll != Ragdoll.NONE or _lod == 0) else 2.0) # the sword stays in the fist but for a far unit (nobody sees its arm)
		return
	var bones: PackedInt32Array = ArmReach.bones_of(_skeleton, "Right")
	_blade_arm.clear()
	for bone: int in bones:
		_blade_arm.append(_skeleton.get_bone_pose_rotation(bone))
	var to_world: Transform3D = _skeleton.global_transform
	var shoulder: Vector3 = to_world * _skeleton.get_bone_global_pose(bones[1]).origin
	var elbow: Vector3 = to_world * _skeleton.get_bone_global_pose(bones[2]).origin
	var hand: Transform3D = to_world * _skeleton.get_bone_global_pose(bones[3])
	var target: Vector3 = hand.origin + offset
	var target_basis: Basis = hand.basis
	if held > 0.0:
		# Held where the blade stopped (`_blade_hold`), the rebound on top of it; the arm stretches as far as it reaches.
		var frozen: Transform3D = _unit.global_transform * _blade_hold
		target = hand.origin.lerp(frozen.origin, held) + offset
		target_basis = _held_orientation(hand.basis, frozen.basis, held)
	_blade_asked = target
	_pose_arm("Right", target, target_basis, 1.0, Basis.IDENTITY, 1.0, to_world.affine_inverse(), (elbow - shoulder).normalized(), Vector2.ZERO, true)
	_skeleton.force_update_all_bone_transforms()
	_update_weapon_socket()


## The orientation of the held hand: `clip` turned towards `frozen` by `share` of the way, round the same side through the whole hold (the next tick's turn is
## the one that is nearest to the last one: the shortest way of each frame would change side when the clip goes past half a turn from the held hand, and the blade
## would swing round in one frame). Done on quaternions of orthonormalised bases (a unit whose scale has drifted by a millionth gives the engine a basis it refuses).
func _held_orientation(clip: Basis, frozen: Basis, share: float) -> Basis:
	var clip_q: Quaternion = clip.orthonormalized().get_rotation_quaternion()
	var delta: Quaternion = (frozen.orthonormalized().get_rotation_quaternion() * clip_q.inverse()).normalized()
	if _tick != _hold_turn_tick:
		_hold_turn_before = _hold_turn_now
		_hold_turn_tick = _tick
	var reference: Quaternion = _hold_turn_before if _hold_turn_valid else Quaternion.IDENTITY
	if delta.dot(reference) < 0.0:
		delta = -delta
	_hold_turn_now = delta
	_hold_turn_valid = true
	var angle: float = 2.0 * acos(clampf(delta.w, -1.0, 1.0))
	var axis := Vector3(delta.x, delta.y, delta.z)
	if axis.length_squared() < 0.0000001:
		return clip.orthonormalized()
	return Basis(Quaternion(axis.normalized(), angle * share)) * clip.orthonormalized()


## Puts the sword arm and the sword back where the tick left them (the blade stop is drawn over the pose, per frame).
func _unshift_blade() -> void:
	if not _blade_arm.is_empty():
		var bones: PackedInt32Array = ArmReach.bones_of(_skeleton, "Right")
		for i: int in bones.size():
			_skeleton.set_bone_pose_rotation(bones[i], _blade_arm[i])
		_skeleton.force_update_all_bone_transforms()
		_blade_arm.clear()
	_weapon_socket.transform = _weapon_base


# ---------------------------------------------------------------- body motion

## Block impact: the shield jerks back and tilts, the body recoils. Dodge: the body leans.
func _apply_shakes(state: StringName, combat: Unit.CombatState) -> void:
	var amount: float = 0.0
	if combat == Unit.CombatState.BLOCK_IMPACT:
		amount = pow(1.0 - clampf(_in_progress, 0.0, 1.0), 2.0)
	if amount > 0.001:
		var forward: Vector3 = global_basis * Vector3.FORWARD
		var right: Vector3 = global_basis * Vector3.RIGHT
		var g: Transform3D = _shield_socket.global_transform
		g.basis = Basis(right, -deg_to_rad(tuning.block_shake_degrees) * amount) * g.basis
		g.origin -= forward * tuning.block_shake_distance * amount
		_shield_socket.global_transform = g
		_pivot.position = Vector3(0.0, 0.0, tuning.block_recoil_distance * amount)
	elif _pivot.position != Vector3.ZERO:
		_pivot.position = Vector3.ZERO
	var rotation_target := Vector3(_lean.x, 0.0, _lean.y)
	if _pivot.rotation != rotation_target:
		_pivot.rotation = rotation_target


# ---------------------------------------------------------------- hit zones

## The zones follow their bones only while somebody who can hit this unit is winding up or swinging
## close to it: closer than the reach of that attacker's weapon plus `hit_zone_alert_margin`
## (UnitThreats: the attacker needs no UnitVisual). They stay on `hit_zone_hold_ticks` after that.
## No `force_update_transform()` here: the physics server must see this tick's pose only at the end
## of the frame, like every other unit, or the order in which units tick would decide who hits whom
## (docs/TECH.md §5.1, resolver at the end of the tick).
func _update_zones() -> void:
	if _zones.nodes.is_empty():
		return
	var near: bool = false
	if _dead:
		_threat_hold = 0
	else:
		near = _threat_near()
	if near:
		_threat_hold = tuning.hit_zone_hold_ticks
	elif _threat_hold > 0:
		_threat_hold -= 1
		near = true
	if near:
		if _zones.active:
			_zones.update()
		else:
			_zones.set_active(true)
	elif _zones.active:
		_zones.set_active(false)


## Whether a blade that is coming can reach this unit (UnitThreats.any_near: a grid of the attackers
## answers exactly what the loop over all of them would).
func _threat_near() -> bool:
	return UnitThreats.any_near(_unit, global_position, tuning.hit_zone_arm_reach, tuning.hit_zone_default_reach, \
			tuning.hit_zone_alert_margin, tuning.hit_zone_threat_drift)


# ---------------------------------------------------------------- death and ragdoll

func is_ragdoll_active() -> bool:
	return _ragdoll == Ragdoll.SIMULATING


func is_dead() -> bool:
	return _dead


## True once the body no longer moves (frozen ragdoll, or the death clip played to its end).
func is_corpse_settled() -> bool:
	return _ragdoll == Ragdoll.FROZEN or _corpse == Corpse.DONE


## Death countdown (it runs whatever the animation LOD): the death clip of the variant, then the ragdoll
## at the moment the variant says if there is room for one, else the clip alone to its end.
func _death_step() -> void:
	if not _died and _corpse == Corpse.DYING:
		return # the ragdoll waits for `died`, never for DEAD alone
	_death_ticks += 1
	match _corpse:
		Corpse.DYING:
			if not tuning.death_ragdoll_enabled:
				_corpse = Corpse.CLIP_ONLY
			elif _death_ticks >= _ticks(_variant.ragdoll_at):
				if _active_ragdolls.size() < tuning.max_active_ragdolls:
					start_ragdoll(_death_impulse)
				else:
					_corpse = Corpse.CLIP_ONLY # over the cap: the clip plays out and the body stays down
		Corpse.CLIP_ONLY:
			var clip: Animation = _library.get_animation(_variant.clip)
			if _death_ticks >= _ticks(clip.length + tuning.death_clip_hold):
				_corpse = Corpse.DONE
				_tree.active = false
				_zones.set_active(false)


## Remembers where the bodies of the ragdoll are (world transforms of their bones) at the last two
## evaluations of the death clip: the speed of the fall that physics takes over.
func _record_body_pose() -> void:
	if _body_bones.is_empty():
		for body: RagdollBodyData in ragdoll_profile.bodies:
			var bone: int = _skeleton.find_bone(String(body.bone))
			if bone >= 0:
				_body_bones.append(bone)
	_pose_before = _pose_now
	_pose_before_tick = _pose_now_tick
	_pose_now = {}
	_pose_now_tick = _tick
	var to_world: Transform3D = _skeleton.global_transform
	for bone: int in _body_bones:
		_pose_now[bone] = to_world * _skeleton.get_bone_global_pose(bone)


## Hands the body over to physics from its current pose. `impulse` is a momentum (N·s). The bodies start
## with the speed the clip had (a fall already begun goes on), and the share of the push the variant
## puts on the bone that was hit is applied there, at the point of impact; the rest of the push is
## shared by the whole body. Without a death variant (a ragdoll started by hand) the body starts from
## the unit's velocity and the push topples the chest.
func start_ragdoll(impulse: Vector3 = Vector3.ZERO) -> void:
	if _ragdoll != Ragdoll.NONE:
		return
	_ragdoll = Ragdoll.SIMULATING
	_dead = true
	_corpse = Corpse.DYING
	_ragdoll_ticks = 0
	_rest_ticks = 0
	_set_threat(false)
	_zones.set_active(false)
	var inherited: Dictionary = _clip_motion()
	_tree.active = false
	_twist.active = false
	_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_PHYSICS
	if _simulator == null:
		_simulator = UnitRagdoll.build(_skeleton, ragdoll_profile)
	_simulator.physical_bones_start_simulation()
	var mass: float = ragdoll_profile.total_mass()
	var by_variant: bool = _variant != null and _died and _impact_bone != &""
	var impact_share: float = _variant.impact_share if by_variant else tuning.ragdoll_chest_push_share
	var spread: Vector3 = impulse * (1.0 - impact_share) / mass if by_variant else impulse / mass
	var carried: float = _variant.inherit_share if _variant != null else 1.0
	var unit_velocity: Vector3 = _unit_velocity()
	var bodies: Array[PhysicalBone3D] = []
	var hit_body: PhysicalBone3D = null
	for child: Node in _simulator.get_children():
		var body := child as PhysicalBone3D
		if body == null:
			continue
		bodies.append(body)
		var rid: RID = body.get_rid()
		var velocity: Vector3 = unit_velocity + spread
		var spin: Vector3 = Vector3.ZERO
		var motion: Array = inherited.get(body.bone_name, []) as Array
		if not motion.is_empty():
			velocity = unit_velocity.lerp(motion[0] as Vector3, carried) + spread
			spin = (motion[1] as Vector3) * carried
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, velocity)
		PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, spin)
		# Thin limbs fall fast: continuous detection keeps them from sinking into the ground.
		PhysicsServer3D.body_set_enable_continuous_collision_detection(rid, true)
		if by_variant:
			if body.bone_name == _impact_bone:
				hit_body = body
		elif body.bone_name == "Chest":
			# Shoulder-high push: topples the torso the way the blow went.
			PhysicsServer3D.body_apply_impulse(rid, impulse * tuning.ragdoll_chest_push_share, Vector3(0.0, tuning.ragdoll_chest_push_height, 0.0))
	_impact_speed = 0.0
	if hit_body != null:
		_push_the_hit_body(hit_body, bodies, impulse * impact_share, mass)
	_active_ragdolls.append(self)
	ragdoll_started.emit()


## The share of the push that lands on the bone that was hit, at the point of impact. The change of speed
## of that bone is capped (`death_impact_max_speed`, spin `death_impact_max_spin`): a light forearm or a
## foot would be flung at 13 to 24 m/s by a heavy blow. The momentum that the cap holds back is given to
## the whole body instead, so the push of the blow is the same, only better shared.
func _push_the_hit_body(hit: PhysicalBone3D, bodies: Array[PhysicalBone3D], impulse: Vector3, total_mass: float) -> void:
	var rid: RID = hit.get_rid()
	var bone: int = _skeleton.find_bone(String(hit.bone_name))
	var offset: Vector3 = _skeleton.global_basis * (_skeleton.get_bone_global_pose(bone).basis * (_impact_local - hit.body_offset.origin))
	# The impulse is applied by hand (the physics server only adds it at its next step, too late to cap it).
	var change: Vector3 = impulse / hit.mass
	var kept: Vector3 = change.limit_length(tuning.death_impact_max_speed)
	var applied: Vector3 = kept * hit.mass
	var velocity: Vector3 = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, velocity + kept)
	var inertia: Basis = PhysicsServer3D.body_get_direct_state(rid).inverse_inertia_tensor
	var turn: Vector3 = inertia * offset.cross(applied)
	var spin: Vector3 = PhysicsServer3D.body_get_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY) + turn.limit_length(tuning.death_impact_max_spin)
	PhysicsServer3D.body_set_state(rid, PhysicsServer3D.BODY_STATE_ANGULAR_VELOCITY, spin)
	_impact_speed = kept.length()
	if kept != change:
		var held_back: Vector3 = (change - kept) * hit.mass # momentum (N·s) the cap kept from this bone
		for body: PhysicalBone3D in bodies:
			var other: RID = body.get_rid()
			var other_velocity: Vector3 = PhysicsServer3D.body_get_state(other, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
			PhysicsServer3D.body_set_state(other, PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY, other_velocity + held_back / total_mass)


## Velocity and spin of every body of the ragdoll as the death clip moved it: {bone name: [linear, angular]},
## or empty when the clip was not evaluated twice (a unit at the lowest animation detail, a ragdoll
## started by hand). The speed of a body is the one of its centre; both are capped (tuning).
func _clip_motion() -> Dictionary:
	var motion: Dictionary = {}
	if _pose_before_tick < 0 or _pose_now_tick <= _pose_before_tick or not _dead:
		return motion
	var dt: float = float(_pose_now_tick - _pose_before_tick) * Unit.TICK_DELTA
	for body: RagdollBodyData in ragdoll_profile.bodies:
		var bone: int = _skeleton.find_bone(String(body.bone))
		if bone < 0 or not _pose_now.has(bone) or not _pose_before.has(bone):
			continue
		var now: Transform3D = _pose_now[bone]
		var before: Transform3D = _pose_before[bone]
		var length: float = UnitRagdoll.body_length(_skeleton, bone, body)
		var centre := Vector3(0.0, length * 0.5, 0.0)
		var velocity: Vector3 = ((now * centre) - (before * centre)) / dt
		var turn: Quaternion = (now.basis.orthonormalized() * before.basis.orthonormalized().inverse()).get_rotation_quaternion()
		var angle: float = turn.get_angle()
		if angle > PI:
			angle -= TAU
		var spin: Vector3 = turn.get_axis() * (angle / dt) if turn.is_normalized() and angle != 0.0 else Vector3.ZERO
		if not velocity.is_finite():
			velocity = Vector3.ZERO
		if not spin.is_finite():
			spin = Vector3.ZERO
		motion[body.bone] = [velocity.limit_length(tuning.death_inherit_max_speed), spin.limit_length(tuning.death_inherit_max_spin)]
	return motion


func _unit_velocity() -> Vector3:
	return _unit.velocity


## Pose of every bone in skeleton space as the simulated bodies hold it. `get_bone_global_pose()`
## cannot be used while the ragdoll runs: it still returns the pose of the clip, the simulator only
## changes what is drawn. The bones with a body take the transform of the body (its offset removed);
## the others (hands, neck, toes, fingers) keep their local pose under their parent.
func _ragdoll_globals() -> Array[Transform3D]:
	var count: int = _skeleton.get_bone_count()
	var globals: Array[Transform3D] = []
	globals.resize(count)
	var known := PackedByteArray()
	known.resize(count)
	var to_skeleton: Transform3D = _skeleton.global_transform.affine_inverse()
	for body: PhysicalBone3D in ragdoll_bodies():
		var bone: int = _skeleton.find_bone(body.bone_name)
		if bone >= 0:
			var pose: Transform3D = to_skeleton * body.global_transform * body.body_offset.affine_inverse()
			pose.basis = pose.basis.orthonormalized()
			globals[bone] = pose
			known[bone] = 1
	var remaining: int = count
	for bone: int in count:
		remaining -= known[bone]
	var guard: int = 0
	while remaining > 0 and guard < count:
		guard += 1
		for bone: int in count:
			if known[bone] == 1:
				continue
			var parent: int = _skeleton.get_bone_parent(bone)
			if parent < 0:
				globals[bone] = _skeleton.get_bone_pose(bone)
			elif known[parent] == 1:
				globals[bone] = globals[parent] * _skeleton.get_bone_pose(bone)
			else:
				continue
			known[bone] = 1
			remaining -= 1
	return globals


## Keeps the sockets (shield, eyes) on their bones while the bodies move.
func _follow_ragdoll_sockets() -> void:
	var globals: Array[Transform3D] = _ragdoll_globals()
	for socket_name: StringName in [&"shield_l", &"head", &"weapon_r"]:
		var entry: Array = _socket_bones[socket_name]
		(_sockets[socket_name] as Node3D).transform = _unscaled(globals[entry[0]] * (entry[1] as Transform3D))
	_stabilize_eyes()


## Keeps the ragdoll where it lies, stops simulating it and frees the simulator (a frozen corpse
## costs nothing).
func freeze_ragdoll() -> void:
	if _ragdoll != Ragdoll.SIMULATING:
		return
	_ragdoll = Ragdoll.FROZEN
	_active_ragdolls.erase(self)
	var globals: Array[Transform3D] = _ragdoll_globals()
	_simulator.physical_bones_stop_simulation()
	_simulator.queue_free()
	_simulator = null
	_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	# Bake the lying pose into the bone poses so nothing has to be simulated or evaluated again.
	for bone: int in globals.size():
		var parent: int = _skeleton.get_bone_parent(bone)
		var local: Transform3D = globals[bone] if parent < 0 else globals[parent].affine_inverse() * globals[bone]
		_skeleton.set_bone_pose_position(bone, local.origin)
		_skeleton.set_bone_pose_rotation(bone, local.basis.orthonormalized().get_rotation_quaternion())
		_skeleton.set_bone_pose_scale(bone, Vector3.ONE)
	_apply_head_scale() # the head hidden in first person stays hidden on the frozen corpse
	_update_sockets()
	_upright_shield()
	_stabilize_eyes()
	set_physics_process(not _externally_driven)


## Simulated bodies (empty before the ragdoll starts).
func ragdoll_bodies() -> Array[PhysicalBone3D]:
	var bodies: Array[PhysicalBone3D] = []
	if _simulator != null:
		for child: Node in _simulator.get_children():
			if child is PhysicalBone3D:
				bodies.append(child)
	return bodies


## Largest linear speed (m/s) among the ragdoll bodies.
func ragdoll_max_speed() -> float:
	var fastest: float = 0.0
	for body: PhysicalBone3D in ragdoll_bodies():
		var v: Vector3 = PhysicsServer3D.body_get_state(body.get_rid(), PhysicsServer3D.BODY_STATE_LINEAR_VELOCITY)
		fastest = maxf(fastest, v.length())
	return fastest


func _ragdoll_step() -> void:
	if _ragdoll != Ragdoll.SIMULATING:
		return
	_follow_ragdoll_sockets()
	_ragdoll_ticks += 1
	if _ragdoll_ticks >= _ticks(tuning.ragdoll_max_time):
		freeze_ragdoll()
		return
	if _ragdoll_ticks % tuning.ragdoll_rest_check_ticks != 0:
		return
	if ragdoll_max_speed() < tuning.ragdoll_rest_speed:
		_rest_ticks += tuning.ragdoll_rest_check_ticks
		if _rest_ticks >= _ticks(tuning.ragdoll_freeze_after):
			freeze_ragdoll()
	else:
		_rest_ticks = 0


## Back to a living pose (the unit respawned): ragdoll stopped, pose reset, zones back.
func reset_visual() -> void:
	_release_gear()
	if _simulator != null:
		_simulator.physical_bones_stop_simulation()
		_simulator.queue_free()
		_simulator = null
	_active_ragdolls.erase(self)
	_skeleton.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	_skeleton.reset_bone_poses()
	_apply_grip()
	_apply_head_scale()
	_ragdoll = Ragdoll.NONE
	_corpse = Corpse.ALIVE
	_dead = false
	_died = false
	_death_ticks = 0
	_death_impulse = Vector3.ZERO
	_variant = null
	_impact_local = Vector3.ZERO
	_impact_speed = 0.0
	_facts = null
	_impact_bone = &""
	_death_restart = false
	_flinch = null
	_blade_reaction = null
	_blade_hold_valid = false
	_hold_turn_valid = false
	_shield_drawn_valid = false
	_shield_clearance_left = 0
	_blade_releasing = false
	_carry_weight = 1.0
	_chest_mean_valid = false
	_carry_base_valid = false
	_carry_follow = 1.0
	_elbow_turn_known = false
	_cut_tick = -1000
	_pose_before.clear()
	_pose_now.clear()
	_pose_before_tick = -1
	_pose_now_tick = -1
	_reaction_until = 0
	_jump_until = 0
	_land_until = 0
	_twist_value = 0.0
	_lean = Vector2.ZERO
	_pivot.position = Vector3.ZERO
	_pivot.rotation = Vector3.ZERO
	_pending_ticks = 0
	_sample_state = &""
	_hand_velocity = Vector3.ZERO
	_fp_right = 0.0
	_fp_left = 0.0
	_fp_block = 0.0
	_advanced_frame = -1
	_twist.active = _lod == 0
	_tree.active = _lod < 2
	_params.clear()
	_playback.start(&"Locomotion", true)
	_state = &"Locomotion"
	_machine = &"Locomotion"
	_dirty = true
	_zones.set_active(false, true) # the respawn has just switched every zone on: back to the gating
	_threat_hold = 0
	_last_seek_clip = ""
	_set_threat(false)
	set_physics_process(not _externally_driven)
	_head_stale = true
	_prime_pose()
	_update_sockets()
	_upright_shield()
	_stabilize_eyes()
