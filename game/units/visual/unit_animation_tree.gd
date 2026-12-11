class_name UnitAnimationTree
extends RefCounted
## Builds the AnimationTree graph of UnitVisual: one state machine whose states are the V1
## animation list (docs/ASSET_PIPELINE.md §4). The graph is built once and shared by every
## UnitVisual (parameters and playback live in each AnimationTree, not in the graph).
##
## Parameter paths (all under "parameters/"):
##   playback                                   AnimationNodeStateMachinePlayback
##   Locomotion/Space/blend_position            Vector2(right, forward) local velocity, m/s
##   Locomotion/Scale/scale                     playback speed matching the ground speed
##   Crouch/Space/blend_position                float, speed in m/s
##   Crouch/Scale/scale, Sprint/Scale/scale
##   <AttackState>/Seek/seek_request            clip time, set every tick (see SEEK_STATES)

## State name -> clip of the animation library. Order is the order of the docs.
const CLIP_STATES: Dictionary = {
	"JumpStart": "jump_start",
	"Fall": "jump_fall",
	"Land": "jump_land",
	"BlockEnter": "block_enter",
	"BlockHold": "block_hold",
	"BlockImpact": "block_impact",
	"DodgeForward": "dodge_roll",
	"DodgeBack": "dodge_roll",
	"DodgeLeft": "dodge_roll",
	"DodgeRight": "dodge_roll",
	"Stunned": "stunned",
	"ShieldBash": "shield_bash",
	"HitFront": "hit_front",
	"HitBack": "hit_back",
	"HitLeft": "hit_head",
	"HitRight": "hit_head",
	"Death": "death",
}

## States whose clip time is set by the presentation each tick (attack timing comes from the
## weapon data, not from the clip). State name -> clip.
const SEEK_STATES: Dictionary = {
	"Attack1": "attack_light_1",
	"Attack2": "attack_light_2",
	"Attack3": "attack_light_3",
	"HeavyCharge": "attack_heavy",
	"HeavyHold": "attack_heavy",
	"HeavyStrike": "attack_heavy",
}

const LOCOMOTION_STATES: PackedStringArray = ["Locomotion", "Crouch", "Sprint"]

static var _cache: Dictionary = {}


static func all_states() -> PackedStringArray:
	var names: PackedStringArray = LOCOMOTION_STATES.duplicate()
	for n: String in CLIP_STATES:
		names.append(n)
	for n: String in SEEK_STATES:
		names.append(n)
	return names


## Returns the shared state machine for a tuning resource (cached per tuning).
static func get_root(tuning: UnitVisualTuning) -> AnimationNodeStateMachine:
	var key: int = tuning.get_instance_id()
	if not _cache.has(key):
		_cache[key] = _build(tuning)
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


## 8 directions x 2 rings (walk, run) + rest, axes (right, forward) in m/s.
static func _locomotion_space(tuning: UnitVisualTuning) -> AnimationNodeBlendSpace2D:
	var space := AnimationNodeBlendSpace2D.new()
	var reach: float = tuning.run_ring_speed
	space.min_space = Vector2(-reach, -reach)
	space.max_space = Vector2(reach, reach)
	space.snap = Vector2(0.1, 0.1)
	space.add_blend_point(_animation("idle_armed"), Vector2.ZERO, -1, &"idle")
	for ring: Array in [["walk", tuning.walk_ring_speed], ["run", tuning.run_ring_speed]]:
		for i in 8:
			var angle: float = i * TAU / 8.0
			var dir := Vector2(sin(angle), cos(angle))
			# Moving backwards (behind the hips) plays the clip reversed; the strafe twist
			# of StrafeTwistModifier turns the legs for the sideways directions.
			var backward: bool = dir.y < -0.1
			space.add_blend_point(_animation(ring[0], backward), (dir * float(ring[1])).snappedf(0.001), -1, StringName("%s_%d" % [ring[0], i]))
	return space


static func _crouch_space(tuning: UnitVisualTuning) -> AnimationNodeBlendSpace1D:
	var space := AnimationNodeBlendSpace1D.new()
	space.min_space = 0.0
	space.max_space = tuning.crouch_clip_speed
	space.add_blend_point(_animation("crouch_idle"), 0.0, -1, &"idle")
	space.add_blend_point(_animation("crouch_walk"), tuning.crouch_clip_speed, -1, &"walk")
	return space


static func _build(tuning: UnitVisualTuning) -> AnimationNodeStateMachine:
	var machine := AnimationNodeStateMachine.new()
	var nodes: Dictionary = {}
	nodes["Locomotion"] = _scaled(_locomotion_space(tuning), "Space")
	nodes["Crouch"] = _scaled(_crouch_space(tuning), "Space")
	nodes["Sprint"] = _scaled(_animation("sprint"), "Clip")
	for state: String in CLIP_STATES:
		nodes[state] = _animation(CLIP_STATES[state])
	for state: String in SEEK_STATES:
		nodes[state] = _seekable(SEEK_STATES[state])
	var row: int = 0
	for state: String in nodes:
		machine.add_node(state, nodes[state], Vector2((row % 6) * 260, (row / 6) * 120))
		row += 1
	# Full mesh: any state can go to any other (travel() takes the direct edge, fading over
	# the destination's own time).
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
