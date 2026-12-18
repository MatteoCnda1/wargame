extends TestSuite
## Phase 3, parry with a weapon and the first obstacle (docs/TECH.md 5.13, steps 2 and 3): a blade that meets a guard held with a weapon is stopped or
## carries the parry away, by the force of the blow, the lever of the place it touches and the breath of each; a blow stops at the first thing it
## meets (shield, blade, body) and goes through nothing.

const SWORD_PATH := "res://game/data/combat/arming_sword.tres"
const RULES_PATH := "res://game/data/combat/parry_rules.tres"

var fx: Phase2Fixture
var _lane: int = 0


func before_all() -> void:
	fx = Phase2Fixture.new()
	await fx.setup(tree)
	Unit.report_setup_errors = false


func after_all() -> void:
	Unit.report_setup_errors = true
	await fx.teardown()


func _origin() -> Vector3:
	_lane += 1
	return Vector3(-1200.0 + float(_lane) * 20.0, 0.0, 0.0)


func _sword() -> WeaponData:
	return (load(SWORD_PATH) as WeaponData).duplicate_deep() as WeaponData


class Exchange extends RefCounted:
	var attacker: Unit
	var defender: Unit
	var hits_on_defender: Array[HitInfo] = []
	var contacts: Array[BladeContact] = []
	var met_by_attacker: Array = []
	var met_by_defender: Array = []
	var states: Array[int] = []


## The heavy blow of an attacker at tick 2 (`hold` ticks), at a defender 1.3 m away (the modelled sword reaches 1.4 m) who guards with his sword alone (the blow meets the ward at its middle: table below). `attacker_weapon` and `defender_weapon` change what each holds; `defender_stamina` (>= 0)
## sets his stamina at the start.
func _exchange(attacker_weapon: WeaponData = null, defender_weapon: WeaponData = null, defender_stamina: float = -1.0, hold: int = 40,
		ticks: int = 80, shield: bool = false, guard: bool = true, distance: float = 1.3, combo: int = -1) -> Exchange:
	var out := Exchange.new()
	var origin := _origin()
	out.attacker = fx.spawn(origin, 0.0, 10 + _lane * 2, ScriptedController.new().attack(2, hold), 0)
	# `combo` (0 to 2, with `hold` 1): the light blow of the chain the attacker throws; -1: the blow of `hold`.
	out.defender = fx.spawn(origin + Vector3(0.0, 0.0, -distance), PI, 11 + _lane * 2, ScriptedController.new().look(0, PI).block(0, guard), 1)
	if combo >= 0:
		out.attacker.combat._next_combo = combo
	if not shield:
		out.defender.equipment.shield = null
	if attacker_weapon != null:
		out.attacker.equipment.weapon = attacker_weapon
	if defender_weapon != null:
		out.defender.equipment.weapon = defender_weapon
	if defender_stamina >= 0.0:
		out.defender.stamina.consume(out.defender.stamina.value - defender_stamina)
	out.defender.hit_received.connect(func(info: HitInfo) -> void: out.hits_on_defender.append(info))
	out.attacker.blades_met.connect(func(other: Unit, _point: Vector3, strength: float, u_self: float, u_other: float) -> void:
		out.met_by_attacker.append([other, strength, u_self, u_other]))
	out.defender.blades_met.connect(func(other: Unit, _point: Vector3, strength: float, u_self: float, u_other: float) -> void:
		out.met_by_defender.append([other, strength, u_self, u_other]))
	var units: Array[Unit] = [out.attacker, out.defender]
	for i: int in ticks:
		fx.step(units, 1)
		for contact: BladeContact in MeleeSweep.blade_contacts:
			out.contacts.append(contact)
		out.states.append(out.defender.combat_state)
	return out


func _free(out: Exchange) -> void:
	out.attacker.free()
	out.defender.free()


## A guard that holds: a stronger ward (the force of a guard is data).
func _strong_guard(force: float = 4.5) -> WeaponData:
	var sword := _sword()
	sword.parry_force = force
	return sword


func test_a_heavy_blow_on_the_middle_of_a_light_guard_carries_the_parry_away_and_goes_on_weaker() -> bool:
	var rules := load(RULES_PATH) as ParryRules
	var out := _exchange()
	check_eq(out.contacts.size(), 1, "the blades met once")
	if out.contacts.is_empty():
		return true
	var c := out.contacts[0]
	check_eq(c.outcome, ParryJudge.Outcome.OVERPOWER, "a heavy blow (power %.2f) on the middle (%.2f) carries the guard away (ratio %.2f)" % [c.power_attacker, c.power_target, c.ratio])
	check(c.ratio > rules.overpower_ratio, "the ratio is over the limit")
	check(out.defender.stamina_value < 100.0 - rules.overpower_stamina, "the defender pays for it (%.1f left)" % out.defender.stamina_value)
	# The blow that goes on lands in the same tick as the meeting (the contact is at the middle of the ward, close to the body): its stagger replaces the shock of
	# the parry, which a lighter blow (next test) leaves.
	check(out.states.has(Unit.CombatState.STAGGERED), "and he staggers under the blow that goes on")
	check(out.hits_on_defender.size() >= 1, "the blow goes on and lands (%d hits)" % out.hits_on_defender.size())
	if not out.hits_on_defender.is_empty():
		var info := out.hits_on_defender[0]
		var full := DamageModel.compute(out.attacker.equipment.weapon, out.attacker.combat.rules, out.defender.equipment.armor, null,
				info.attack_kind, info.combo_index, info.zone, false, info.thrust, false)
		check(absf(info.damage - full.damage * rules.overpower_damage_mult) < 0.001, "with only %.0f %% of its force (%.2f of %.2f)" % [rules.overpower_damage_mult * 100.0, info.damage, full.damage])
		check(not info.blocked, "no shield: it is not a blocked blow")
	_free(out)
	return true


func test_a_carried_away_parry_of_a_light_blow_is_a_shock_and_the_guard_is_thrown_off() -> bool:
	# The third light blow at 1.2 m meets the middle of the ward with its own strong: the guard is carried away, and the state of the parry (BLOCK_IMPACT, the shock the
	# sword arm draws) is the one that shows it, before the blow that goes on lands.
	var out := _exchange(null, null, -1.0, 1, 80, false, true, 1.2, 2)
	check_eq(out.contacts.size(), 1, "the blades met once")
	if not out.contacts.is_empty():
		check_eq(out.contacts[0].outcome, ParryJudge.Outcome.OVERPOWER, "the guard is carried away (ratio %.2f)" % out.contacts[0].ratio)
	check(out.states.has(Unit.CombatState.BLOCK_IMPACT), "the defender feels the shock of the parry")
	check(out.hits_on_defender.size() >= 1, "and the blow goes on and lands")
	_free(out)
	return true


func test_a_guard_that_holds_stops_the_blow_and_pays_for_the_lever() -> bool:
	var rules := load(RULES_PATH) as ParryRules
	var out := _exchange(null, _strong_guard())
	check_eq(out.contacts.size(), 1, "the blades met once")
	if out.contacts.is_empty():
		return true
	var c := out.contacts[0]
	check_eq(c.outcome, ParryJudge.Outcome.BIND, "the guard holds (ratio %.2f)" % c.ratio)
	check_eq(out.hits_on_defender.size(), 0, "no blow reaches the body, then or later")
	check(out.attacker.combat.blow_spent or out.attacker.combat_state != Unit.CombatState.ACTIVE, "the blow is spent")
	var expected := rules.parry_stamina_cost * 2.2 * (2.0 - c.lever_target)
	check(absf((100.0 - out.defender.stamina_value) - expected) < 1.5, "the defender pays cost x force x (2 - lever) = %.1f (lost %.1f, a little comes back)" % [expected, 100.0 - out.defender.stamina_value])
	check(out.states.has(Unit.CombatState.BOUND), "the blades are bound (docs/TECH.md 5.13)")
	_free(out)
	return true


func test_the_lever_of_the_place_that_is_touched_decides_it() -> bool:
	# The same blow on the same ward: when the weak of the ward is as strong as the strong, the guard holds; with the real lever it does not.
	var even := _strong_guard(2.2)
	var segment := even.parry_segments[0]
	segment.lever_weak = segment.lever_strong
	var held := _exchange(null, even)
	check_eq(held.contacts[0].outcome, ParryJudge.Outcome.BIND, "with a weak as strong as the strong (ratio %.2f)" % held.contacts[0].ratio)
	_free(held)
	var real := _strong_guard(2.2)
	var carried := _exchange(null, real)
	check_eq(carried.contacts[0].outcome, ParryJudge.Outcome.OVERPOWER, "with the lever of the sword the same force is carried away (ratio %.2f)" % carried.contacts[0].ratio)
	check(carried.contacts[0].lever_target < held.contacts[0].lever_target, "because the lever of the place is lower (%.2f against %.2f)" % [carried.contacts[0].lever_target, held.contacts[0].lever_target])
	_free(carried)
	return true


func test_the_force_of_the_blow_decides_it() -> bool:
	var guard := _strong_guard(2.0)
	var light_attacker := _sword()
	light_attacker.heavy_damage_mult = 1.0
	var light := _exchange(light_attacker, guard.duplicate_deep() as WeaponData)
	check_eq(light.contacts[0].outcome, ParryJudge.Outcome.BIND, "a blow of force 1.0 is held (ratio %.2f)" % light.contacts[0].ratio)
	_free(light)
	var heavy := _exchange(null, guard.duplicate_deep() as WeaponData)
	check_eq(heavy.contacts[0].outcome, ParryJudge.Outcome.OVERPOWER, "a blow of force 2.2 on the same guard is not (ratio %.2f)" % heavy.contacts[0].ratio)
	_free(heavy)
	return true


func test_the_breath_of_the_fighter_decides_it() -> bool:
	var fresh := _exchange(null, _strong_guard())
	check_eq(fresh.contacts[0].outcome, ParryJudge.Outcome.BIND, "a rested guard holds (ratio %.2f)" % fresh.contacts[0].ratio)
	_free(fresh)
	var tired := _exchange(null, _strong_guard(), 0.0)
	check_eq(tired.contacts[0].outcome, ParryJudge.Outcome.OVERPOWER, "the same guard with no stamina is carried away (ratio %.2f)" % tired.contacts[0].ratio)
	check(tired.contacts[0].power_target < fresh.contacts[0].power_target, "its power is lower (%.2f against %.2f)" % [tired.contacts[0].power_target, fresh.contacts[0].power_target])
	check(tired.states.has(Unit.CombatState.STAGGERED), "and with nothing left it is staggered, not only shaken")
	_free(tired)
	return true


func _powers(contact: BladeContact, attacker: float, target: float) -> void:
	contact.power_attacker = attacker
	contact.power_target = target
	contact.ratio = attacker / target


func test_the_judge_for_two_blows_that_cross() -> bool:
	var rules := load(RULES_PATH) as ParryRules
	var contact := BladeContact.new()
	contact.crossing = true
	_powers(contact, 1.0, 1.0)
	check_eq(ParryJudge.outcome(contact, rules), ParryJudge.Outcome.BIND, "equal blows lock")
	_powers(contact, rules.overpower_ratio * 1.01, 1.0)
	check_eq(ParryJudge.outcome(contact, rules), ParryJudge.Outcome.OVERPOWER, "the one that is much stronger carries the other away")
	_powers(contact, 1.0, rules.overpower_ratio * 1.01)
	check_eq(ParryJudge.outcome(contact, rules), ParryJudge.Outcome.BEATEN, "the one that is much weaker is beaten")
	contact.crossing = false
	check_eq(ParryJudge.outcome(contact, rules), ParryJudge.Outcome.BIND, "a guard is never 'beaten' by being too strong: it holds")
	# The pair read the other way round gives the mirror of the answer, at every ratio, and nothing at the very edge is decided by the way it is read.
	contact.crossing = true
	for power: float in [0.3, 0.9, 1.0, 1.59, 1.6, 1.61, 3.0, 7.7]:
		_powers(contact, power, 1.0)
		var straight := ParryJudge.outcome(contact, rules)
		_powers(contact, 1.0, power)
		var swapped := ParryJudge.outcome(contact, rules)
		var mirror := {ParryJudge.Outcome.BIND: ParryJudge.Outcome.BIND, ParryJudge.Outcome.OVERPOWER: ParryJudge.Outcome.BEATEN, ParryJudge.Outcome.BEATEN: ParryJudge.Outcome.OVERPOWER}
		check_eq(swapped, mirror[straight], "the pair read the other way round gives the mirror (power %.2f)" % power)
	return true


func test_a_weak_blow_on_a_guard_never_beats_the_guard_even_far_below_the_ratio() -> bool:
	# The attacker much weaker than the guard: the guard holds (a bind), it is the attacker who ends up stopped.
	var rules := load(RULES_PATH) as ParryRules
	var contact := BladeContact.new()
	contact.crossing = false
	_powers(contact, 0.01, 1.0)
	check_eq(ParryJudge.outcome(contact, rules), ParryJudge.Outcome.BIND, "held")
	return true


func test_both_units_hear_of_the_blades_that_met() -> bool:
	var out := _exchange()
	check_eq(out.met_by_attacker.size(), 1, "the attacker is told once")
	check_eq(out.met_by_defender.size(), 1, "and the defender")
	if out.met_by_attacker.size() == 1 and out.met_by_defender.size() == 1:
		check(out.met_by_attacker[0][0] == out.defender and out.met_by_defender[0][0] == out.attacker, "each hears of the other")
		check(out.met_by_attacker[0][1] > 0.1, "with a strength (%.2f)" % out.met_by_attacker[0][1])
		check_eq(out.met_by_attacker[0][2], out.met_by_defender[0][3], "u_self of one is u_other of the other (attacker)")
		check_eq(out.met_by_attacker[0][3], out.met_by_defender[0][2], "and the other way round")
	_free(out)
	return true


## What the guard of the sword alone does against each blow of the sword, blow by blow (tools/measure_parry_ward.gd, TECH 5.13: no fixed ward covers them all, the
## directional parry of `sword-blows` is the answer). [name, hold, combo, distance, the guard holds, lowest, highest lever of the guard at the meeting]:
## the first light blow passes under the ward (not in the table); the second meets the ward at its strong whatever the distance; the third and the heavy blow
## meet its middle (lever about 0.38): carried away when the blow meets the guard with its own strong (close), held when the blow has come to its weak (1.4 m).
const WARD_TABLE: Array[Array] = [
	["light 2", 1, 1, 1.0, true, 0.95, 1.0],
	["light 2", 1, 1, 1.2, true, 0.95, 1.0],
	["light 2", 1, 1, 1.4, true, 0.95, 1.0],
	["light 3", 1, 2, 1.0, false, 0.3, 0.5],
	["light 3", 1, 2, 1.2, false, 0.3, 0.5],
	["light 3", 1, 2, 1.4, true, 0.3, 0.5],
	["heavy", 40, -1, 1.0, false, 0.3, 0.5],
	["heavy", 40, -1, 1.2, false, 0.3, 0.5],
	["heavy", 40, -1, 1.4, false, 0.3, 0.5],
]


func test_the_ward_of_the_sword_alone_does_what_the_table_says_against_each_blow_and_distance() -> bool:
	for row: Array in WARD_TABLE:
		var out := _exchange(null, null, -1.0, row[1], 90, false, true, row[3], row[2])
		var label: String = "%s at %.1f m" % [row[0], row[3]]
		check_eq(out.contacts.size(), 1, "%s: the blades meet once" % label)
		if not out.contacts.is_empty():
			var c := out.contacts[0]
			check(c.lever_target >= float(row[5]) and c.lever_target <= float(row[6]), "%s: the lever of the guard is %.2f (%.2f to %.2f)" % [label, c.lever_target, row[5], row[6]])
			var held: bool = c.outcome != ParryJudge.Outcome.OVERPOWER and out.hits_on_defender.is_empty()
			check_eq(held, row[4], "%s: the guard %s (ratio %.2f)" % [label, "holds" if row[4] else "is carried away", c.ratio])
		_free(out)
	return true


func test_a_guard_does_not_stop_a_blade_whose_hand_is_behind_the_fighter() -> bool:
	# The blade of a blow that is on the ward in front of the fighter but whose hand end is behind him reaches the ward through his body, which it hits first:
	# the guard stops what comes at its front (the rule of the shield). Played on a blade made by hand (a real blow meets the body first, and the case is
	# rare), moving across the ward, with the hand end in front (control) and then behind. "In front" is in the frame of the fighter: he is turned every way and
	# stands on both sides of the origin of the world, so that a rule read on a world axis does not pass.
	for yaw: float in [0.0, PI * 0.5, PI, -PI * 0.5, 2.4]:
		for depth: float in [-5.0, 5.0]:
			_hand_behind_the_fighter(yaw, depth)
	return true


## The sweep works in a frame whose origin is `MeleeSweep._anchor` (the points are small numbers): here the anchor is a few metres from the fighter, not on him.
func _hand_behind_the_fighter(yaw: float, depth: float) -> void:
	var origin := _origin()
	var attacker := fx.spawn(origin, 0.0, 10 + _lane * 2, null, 0)
	var defender := fx.spawn(origin + Vector3(0.0, 0.0, depth), yaw, 11 + _lane * 2, ScriptedController.new().look(0, yaw).block(0, true), 1)
	attacker.equipment.shield = null
	defender.equipment.shield = null
	var units: Array[Unit] = [attacker, defender]
	fx.step(units, 20) # the ward is up
	var weapon := attacker.equipment.weapon
	var blow := weapon.baked_blows.blow(Unit.AttackKind.HEAVY, 0)
	var ward := defender.equipment.weapon.parry_grip + defender.equipment.weapon.parry_axis.normalized() * 0.5 # a point of the ward, in the frame of the defender
	MeleeSweep._anchor = defender.global_position + Vector3(3.0, 0.0, -7.0)
	var at := defender.global_position - MeleeSweep._anchor # where the fighter stands in the frame of the sweep
	for hand_in_front: bool in [true, false]:
		MeleeSweep._candidates.clear()
		MeleeSweep._guards.clear()
		MeleeSweep._tips.clear()
		var hand_z := -0.1 if hand_in_front else 0.3 # (the unit looks towards -z of its frame: a smaller z is in front; the blade crosses the ward)
		for n: int in 2:
			var side := float(n) * 0.06
			# The blade runs along the line of sight across the ward (a hand end, then a tip 1 m further on), made in the frame of the fighter, then put in the frame of the sweep.
			MeleeSweep._guards.append(at + defender.global_basis * Vector3(ward.x + side, ward.y, hand_z))
			MeleeSweep._tips.append(at + defender.global_basis * Vector3(ward.x + side, ward.y, hand_z - 1.0))
		defender.tick_start_transform = defender.global_transform
		MeleeSweep._test_blades(attacker, defender, weapon, blow, 0, 0, 2)
		var met := MeleeSweep._candidates.size()
		if hand_in_front:
			check(met > 0, "control (yaw %.2f, depth %.0f): a blade with its hand in front of the fighter meets the ward" % [yaw, depth])
		else:
			check_eq(met, 0, "(yaw %.2f, depth %.0f) a blade whose hand is behind the fighter does not meet the ward in front of him" % [yaw, depth])
	MeleeSweep._candidates.clear()
	attacker.free()
	defender.free()
	CombatResolver.reset()


func test_a_unit_that_does_not_guard_is_hit_by_the_blow() -> bool:
	var out := _exchange(null, null, -1.0, 40, 80, false, false)
	check_eq(out.contacts.size(), 0, "no blade in the way")
	check(out.hits_on_defender.size() >= 1, "the blow reaches the body")
	_free(out)
	return true


func test_a_shield_up_is_the_guard_and_the_sword_hangs_without_parrying() -> bool:
	var out := _exchange(null, null, -1.0, 40, 80, true, true)
	check_eq(out.contacts.size(), 0, "with the shield up no blade is put in the way")
	check(out.hits_on_defender.size() >= 1 and out.hits_on_defender[0].blocked, "the shield takes the blow")
	_free(out)
	return true


func test_a_weapon_that_parries_nothing_lets_the_blow_through() -> bool:
	var bare := _sword()
	bare.parry_segments = []
	var out := _exchange(null, bare)
	check_eq(out.contacts.size(), 0, "a weapon with no part that stops a blade")
	check(out.hits_on_defender.size() >= 1, "the blow lands")
	_free(out)
	return true


func test_a_sword_alone_can_guard_and_a_unit_with_nothing_cannot() -> bool:
	var origin := _origin()
	var armed := fx.spawn(origin, 0.0, 600 + _lane, ScriptedController.new().block(0, true), 0)
	armed.equipment.shield = null
	var bare_hands := fx.spawn(origin + Vector3(5.0, 0.0, 0.0), 0.0, 601 + _lane, ScriptedController.new().block(0, true), 0)
	bare_hands.equipment.shield = null
	var empty := _sword()
	empty.parry_segments = []
	bare_hands.equipment.weapon = empty
	var units: Array[Unit] = [armed, bare_hands]
	fx.step(units, 12)
	check_eq(armed.combat_state, Unit.CombatState.BLOCKING, "the sword alone guards")
	check_eq(bare_hands.combat_state, Unit.CombatState.IDLE, "a weapon that parries nothing and no shield: no guard")
	check_eq(armed.combat.guard_raise_ticks(), armed.equipment.weapon.parry_raise_ticks, "the guard goes up in the time of the weapon")
	armed.free()
	bare_hands.free()
	return true


func test_the_same_exchange_twice_gives_the_same_outcome() -> bool:
	var one := _exchange()
	var two := _exchange()
	check(one.contacts.size() == two.contacts.size() and not one.contacts.is_empty(), "the same contacts")
	if not one.contacts.is_empty() and not two.contacts.is_empty():
		check_eq(one.contacts[0].ratio, two.contacts[0].ratio, "the same ratio")
		check_eq(one.contacts[0].sub_step, two.contacts[0].sub_step, "at the same sub-step")
	check_eq(one.defender.stamina_value, two.defender.stamina_value, "the same stamina")
	check_eq(one.defender.health_value, two.defender.health_value, "the same health")
	_free(one)
	_free(two)
	return true


# --- The first obstacle -------------------------------------------------------------------------------------------------------------

func _line(count: int, spacing: float, shielded_first: bool = false, hold: int = 40) -> Array:
	var origin := _origin()
	var attacker := fx.spawn(origin, 0.0, 20 + _lane * 8, ScriptedController.new().attack(2, hold), 0)
	var targets: Array[Unit] = []
	for k: int in count:
		var target := fx.spawn(origin + Vector3(0.0, 0.0, -0.9 - spacing * float(k)), PI, 21 + k + _lane * 8, ScriptedController.new().block(0, shielded_first and k == 0), 1)
		if not (shielded_first and k == 0):
			target.equipment.shield = null
		targets.append(target)
	var units: Array[Unit] = [attacker]
	units.append_array(targets)
	fx.step(units, 90)
	return [attacker, targets]


func test_a_blow_stops_at_the_first_body_it_meets_and_not_on_the_next_one() -> bool:
	var out := _line(3, 0.45)
	var targets: Array = out[1]
	var hurt := 0
	for target: Unit in targets:
		if target.health_value < target.health.max_value:
			hurt += 1
	check_eq(hurt, 1, "one blow hurts one body, though three stand in a line")
	check((targets[0] as Unit).health_value < (targets[0] as Unit).health.max_value, "the first one in the way")
	check(not (out[0] as Unit).combat.blow_spent or (out[0] as Unit).combat_state != Unit.CombatState.ACTIVE, "and the blow is over")
	for unit: Unit in [out[0]] + targets:
		unit.free()
	return true


func test_a_blow_stopped_by_a_shield_does_not_go_on_to_the_one_behind() -> bool:
	var out := _line(2, 0.4, true)
	var targets: Array = out[1]
	check((targets[1] as Unit).health_value >= (targets[1] as Unit).health.max_value, "the one behind the raised shield is not touched")
	check((targets[0] as Unit).stamina_value < 100.0, "the shield took the blow (it paid)")
	for unit: Unit in [out[0]] + targets:
		unit.free()
	return true


func test_the_obstacles_are_put_in_the_order_of_the_blade() -> bool:
	var a := MeleeSweep.Candidate.new()
	var b := MeleeSweep.Candidate.new()
	var one := _stub_unit(1)
	var two := _stub_unit(2)
	a.target = one
	b.target = two
	a.n = 1
	b.n = 2
	check(MeleeSweep._candidate_before(a, b), "the earlier sub-step first")
	check(not MeleeSweep._candidate_before(b, a), "and not the other way round")
	b.n = 1
	a.kind = MeleeSweep.KIND_BODY
	b.kind = MeleeSweep.KIND_BLADE
	check(MeleeSweep._candidate_before(b, a), "at the same sub-step the blade before the body")
	a.kind = MeleeSweep.KIND_BLADE
	b.kind = MeleeSweep.KIND_SHIELD
	check(MeleeSweep._candidate_before(b, a), "and the shield before the blade")
	a.kind = MeleeSweep.KIND_BODY
	b.kind = MeleeSweep.KIND_BODY
	a.u = 0.4
	b.u = 0.9
	check(MeleeSweep._candidate_before(b, a), "then the point nearest the tip")
	b.u = 0.4
	check(MeleeSweep._candidate_before(a, b), "then the smaller unit id")
	one.free()
	two.free()
	return true


func _stub_unit(id: int) -> Unit:
	var unit := Unit.new()
	unit.unit_id = id
	return unit

