extends TestSuite
## Phase 2b: the arms of an archer stay out of its own head, neck and trunk, in every state of the bow and of the crossbow, at
## every aim, in the third and the first person, with and without the body turned (volumes of `BodyClearanceProfile` drawn from
## the bones: head sphere, neck and trunk capsules, the two segments of each arm and the fist).

const LIMIT := 0.01 + 0.02 # m (0.02: the MPFB2 head and neck against the volumes of the mannequin, lot mpfb2-body): the deepest an arm may go into the body (third person; the same for the trunk and the arms in first)
## From the bow held low to the aim of a man on a wall: the sweep of the pitches (degrees).
const PITCHES: Array[float] = [-60.0, -45.0, -30.0, -15.0, 0.0, 15.0, 30.0, 45.0, 60.0, 75.0]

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


## One archer playing a whole shot (the arrow taken from the bag, nocked, drawn, held, loosed, the bow down again; the crossbow:
## aimed, shot, reloaded) at `pitch` degrees, `aim` with the aim button held. Returns the deepest penetration of the arms into the
## body for each pair ("Right head" ...), as [depth, "STATE tension"] where it happened, and the worst of all under "worst".
func _sweep(slot: int, pitch: float, first_person: bool, aim: bool = false, ticks: int = 460) -> Dictionary:
	_lane += 1
	ProjectileSystem.reset()
	var script := ScriptedController.new().look(0, 0.0, deg_to_rad(pitch))
	if aim:
		script.block(0, true)
	if slot == Unit.WeaponSlot.CROSSBOW:
		script.attack(120, 2)
	else:
		script.attack(5, 270)
	var archer := fx.spawn(Vector3(1800.0 + 20.0 * float(_lane % 60), 0.0, 2700.0), 0.0, 130 + _lane, script, 0, _tough())
	archer.equipment.slot = slot
	archer.ranged.reset()
	if slot == Unit.WeaponSlot.CROSSBOW:
		archer.ranged.set_nocked(true)
	var visual := archer.visual as UnitVisual
	visual.set_first_person(first_person)
	var skeleton := visual.get_skeleton()
	var units: Array[Unit] = [archer]
	var worst: Dictionary = {}
	var top: Array = [0.0, ""]
	var by_state: Dictionary = {}
	for tick_index: int in ticks:
		fx.step(units, 1)
		var depths: Dictionary = BodyClearance.worst(skeleton, _profile)
		var where := "%s %d%%" % [UnitRanged.State.keys()[archer.ranged.state], roundi(archer.ranged.tension * 100.0)]
		for key: String in depths:
			if first_person and not key.ends_with("torso"):
				continue # the head is shrunk and hidden in first person: the arms and the trunk are what is seen
			var depth: float = depths[key]
			if not worst.has(key) or depth > float(worst[key][0]):
				worst[key] = [depth, where]
			if depth > float(top[0]):
				top = [depth, "%s: %s" % [key, where]]
			var state_name: String = UnitRanged.State.keys()[archer.ranged.state]
			if depth > float((by_state.get(state_name, [0.0]) as Array)[0]):
				by_state[state_name] = [depth, "%s at %d%%" % [key, roundi(archer.ranged.tension * 100.0)]]
	archer.free()
	ProjectileSystem.reset()
	worst["worst"] = top
	worst["by_state"] = by_state
	return worst


func _line(label: String, result: Dictionary) -> String:
	var top: Array = result["worst"]
	return "%s %+.1f cm (%s)" % [label, float(top[0]) * 100.0, top[1]]


## The table of the worst penetrations (printed): bow, 3rd and 1st person, body turned or not, plus the aim button.
func test_the_arms_of_the_bow_stay_out_of_the_body() -> bool:
	var data: RangedWeaponData = load("res://game/data/ranged/longbow.tres")
	var angle := data.stance_turn_degrees
	var table: Array[String] = []
	var overall := 0.0
	for mode: Array in [["third person", false, angle, false], ["first person", true, angle, false], ["third person, aiming", false, angle, true]]:
		data.stance_turn_degrees = mode[2]
		var worst_of_mode := 0.0
		var worst_text := ""
		var by_key: Dictionary = {}
		for pitch: float in PITCHES:
			if bool(mode[3]) and int(pitch) % 30 != 0:
				continue
			var result := _sweep(Unit.WeaponSlot.BOW, pitch, bool(mode[1]), bool(mode[3]))
			var top: Array = result["worst"]
			for key: String in ["Left head", "Left neck", "Left torso", "Right head", "Right neck", "Right torso"]:
				if not result.has(key):
					continue
				if not by_key.has(key) or float(result[key][0]) > float(by_key[key][0]):
					by_key[key] = [result[key][0], "%+.0f deg %s" % [pitch, result[key][1]]]
			check(float(top[0]) <= LIMIT, "%s, %+.0f degrees: no arm goes more than %.0f mm into the body (%s)" % [mode[0], pitch, LIMIT * 1000.0, _line("", result)])
			if float(top[0]) > worst_of_mode:
				worst_of_mode = float(top[0])
				worst_text = "%+.0f deg %s" % [pitch, top[1]]
		overall = maxf(overall, worst_of_mode)
		table.append("%s: %.1f cm at %s" % [mode[0], worst_of_mode * 100.0, worst_text])
		var keys: Array[String] = []
		for key: String in by_key:
			keys.append("%s %.1f (%s)" % [key, float(by_key[key][0]) * 100.0, by_key[key][1]])
		table.append("    by pair: " + "; ".join(keys))
	data.stance_turn_degrees = angle
	print("  WORST bow:\n    ", "\n    ".join(table))
	return true


func test_the_arms_of_the_crossbow_stay_out_of_the_body() -> bool:
	var table: Array[String] = []
	for first_person: bool in [false, true]:
		for aim: bool in [false, true]:
			var worst_of_mode := 0.0
			var worst_text := ""
			for pitch: float in PITCHES:
				if int(pitch) % 30 != 0:
					continue
				var result := _sweep(Unit.WeaponSlot.CROSSBOW, pitch, first_person, aim, 440)
				var top: Array = result["worst"]
				check(float(top[0]) <= LIMIT, "crossbow, %s%s, %+.0f degrees: no arm goes more than %.0f mm into the body (%s)" % ["first person" if first_person else "third person", ", aiming" if aim else "", pitch, LIMIT * 1000.0, _line("", result)])
				if float(top[0]) > worst_of_mode:
					worst_of_mode = float(top[0])
					worst_text = "%+.0f deg %s" % [pitch, top[1]]
			table.append("%s%s: %.1f cm at %s" % ["first person" if first_person else "third person", ", aiming" if aim else "", worst_of_mode * 100.0, worst_text])
	print("  WORST crossbow:\n    ", "\n    ".join(table))
	return true


## Printed, no limit: where the worst penetrations are, state by state, at the aims of the three defects seen on the screen
## (the arrow nocked with the bow up, the string drawn up to the nape, the arm down in the chest after the shot).
func test_zz_table_of_the_states() -> bool:
	var data: RangedWeaponData = load("res://game/data/ranged/longbow.tres")
	var lines: Array[String] = []
	for pitch: float in [40.0, -30.0]:
		var result := _sweep(Unit.WeaponSlot.BOW, pitch, false)
		var by_state: Dictionary = result["by_state"]
		for state_name: String in by_state:
			lines.append("%+.0f deg %s: %.1f cm (%s)" % [pitch, state_name, float(by_state[state_name][0]) * 100.0, by_state[state_name][1]])
	print("  STATES bow, third person, turned (%.0f degrees):\n    " % data.stance_turn_degrees, "\n    ".join(lines))
	return true


## The causes are corrected in the pose, not only absorbed by the solver: while the arrow is nocked the bow is carried low and near
## (not at the aim), and the string hand reaches the string without being pushed out of the body (at most 1 cm from where it goes);
## with the string drawn the solver may move it by 5 cm at most; the bow comes up to the aim with the draw.
func test_the_bow_is_carried_low_while_nocking_and_the_hand_reaches_the_string() -> bool:
	for pitch: float in [-30.0, 40.0]:
		_lane += 1
		ProjectileSystem.reset()
		var script := ScriptedController.new().look(0, 0.0, deg_to_rad(pitch)).attack(5, 270)
		var archer := fx.spawn(Vector3(1800.0 + 20.0 * float(_lane % 60), 0.0, 2700.0), 0.0, 130 + _lane, script, 0, _tough())
		archer.equipment.slot = Unit.WeaponSlot.BOW
		archer.ranged.reset()
		var visual := archer.visual as UnitVisual
		var view = visual.get("_ranged_view")
		var skeleton := visual.get_skeleton()
		var units: Array[Unit] = [archer]
		var worst_nock := 0.0
		var worst_draw := 0.0
		var raised_while_nocking := 0.0
		var raised_at_hold := 0.0
		var worst_rest := 0.0
		for tick_index: int in 330:
			fx.step(units, 1)
			var wanted: Vector3 = view.get("_right_hand")
			# The point of the hand that holds (the nock between the fingertips, the hook on the string, the wrist at rest) is what goes to the target.
			var got: Vector3 = (skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("RightHand"))) * (view.get("_grip_local") as Vector3)
			var deviation := wanted.distance_to(got)
			match archer.ranged.state:
				UnitRanged.State.NOCKING:
					if tick_index > 20:
						worst_nock = maxf(worst_nock, deviation)
						raised_while_nocking = maxf(raised_while_nocking, float(view.get("_raised")))
				UnitRanged.State.LOOSING:
					if archer.ranged.ticks_since_loose >= 12:
						worst_rest = maxf(worst_rest, deviation)
				UnitRanged.State.DRAWING, UnitRanged.State.HELD:
					worst_draw = maxf(worst_draw, deviation)
					raised_at_hold = float(view.get("_raised"))
		check(worst_nock <= 0.01, "%+.0f degrees: the hand reaches the arrow's place on the string while nocking without being pushed (%.1f cm)" % [pitch, worst_nock * 100.0])
		check(worst_draw <= 0.05, "%+.0f degrees: and at most 5 cm off it while the string is drawn (%.1f cm)" % [pitch, worst_draw * 100.0])
		check(worst_rest <= 0.01, "%+.0f degrees: after the shot the hand goes back to its rest place without being pushed (%.1f cm)" % [pitch, worst_rest * 100.0])
		check(raised_while_nocking <= 0.05, "%+.0f degrees: the bow is carried low while the arrow is taken (%.2f)" % [pitch, raised_while_nocking])
		check(raised_at_hold >= 0.99, "%+.0f degrees: and is up at the aim when the string is held (%.2f)" % [pitch, raised_at_hold])
		archer.free()
		ProjectileSystem.reset()
	return true
