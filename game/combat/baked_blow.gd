class_name BakedBlow
extends Resource
## One blow of one weapon, baked from the animation that is DRAWN at level 0 (tools/bake_blades.gd): where the blade is at every
## sub-step of every tick of the active phase, and where the body and the shield are at every tick of the three phases of the blow.
## The simulation reads this and nothing else: no skeleton, no AnimationTree, no level of detail (docs/TECH.md 5.10).
##
## Everything is in the frame of the unit (x right, y up, the unit looks towards -z) and laid out in flat packed arrays, so that the
## data can go as it is to a native core (`sim-cpp`): one blade sample is the same index in every array of the blade.

## Landmarks of the body per tick, in this order (the unit frame, metres); the last two are the solid shield: its centre, then
## (yaw degrees, pitch degrees, 0) in the convention of UnitSolid (z forward is positive there).
enum Pose { HEAD, TRUNK_BOTTOM, TRUNK_TOP, SHOULDER_L, SHOULDER_R, HAND_L, HAND_R, HIP_L, HIP_R, FOOT_L, FOOT_R, SHIELD_POSITION, SHIELD_ANGLES }
const POSE_POINTS: int = 13

## Unit.AttackKind and the combo index (0 for a heavy blow), and the clip the visual plays for it.
@export var kind: int = 0
@export var combo: int = 0
@export var clip: String = ""
## The durations that were baked (physics ticks, from the WeaponData at bake time): a weapon whose .tres gives others is stale.
@export var windup_ticks: int = 0
@export var active_ticks: int = 0
@export var recovery_ticks: int = 0
## Sub-steps per tick of the active phase. Sample `i` is the blade at the end of sub-step `i`: 0 at the end of the windup, then
## `samples_per_tick` per tick, so `active_ticks * samples_per_tick + 1` samples.
@export var samples_per_tick: int = 4
## Samples of the animation the bake replaced by the middle of their neighbours (a one-instant glitch of the clip, see tools/bake_blades.gd).
@export var despiked: int = 0

@export_group("Blade (active phase)")
## The origin of the weapon (the pommel, in the hand), the unit vector along the blade (from the guard to the tip), and the unit
## vector across it towards the cutting edge. The simulation rebuilds the guard, the tip and the edge from these and the numbers of
## the WeaponData (grip, length, width), so that the reach comes from the .tres.
@export var grip: PackedVector3Array = PackedVector3Array()
@export var axis: PackedVector3Array = PackedVector3Array()
@export var edge: PackedVector3Array = PackedVector3Array()
## As baked, for the debug drawing and the checks: the guard, the tip, and two points on the cutting edge (near the guard and at
## the tip), for the weapon geometry that was baked.
@export var guard: PackedVector3Array = PackedVector3Array()
@export var tip: PackedVector3Array = PackedVector3Array()
@export var edge_near: PackedVector3Array = PackedVector3Array()
@export var edge_far: PackedVector3Array = PackedVector3Array()

@export_group("Body and shield (end of each tick)")
## `POSE_POINTS` vectors per tick: `windup_ticks`, `active_ticks` and `recovery_ticks` ticks.
@export var windup_pose: PackedVector3Array = PackedVector3Array()
@export var active_pose: PackedVector3Array = PackedVector3Array()
@export var recovery_pose: PackedVector3Array = PackedVector3Array()


func sample_count() -> int:
	return grip.size()


## Index of the first landmark of tick `tick` of the phase (clamped: a heavy blow held past its charge keeps its last pose).
func pose_index(phase_ticks: int, tick: int) -> int:
	return clampi(tick, 0, maxi(phase_ticks - 1, 0)) * POSE_POINTS


func windup_landmark(tick: int, point: int) -> Vector3:
	return windup_pose[pose_index(windup_ticks, tick) + point]


func active_landmark(tick: int, point: int) -> Vector3:
	return active_pose[pose_index(active_ticks, tick) + point]


func recovery_landmark(tick: int, point: int) -> Vector3:
	return recovery_pose[pose_index(recovery_ticks, tick) + point]


## What is missing or wrong with the arrays (empty when the data is whole).
func problems() -> PackedStringArray:
	var out := PackedStringArray()
	var count := active_ticks * samples_per_tick + 1
	for entry: Array in [["grip", grip], ["axis", axis], ["edge", edge], ["guard", guard], ["tip", tip], ["edge_near", edge_near], ["edge_far", edge_far]]:
		if (entry[1] as PackedVector3Array).size() != count:
			out.append("%s has %d samples, %d expected" % [entry[0], (entry[1] as PackedVector3Array).size(), count])
	if windup_pose.size() != windup_ticks * POSE_POINTS:
		out.append("windup_pose has %d vectors, %d expected" % [windup_pose.size(), windup_ticks * POSE_POINTS])
	if active_pose.size() != active_ticks * POSE_POINTS:
		out.append("active_pose has %d vectors, %d expected" % [active_pose.size(), active_ticks * POSE_POINTS])
	if recovery_pose.size() != recovery_ticks * POSE_POINTS:
		out.append("recovery_pose has %d vectors, %d expected" % [recovery_pose.size(), recovery_ticks * POSE_POINTS])
	for entry: Array in [["windup_pose", windup_pose], ["active_pose", active_pose], ["recovery_pose", recovery_pose]]:
		var poses: PackedVector3Array = entry[1]
		for tick: int in poses.size() / POSE_POINTS:
			if poses[tick * POSE_POINTS + Pose.HEAD] == Vector3.ZERO or poses[tick * POSE_POINTS + Pose.SHIELD_POSITION] == Vector3.ZERO:
				out.append("%s tick %d was never recorded" % [entry[0], tick])
				break
	return out


## The landmark `point` (a `Pose`) at the end of tick `tick` of the phase `state` (a Unit.CombatState: WINDUP, ACTIVE or RECOVERY).
func landmark(state: int, tick: int, point: int) -> Vector3:
	match state:
		Unit.CombatState.WINDUP:
			return windup_landmark(tick, point)
		Unit.CombatState.ACTIVE:
			return active_landmark(tick, point)
	return recovery_landmark(tick, point)


## The blow `unit` is performing now (WINDUP, ACTIVE or RECOVERY), or null: no weapon, no baked blows, another state.
static func of_unit(unit: Unit) -> BakedBlow:
	var state := unit.combat.state
	if state != Unit.CombatState.WINDUP and state != Unit.CombatState.ACTIVE and state != Unit.CombatState.RECOVERY:
		return null
	var weapon := unit.equipment.weapon
	if weapon == null or weapon.baked_blows == null:
		return null
	var blow := weapon.baked_blows.blow(unit.combat.attack_kind, unit.combat.combo_index)
	if blow == null or blow.windup_pose.size() != blow.windup_ticks * POSE_POINTS or blow.active_pose.is_empty():
		return null
	return blow
