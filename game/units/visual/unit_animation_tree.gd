class_name UnitAnimationTree
extends RefCounted
## Builds the AnimationTree graph of UnitVisual: one state machine of 11 states, shared by every
## UnitVisual (parameters and playback live in each AnimationTree, not in the graph).
##
## Why 11 states and not one per animation: the state machine walks all of its transitions every
## tick, so a full mesh of 24 states (552 edges) doubled the cost of a tick. The four states with
## several clips (Air, Attack, Dodge, Hit) pick their clip with an AnimationNodeTransition inside
## (parameter `Pick/transition_request`), which costs nothing when idle. UnitVisual keeps the
## logical state names of the V1 animation list (docs/ASSET_PIPELINE.md §4): LOGICAL maps each of
## them to a machine state and a pick.
##
## Parameter paths (all under "parameters/"):
##   playback                                   AnimationNodeStateMachinePlayback
##   Locomotion/Space/blend_position            Vector2(right, forward) local velocity, m/s
##   Locomotion/Scale/scale                     playback speed matching the ground speed
##   Crouch/Space/blend_position, Crouch/Scale/scale, Sprint/Scale/scale
##   Block/Space/blend_position, Block/Scale/scale   the legs keep walking under the shield
##   Block/Raise/blend_amount                   0 guard -> 1 shield up (the upper body only)
##   <Air|Attack|Dodge|Hit>/Pick/transition_request   name of the pick (see PICKS)
##   <Attack|Dodge>/<Pick>/Seek/seek_request, Stunned/Seek/seek_request   clip time (SEEK_STATES)

## Machine states that hold several clips: state -> { pick -> clip }.
const PICKS: Dictionary = {
	"Air": {"JumpStart": "jump_start", "Fall": "jump_fall", "Land": "jump_land"},
	"Attack": {"Light1": "attack_light_1", "Light2": "attack_light_2", "Light3": "attack_light_3", "Heavy": "attack_heavy"},
	"Dodge": {"Fwd": "dodge_fwd", "Back": "dodge_back", "Side": "dodge_side"},
	"Hit": {"Front": "hit_front", "Back": "hit_back", "Head": "hit_head"},
}

## Picks whose clip time is set by the presentation each tick (a Seek node in front of the clip).
const SEEKED_PICKS: PackedStringArray = ["Attack", "Dodge"]

## The Death state is not in PICKS: its clips are those of the death variants (DeathProfile.clips()),
## given when the graph is built; UnitVisual sets the pick of the variant it chose (pick_path(&"Death")).
## Logical state -> [machine state, pick]. These are the names of UnitVisual.current_state().
const LOGICAL: Dictionary = {
	"Locomotion": ["Locomotion", ""],
	"Crouch": ["Crouch", ""],
	"Sprint": ["Sprint", ""],
	"Block": ["Block", ""],
	"JumpStart": ["Air", "JumpStart"],
	"Fall": ["Air", "Fall"],
	"Land": ["Air", "Land"],
	"Attack1": ["Attack", "Light1"],
	"Attack2": ["Attack", "Light2"],
	"Attack3": ["Attack", "Light3"],
	"HeavyCharge": ["Attack", "Heavy"],
	"HeavyHold": ["Attack", "Heavy"],
	"HeavyStrike": ["Attack", "Heavy"],
	"DodgeForward": ["Dodge", "Fwd"],
	"DodgeBack": ["Dodge", "Back"],
	"DodgeLeft": ["Dodge", "Side"],
	"DodgeRight": ["Dodge", "Side"],
	"HitFront": ["Hit", "Front"],
	"HitBack": ["Hit", "Back"],
	"HitLeft": ["Hit", "Head"],
	"HitRight": ["Hit", "Head"],
	"Stunned": ["Stunned", ""],
	"Death": ["Death", ""],
	"ShieldBash": ["ShieldBash", ""],
}

## Logical states whose clip is a single clip of a machine state of the same name.
const SINGLE_CLIPS: Dictionary = {"Stunned": "stunned", "ShieldBash": "shield_bash"}

## Logical states whose clip time is set by the presentation each tick from the combat state and
## `state_progress` (the weapon and shield data, not the clip, decide how long they last).
## State -> clip. Attacks use the markers windup_end / active_end of their clip.
const SEEK_STATES: Dictionary = {
	"Attack1": "attack_light_1",
	"Attack2": "attack_light_2",
	"Attack3": "attack_light_3",
	"HeavyCharge": "attack_heavy",
	"HeavyHold": "attack_heavy",
	"HeavyStrike": "attack_heavy",
	"DodgeForward": "dodge_fwd",
	"DodgeBack": "dodge_back",
	"DodgeLeft": "dodge_side",
	"DodgeRight": "dodge_side",
	"Stunned": "stunned",
}

const LOCOMOTION_STATES: PackedStringArray = ["Locomotion", "Crouch", "Sprint", "Block"]

## Bones the raised shield takes over from the locomotion pose (the legs keep their cycle).
const UPPER_BODY: PackedStringArray = [
	"Spine", "Chest", "UpperChest", "Neck", "Head",
	"LeftShoulder", "LeftUpperArm", "LeftLowerArm", "LeftHand",
	"RightShoulder", "RightUpperArm", "RightLowerArm", "RightHand",
]

## Hot parameter paths, written every tick (no string building).
const P_LOCOMOTION_SPACE: StringName = &"parameters/Locomotion/Space/blend_position"
const P_LOCOMOTION_SCALE: StringName = &"parameters/Locomotion/Scale/scale"
const P_BLOCK_SPACE: StringName = &"parameters/Block/Space/blend_position"
const P_BLOCK_SCALE: StringName = &"parameters/Block/Scale/scale"
const P_BLOCK_RAISE: StringName = &"parameters/Block/Raise/blend_amount"
const P_CROUCH_SPACE: StringName = &"parameters/Crouch/Space/blend_position"
const P_CROUCH_SCALE: StringName = &"parameters/Crouch/Scale/scale"
const P_SPRINT_SCALE: StringName = &"parameters/Sprint/Scale/scale"

static var _cache: Dictionary = {}
static var _paths: Dictionary = {}


## Logical state names (the V1 list).
static func all_states() -> PackedStringArray:
	var names: PackedStringArray = PackedStringArray()
	for n: String in LOGICAL:
		names.append(n)
	return names


## Machine state of a logical state.
static func machine_state(logical: StringName) -> StringName:
	return StringName(LOGICAL[String(logical)][0])


## Pick of a logical state ("" when its machine state has a single clip).
static func pick_of(logical: StringName) -> String:
	return LOGICAL[String(logical)][1]


## Library clip played by a logical state.
static func clip_of(logical: StringName) -> String:
	var entry: Array = LOGICAL[String(logical)]
	if PICKS.has(entry[0]):
		return PICKS[entry[0]][entry[1]]
	if SINGLE_CLIPS.has(String(logical)):
		return SINGLE_CLIPS[String(logical)]
	return ""


## Cached path of the clip-time parameter of a seek-driven logical state.
static func seek_path(logical: StringName) -> StringName:
	var entry: Array = LOGICAL[String(logical)]
	if entry[1] == "":
		return param(entry[0], &"Seek", &"seek_request")
	return param(entry[0], StringName(entry[1]), &"Seek/seek_request")


## Cached path of the Pick request of a machine state with several clips.
static func pick_path(machine_name: StringName) -> StringName:
	return param(machine_name, &"Pick", &"transition_request")


## Cached parameter path "parameters/<state>/<node>/<property>" (no string formatting per tick).
static func param(state: StringName, node: StringName, property: StringName) -> StringName:
	var key: String = "%s/%s/%s" % [state, node, property]
	if not _paths.has(key):
		_paths[key] = StringName("parameters/" + key)
	return _paths[key]


## Returns the shared state machine for a tuning resource and a set of ring speeds
## (walk, run, crouch speeds of the unit's UnitStats, m/s).
static func get_root(tuning: UnitVisualTuning, walk_speed: float = -1.0, run_speed: float = -1.0, crouch_speed: float = -1.0, death_clips: PackedStringArray = PackedStringArray()) -> AnimationNodeStateMachine:
	var walk: float = walk_speed if walk_speed > 0.0 else tuning.walk_ring_speed
	var run: float = run_speed if run_speed > 0.0 else tuning.run_ring_speed
	var crouch: float = crouch_speed if crouch_speed > 0.0 else tuning.crouch_ring_speed
	var key: String = "%d/%.3f/%.3f/%.3f/%s" % [tuning.get_instance_id(), walk, run, crouch, ",".join(death_clips)]
	if not _cache.has(key):
		_cache[key] = _build(tuning, walk, run, crouch, death_clips)
	return _cache[key]


static func _animation(clip: String, backward: bool = false) -> AnimationNodeAnimation:
	var node := AnimationNodeAnimation.new()
	node.animation = clip
	if backward:
		node.play_mode = AnimationNodeAnimation.PLAY_MODE_BACKWARD
	return node


static func _scaled(source: AnimationRootNode, source_name: String) -> AnimationNodeBlendTree:
	var tree := AnimationNodeBlendTree.new()
	var scale := AnimationNodeTimeScale.new()
	tree.add_node(source_name, source, Vector2(0, 0))
	tree.add_node("Scale", scale, Vector2(300, 0))
	tree.connect_node("Scale", 0, source_name)
	tree.connect_node("output", 0, "Scale")
	return tree


static func _seekable(clip: String) -> AnimationNodeBlendTree:
	var tree := AnimationNodeBlendTree.new()
	tree.add_node("Clip", _animation(clip), Vector2(0, 0))
	tree.add_node("Seek", AnimationNodeTimeSeek.new(), Vector2(300, 0))
	tree.connect_node("Seek", 0, "Clip")
	tree.connect_node("output", 0, "Seek")
	return tree


## Block: the locomotion pose with the upper body blended towards the shield guard.
static func _block(walk: float, run: float) -> AnimationNodeBlendTree:
	var tree := AnimationNodeBlendTree.new()
	tree.add_node("Space", _locomotion_space(walk, run), Vector2(0, 0))
	tree.add_node("Scale", AnimationNodeTimeScale.new(), Vector2(250, 0))
	tree.add_node("Shield", _animation("block_hold"), Vector2(250, 150))
	var raise := AnimationNodeBlend2.new()
	raise.filter_enabled = true
	for bone: String in UPPER_BODY:
		raise.set_filter_path(NodePath("%GeneralSkeleton:" + bone), true)
	tree.add_node("Raise", raise, Vector2(500, 0))
	tree.connect_node("Scale", 0, "Space")
	tree.connect_node("Raise", 0, "Scale")
	tree.connect_node("Raise", 1, "Shield")
	tree.connect_node("output", 0, "Raise")
	return tree


## 8 directions x 2 rings (walk, run) + rest, axes (right, forward) in m/s.
static func _locomotion_space(walk: float, run: float) -> AnimationNodeBlendSpace2D:
	var space := AnimationNodeBlendSpace2D.new()
	space.min_space = Vector2(-run, -run)
	space.max_space = Vector2(run, run)
	space.snap = Vector2(0.1, 0.1)
	space.add_blend_point(_animation("idle"), Vector2.ZERO, -1, &"idle")
	for ring: Array in [["walk", walk], ["run", run]]:
		for i in 8:
			var angle: float = i * TAU / 8.0
			var dir := Vector2(sin(angle), cos(angle))
			# Moving backwards (behind the hips) plays the clip reversed; the strafe twist of
			# StrafeTwistModifier turns the legs for the sideways directions.
			var backward: bool = dir.y < -0.1
			space.add_blend_point(_animation(ring[0], backward), (dir * float(ring[1])).snappedf(0.001), -1, StringName("%s_%d" % [ring[0], i]))
	return space


static func _crouch_space(crouch: float) -> AnimationNodeBlendSpace1D:
	var space := AnimationNodeBlendSpace1D.new()
	space.min_space = 0.0
	space.max_space = crouch
	space.add_blend_point(_animation("crouch_idle"), 0.0, -1, &"idle")
	space.add_blend_point(_animation("crouch_walk"), crouch, -1, &"walk")
	return space


static func _picker(machine_name: String, tuning: UnitVisualTuning) -> AnimationNodeBlendTree:
	var tree := AnimationNodeBlendTree.new()
	var picks: Dictionary = PICKS[machine_name]
	var pick := AnimationNodeTransition.new()
	pick.input_count = picks.size()
	pick.xfade_time = float(tuning.pick_xfade_overrides.get(machine_name, 0.0))
	pick.allow_transition_to_self = true # a second hit restarts the reaction
	var index: int = 0
	for pick_name: String in picks:
		var clip: String = picks[pick_name]
		tree.add_node(pick_name, _seekable(clip) if SEEKED_PICKS.has(machine_name) else _animation(clip), Vector2(0, index * 120))
		pick.set_input_name(index, pick_name)
		index += 1
	tree.add_node("Pick", pick, Vector2(300, 0))
	index = 0
	for pick_name: String in picks:
		tree.connect_node("Pick", index, pick_name)
		index += 1
	tree.connect_node("output", 0, "Pick")
	return tree


## The Death state: one clip per death variant behind a Pick (a transition node by clip name).
static func _death_picker(clips: PackedStringArray) -> AnimationNodeBlendTree:
	var tree := AnimationNodeBlendTree.new()
	var pick := AnimationNodeTransition.new()
	pick.input_count = maxi(clips.size(), 1)
	pick.xfade_time = 0.0
	pick.allow_transition_to_self = true # a death chosen after the state was entered restarts the clip
	for i: int in pick.input_count:
		var clip: String = clips[i] if i < clips.size() else "idle"
		tree.add_node(clip, _animation(clip), Vector2(0, i * 120))
		pick.set_input_name(i, clip)
	tree.add_node("Pick", pick, Vector2(300, 0))
	for i: int in pick.input_count:
		tree.connect_node("Pick", i, pick.get_input_name(i))
	tree.connect_node("output", 0, "Pick")
	return tree


static func _build(tuning: UnitVisualTuning, walk: float, run: float, crouch: float, death_clips: PackedStringArray) -> AnimationNodeStateMachine:
	var machine := AnimationNodeStateMachine.new()
	var nodes: Dictionary = {}
	nodes["Locomotion"] = _scaled(_locomotion_space(walk, run), "Space")
	nodes["Crouch"] = _scaled(_crouch_space(crouch), "Space")
	nodes["Sprint"] = _scaled(_animation("sprint"), "Clip")
	nodes["Block"] = _block(walk, run)
	for machine_name: String in PICKS:
		nodes[machine_name] = _picker(machine_name, tuning)
	nodes["Stunned"] = _seekable("stunned")
	nodes["Death"] = _death_picker(death_clips)
	nodes["ShieldBash"] = _animation("shield_bash")
	var row: int = 0
	for state: String in nodes:
		machine.add_node(state, nodes[state], Vector2((row % 6) * 260, (row / 6) * 120))
		row += 1
	# Full mesh of the 11 states (110 edges): any state can go to any other, and travel() takes
	# the direct edge, fading over the destination's own time.
	for to: String in nodes:
		var fade: float = float(tuning.xfade_overrides.get(to, tuning.xfade_default))
		for from: String in nodes:
			if from == to:
				continue
			var edge := AnimationNodeStateMachineTransition.new()
			edge.xfade_time = fade
			machine.add_transition(from, to, edge)
	var start := AnimationNodeStateMachineTransition.new()
	start.xfade_time = 0.0
	start.advance_mode = AnimationNodeStateMachineTransition.ADVANCE_MODE_AUTO
	machine.add_transition("Start", "Locomotion", start)
	return machine
