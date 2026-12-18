extends TestSuite
## Phase 2b: the string hand of an archer (the Mediterranean grip of the medieval archers, presentation only): the wrist straight on the
## forearm in every state of the shot, the arrow held by the nock between the thumb and the index while it is taken from the bag and
## put on the string, the string hooked by the index, the middle finger and the ring finger from the tension to the loose (the index above
## the arrow, the middle finger under it, their tips at the string), the hand open after the loose, the fingers clear of the head.

## The most the hand bone may be off the line of the forearm (degrees), at every tick of the shot.
const WRIST_LIMIT := 5.0 + BodyGaps.WRIST
## The fingertips that hook the string are this near it (m), the arrow between them; aiming steeply up (the forearm far from the line of the
## arrow, the bent string) the best the arm allows: a little wider.
const HOOK_LIMIT := 0.02 + BodyGaps.FINGER
const HOOK_LIMIT_STEEP := 0.032 + BodyGaps.HOOK_STEEP
## The thumb and the index hold the nock this near its end (m).
const PINCH_LIMIT := 0.02 + BodyGaps.FINGER
const PITCHES: Array[float] = [-45.0, 0.0, 40.0, 60.0]
## The fingertips go this deep into the head at most (m).
const HEAD_LIMIT := 0.01 + BodyGaps.HEAD_CLEARANCE

var fx: Phase2Fixture
var _lane: int = 0
var _profile: BodyClearanceProfile = preload("res://game/data/visual/body_clearance_profile.tres")


func before_all() -> void:
	fx = Phase2Fixture.new()
	fx.greybox = false
	await fx.setup(tree)


func after_all() -> void:
	await fx.teardown()
	ProjectileSystem.reset()


func _tough() -> UnitStats:
	var stats := UnitStats.new()
	stats.max_health = 1.0e9
	return stats


func _distance_to_segment(point: Vector3, a: Vector3, b: Vector3) -> float:
	var ab := b - a
	var t := clampf((point - a).dot(ab) / maxf(ab.length_squared(), 0.000001), 0.0, 1.0)
	return point.distance_to(a + ab * t)


## One archer playing a whole shot at `pitch` degrees; calls `sample.call(archer, view, skeleton, tick)` after every tick from the
## 25th (the arms are all in the pose of the bow by then).
func _play(pitch: float, first_person: bool, sample: Callable, ticks: int = 330) -> void:
	_lane += 1
	ProjectileSystem.reset()
	var script := ScriptedController.new().look(0, 0.0, deg_to_rad(pitch)).attack(5, 270)
	var archer := fx.spawn(Vector3(1800.0 + 20.0 * float(_lane % 60), 0.0, 2700.0), 0.0, 130 + _lane, script, 0, _tough())
	archer.equipment.slot = Unit.WeaponSlot.BOW
	archer.ranged.reset()
	var visual := archer.visual as UnitVisual
	visual.set_first_person(first_person)
	var view: RangedView = visual._ranged_view
	var skeleton := visual.get_skeleton()
	var units: Array[Unit] = [archer]
	for tick_index: int in ticks:
		fx.step(units, 1)
		if tick_index >= 25:
			sample.call(archer, view, skeleton, tick_index)
	archer.free()
	ProjectileSystem.reset()


func _hand(skeleton: Skeleton3D) -> Transform3D:
	return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("RightHand"))


## The angle (degrees) between the axis of the hand bone (the fingers) and the forearm (elbow to wrist).
func _wrist_angle(skeleton: Skeleton3D) -> float:
	var hand := _hand(skeleton)
	var elbow: Vector3 = skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("RightLowerArm")).origin
	return rad_to_deg(hand.basis.y.angle_to(hand.origin - elbow))


func test_the_wrist_is_straight_on_the_forearm_in_every_state_of_the_shot() -> bool:
	var table: Array[String] = []
	for first_person: bool in [false, true]:
		for pitch: float in PITCHES:
			var worst: Array = [0.0, ""]
			var sample := func(archer: Unit, _view: RangedView, skeleton: Skeleton3D, _tick: int) -> void:
				var angle := _wrist_angle(skeleton)
				if angle > float(worst[0]):
					worst[0] = angle
					worst[1] = "%s %d%%" % [UnitRanged.State.keys()[archer.ranged.state], roundi(archer.ranged.tension * 100.0)]
			_play(pitch, first_person, sample)
			check(float(worst[0]) <= WRIST_LIMIT, "%s, %+.0f degrees: the wrist is never more than %.0f degrees off the line of the forearm (%.1f, %s)" % ["first person" if first_person else "third person", pitch, WRIST_LIMIT, worst[0], worst[1]])
			table.append("%s %+.0f: %.1f" % ["1P" if first_person else "3P", pitch, worst[0]])
	print("  WRIST angle to the forearm (degrees, worst of the shot): ", " | ".join(table))
	return true


## The offsets of the tips of the index and the middle finger from the line of the arrow: [up, distance to the string], the index above.
func _hook_facts(view: RangedView, skeleton: Skeleton3D) -> Dictionary:
	var arrow: Array = view.shapes["arrow"]
	var tail: Vector3 = arrow[0]
	var axis: Vector3 = ((arrow[1] as Vector3) - tail).normalized()
	var up: Vector3 = (view._bow.global_transform.basis * Vector3.UP)
	up = (up - axis * up.dot(axis)).normalized()
	var string: Array = view.shapes["string"]
	var facts: Dictionary = {}
	for finger: Array in [["index", HandPose.INDEX], ["middle", HandPose.MIDDLE], ["ring", HandPose.RING], ["thumb", HandPose.THUMB], ["little", HandPose.LITTLE]]:
		var tip: Vector3 = view._hand.tip_in_world(int(finger[1]))
		var from_axis := tip - (tail + axis * (tip - tail).dot(axis))
		var near := minf(_distance_to_segment(tip, string[0][0], string[0][1]), _distance_to_segment(tip, string[1][0], string[1][1]))
		facts[finger[0]] = [from_axis.dot(up), near]
	return facts


func test_the_string_is_hooked_by_the_index_and_the_middle_finger_with_the_arrow_between_them() -> bool:
	var table: Array[String] = []
	for first_person: bool in [false, true]:
		for pitch: float in PITCHES:
			var worst_near: Array = [0.0, ""]
			var checked: Array[int] = [0]
			var order_ok: Array[bool] = [true]
			var sample := func(archer: Unit, view: RangedView, skeleton: Skeleton3D, _tick: int) -> void:
				var ranged := archer.ranged
				if view.shapes.is_empty() or (view.shapes["arrow"] as Array).is_empty() or not ranged.nocked or ranged.state == UnitRanged.State.NOCKING:
					return
				if ranged.state != UnitRanged.State.HELD and ranged.tension < 0.1:
					return # the first ticks of the draw: the fingers are still going from the nock to the hook
				var facts := _hook_facts(view, skeleton)
				checked[0] += 1
				for finger: String in ["index", "middle"]:
					var near: float = facts[finger][1]
					if near > float(worst_near[0]):
						worst_near[0] = near
						worst_near[1] = "%s %d%% %s" % [UnitRanged.State.keys()[ranged.state], roundi(ranged.tension * 100.0), finger]
				if not (float(facts["index"][0]) > -BodyGaps.INDEX_BACK and float(facts["middle"][0]) < BodyGaps.MIDDLE_ABOVE and float(facts["index"][0]) > float(facts["ring"][0])):
					order_ok[0] = false
					print("  ORDER ", UnitRanged.State.keys()[ranged.state], " ", roundi(ranged.tension * 100.0), "% index ", snappedf(float(facts["index"][0]) * 100.0, 0.1), " middle ", snappedf(float(facts["middle"][0]) * 100.0, 0.1), " ring ", snappedf(float(facts["ring"][0]) * 100.0, 0.1))
			_play(pitch, first_person, sample)
			var label := "%s, %+.0f degrees" % ["first person" if first_person else "third person", pitch]
			check(checked[0] > 100, "%s: the hook was sampled over the draw and the hold (%d ticks)" % [label, checked[0]])
			var limit := HOOK_LIMIT if pitch < 50.0 else HOOK_LIMIT_STEEP
			check(float(worst_near[0]) <= limit, "%s: the tips of the index and the middle finger are within %.1f cm of the string (%.1f cm, %s)" % [label, limit * 100.0, float(worst_near[0]) * 100.0, worst_near[1]])
			check(order_ok[0], "%s: the index is above the arrow, the middle finger under it, the ring finger lower still" % label)
			table.append("%s %+.0f: %.1f cm" % ["1P" if first_person else "3P", pitch, float(worst_near[0]) * 100.0])
	print("  HOOK farthest fingertip from the string: ", " | ".join(table))
	return true


func test_the_arrow_is_pinched_by_its_nock_between_the_thumb_and_the_index_while_nocking() -> bool:
	var table: Array[String] = []
	for pitch: float in [-30.0, 0.0, 40.0]:
		var worst: Array = [0.0, 0.0, 0.0] # thumb, index, between them
		var checked: Array[int] = [0]
		var sample := func(archer: Unit, view: RangedView, _skeleton: Skeleton3D, _tick: int) -> void:
			var ranged := archer.ranged
			if ranged.state != UnitRanged.State.NOCKING or ranged.nock_progress() < 0.45 or view.shapes.is_empty() or (view.shapes["arrow"] as Array).is_empty():
				return
			var tail: Vector3 = (view.shapes["arrow"] as Array)[0]
			var thumb: Vector3 = view._hand.tip_in_world(HandPose.THUMB)
			var index: Vector3 = view._hand.tip_in_world(HandPose.INDEX)
			checked[0] += 1
			worst[0] = maxf(float(worst[0]), thumb.distance_to(tail))
			worst[1] = maxf(float(worst[1]), index.distance_to(tail))
			worst[2] = maxf(float(worst[2]), thumb.distance_to(index))
		_play(pitch, false, sample)
		check(checked[0] > 30, "%+.0f degrees: the nocking was sampled (%d ticks)" % [pitch, checked[0]])
		check(float(worst[0]) <= PINCH_LIMIT and float(worst[1]) <= PINCH_LIMIT, "%+.0f degrees: the tips of the thumb and the index are at the nock of the arrow (%.1f and %.1f cm)" % [pitch, float(worst[0]) * 100.0, float(worst[1]) * 100.0])
		check(float(worst[2]) <= PINCH_LIMIT, "%+.0f degrees: and meet each other (%.1f cm)" % [pitch, float(worst[2]) * 100.0])
		table.append("%+.0f: thumb %.1f index %.1f cm" % [pitch, float(worst[0]) * 100.0, float(worst[1]) * 100.0])
	print("  PINCH tips from the nock (worst while nocking): ", " | ".join(table))
	return true


func test_the_hand_opens_when_the_string_is_let_go_and_is_not_a_fist_at_rest() -> bool:
	for pitch: float in [0.0, 40.0]:
		var open_reach: Array = [INF] # the shortest hand (wrist to index tip, m) while it is open after the loose
		var hooked_reach: Array = [0.0]
		var rest_reach: Array = [INF]
		var sample := func(archer: Unit, view: RangedView, skeleton: Skeleton3D, _tick: int) -> void:
			var ranged := archer.ranged
			var reach: float = view._hand.tip_in_world(HandPose.INDEX).distance_to(_hand(skeleton).origin)
			if ranged.state == UnitRanged.State.HELD:
				hooked_reach[0] = maxf(float(hooked_reach[0]), reach)
			elif ranged.ticks_since_loose >= 6 and ranged.ticks_since_loose < view._hand_profile.open_ticks - 2:
				open_reach[0] = minf(float(open_reach[0]), reach)
			elif ranged.state == UnitRanged.State.READY and ranged.ticks_since_loose > 100:
				rest_reach[0] = minf(float(rest_reach[0]), reach)
		_play(pitch, false, sample, 400)
		check(float(open_reach[0]) >= 0.215 * BodyGaps.HAND, "%+.0f degrees: after the loose the fingers are open (index tip %.1f cm from the wrist)" % [pitch, float(open_reach[0]) * 100.0])
		check(float(hooked_reach[0]) <= 0.15, "%+.0f degrees: and hooked while the string is held (%.1f cm)" % [pitch, float(hooked_reach[0]) * 100.0])
		check(float(rest_reach[0]) >= 0.17 * BodyGaps.HAND and float(rest_reach[0]) <= 0.215, "%+.0f degrees: at rest the hand is loose, not a fist, not stretched (%.1f cm)" % [pitch, float(rest_reach[0]) * 100.0])
	return true


## The hand turns smoothly: between two ticks it turns by this many degrees at most (`RangedView.HAND_TURN_PER_TICK`: it follows the forearm, which the elbow swings by 60 degrees and more in a tick as the string goes; a flip is 90 or more).
const TURN_LIMIT := 31.0


func test_the_hand_never_flips_between_two_ticks() -> bool:
	var table: Array[String] = []
	for pitch: float in PITCHES:
		var worst: Array = [0.0, ""]
		var before: Array[Basis] = []
		var sample := func(archer: Unit, _view: RangedView, skeleton: Skeleton3D, _tick: int) -> void:
			var now := _hand(skeleton).basis
			if not before.is_empty():
				var angle := rad_to_deg(Quaternion(before[0].orthonormalized()).angle_to(Quaternion(now.orthonormalized())))
				if angle > float(worst[0]):
					worst[0] = angle
					worst[1] = "%s %d%% (%d ticks since the loose)" % [UnitRanged.State.keys()[archer.ranged.state], roundi(archer.ranged.tension * 100.0), mini(archer.ranged.ticks_since_loose, 999)]
				before[0] = now
			else:
				before.append(now)
		_play(pitch, false, sample, 450)
		check(float(worst[0]) <= TURN_LIMIT, "%+.0f degrees: the hand turns by %.0f degrees at most between two ticks (%.1f, %s)" % [pitch, TURN_LIMIT, worst[0], worst[1]])
		table.append("%+.0f: %.1f" % [pitch, worst[0]])
	print("  HAND turn per tick (degrees, worst): ", " | ".join(table))
	return true


## Once the arm hangs again the hand hangs with it: the fingers down, the palm to the thigh, the thumb to the front (the hand rolled back from
## the roll of the string, where the palm faces the face).
func test_the_hand_hangs_with_the_palm_to_the_thigh_at_rest() -> bool:
	for pitch: float in [0.0, 40.0]:
		var worst: Array = [1.0, 1.0, 1.0] # the least: palm to the thigh, thumb side to the front, fingers down
		var counted: Array[int] = [0]
		var sample := func(archer: Unit, _view: RangedView, skeleton: Skeleton3D, _tick: int) -> void:
			var ranged := archer.ranged
			if ranged.state != UnitRanged.State.READY or ranged.ticks_since_loose < 100:
				return
			var hand := _hand(skeleton)
			var body := archer.global_transform.basis
			counted[0] += 1
			worst[0] = minf(float(worst[0]), hand.basis.z.dot(body * Vector3.LEFT))
			worst[1] = minf(float(worst[1]), hand.basis.x.dot(body * Vector3.FORWARD))
			worst[2] = minf(float(worst[2]), hand.basis.y.dot(Vector3.DOWN))
		_play(pitch, false, sample, 450)
		check(counted[0] > 20, "%+.0f degrees: the hand at rest was sampled (%d ticks)" % [pitch, counted[0]])
		check(float(worst[0]) >= 0.5 - BodyGaps.REST_ORIENT and float(worst[1]) >= 0.5 - BodyGaps.REST_ORIENT and float(worst[2]) >= 0.5 - BodyGaps.REST_ORIENT, "%+.0f degrees: at rest the palm is to the thigh (%.2f), the thumb side to the front (%.2f), the fingers down (%.2f)" % [pitch, worst[0], worst[1], worst[2]])
	return true


## The fingertips of the string hand stay out of the head at the hold (third person): the hand lies against the jaw, not in the face.
func test_the_fingers_of_the_string_hand_stay_out_of_the_head() -> bool:
	var table: Array[String] = []
	for pitch: float in PITCHES:
		var worst: Array = [0.0, ""]
		var sample := func(archer: Unit, view: RangedView, skeleton: Skeleton3D, _tick: int) -> void:
			var ranged := archer.ranged
			if ranged.state != UnitRanged.State.DRAWING and ranged.state != UnitRanged.State.HELD:
				return
			var head: Vector3 = BodyClearance.body_points(skeleton, _profile)[0]
			for finger: Array in [["index", HandPose.INDEX], ["middle", HandPose.MIDDLE], ["ring", HandPose.RING], ["thumb", HandPose.THUMB], ["little", HandPose.LITTLE]]:
				var depth: float = _profile.head_radius - view._hand.tip_in_world(int(finger[1])).distance_to(head)
				if depth > float(worst[0]):
					worst[0] = depth
					worst[1] = "%s %s %d%%" % [finger[0], UnitRanged.State.keys()[ranged.state], roundi(ranged.tension * 100.0)]
		_play(pitch, false, sample)
		check(float(worst[0]) <= HEAD_LIMIT, "%+.0f degrees: no fingertip goes more than %.0f mm into the head (%.1f cm, %s)" % [pitch, HEAD_LIMIT * 1000.0, float(worst[0]) * 100.0, worst[1]])
		table.append("%+.0f: %.1f cm" % [pitch, float(worst[0]) * 100.0])
	print("  FINGERS deepest fingertip in the head sphere: ", " | ".join(table))
	return true
