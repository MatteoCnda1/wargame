class_name UnitSnapshot
extends RefCounted
## What the other units may look at: where a unit stood and what it was doing at the end of a
## round (one tick of every unit plus the resolution of the blows, see CombatResolver).
##
## Reading a neighbour live would make the result depend on the order in which units are processed:
## a unit that ticks after its opponent would see the opponent one tick fresher than a unit that
## ticks before. Everything that looks at another unit (the duel AI, later the soldier AI) reads this
## snapshot through `Unit.seen()`: the same values for everybody, whatever the processing order.

## `CombatResolver.tick` of the round that closed with this state.
var round_index: int = 0
var position: Vector3 = Vector3.ZERO
var yaw: float = 0.0
var combat_state: int = Unit.CombatState.IDLE
var attack_kind: int = Unit.AttackKind.LIGHT
var combo_index: int = 0
var state_progress: float = 0.0
## Stamina as a ratio (breathing is visible), and whether the unit is exhausted.
var stamina_ratio: float = 1.0
var exhausted: bool = false
## What is in the hands (Unit.WeaponSlot), the state of the bow or crossbow (UnitRanged.State) and its tension: a shooter
## is seen drawing its bow.
var weapon_slot: int = 0
var ranged_state: int = 0
var tension: float = 0.0
## How far the archer stands side on (UnitRanged.stance_turn, 0..1). **Simulation state to replicate** with the rest of the ranged state
## (the angle, the shift, the slung shield, its solid and the hit volumes all derive from it).
var stance_turn: float = 0.0


## Copies what `unit` shows now. `at_round` is the round this state belongs to.
func take(unit: Unit, at_round: int) -> void:
	round_index = at_round
	position = unit.global_position
	yaw = unit.look_yaw
	var combat := unit.combat
	combat_state = combat.state
	attack_kind = combat.attack_kind
	combo_index = combat.combo_index
	state_progress = combat.state_progress
	var stamina := unit.stamina
	stamina_ratio = stamina.value / maxf(1.0, stamina.max_value)
	exhausted = stamina.exhausted
	weapon_slot = unit.equipment.slot
	ranged_state = unit.ranged.state
	tension = unit.ranged.tension
	stance_turn = unit.ranged.stance_turn
