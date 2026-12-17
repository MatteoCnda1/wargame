class_name ParryRules
extends Resource
## Numbers of the parry with a weapon and of the bind (game/data/combat/parry_rules.tres, docs/TECH.md 5.13). Every duration is in ticks.

@export_group("Contact of two blades")
## Two blades whose axes make an angle with a sine under this slide along each other: it is not a contact (an edge never meets an edge).
@export_range(0.0, 1.0) var glance_sin: float = 0.2
## A contact point that moves against the other blade slower than this (m/s) is a brush, not a blow: no effect, no sound.
@export var min_relative_speed: float = 0.4

@export_group("Signals")
## The speed (m/s) at which two blades meet with a `strength` of 1.0 in `Unit.blades_met`.
@export var strength_reference_speed: float = 20.0

@export_group("Power of a blade (docs/TECH.md 5.13)")
## The breath: a fighter with no stamina left pushes with this share of what a fresh one does (it climbs to 1 with the stamina).
@export_range(0.0, 1.0) var stamina_floor: float = 0.45
## A blade whose power is more than this many times the one it meets carries the parry away (a heavy blow on the weak of a light guard).
@export var overpower_ratio: float = 1.6

@export_group("A parry that holds")
## Stamina the one who parries pays for a light blow stopped on the strong; the cost goes with the force of the blow and rises as the blow
## lands nearer the weak (the arm bears the lever): `cost x force x (2 - lever)`.
@export var parry_stamina_cost: float = 10.0
## Pushes (m/s) of the one who parries and of the one whose blow was stopped (the attacker comes back by the same rule as on a shield).
@export var parry_shove: float = 0.5
@export var parry_shove_heavy: float = 2.0
@export var rebound_shove_heavy: float = 1.0

@export_group("A parry carried away")
## Stamina lost by the one whose parry is carried away (times the force of the blow), and the share of its damage a blow keeps when it
## goes on through (the parry took some of it).
@export var overpower_stamina: float = 18.0
@export var overpower_damage_mult: float = 0.6
@export var overpower_shove: float = 2.2
## The one who is beaten (a parry broken with no stamina, or the weaker of two blows that cross) is staggered this long (ticks).
@export var beaten_ticks: int = 22

@export_group("The bind (docs/TECH.md 5.13)")
## How long the bind lasts when nobody decides (ticks: 36 = 0.6 s), how long nothing at all is resolved (the time to read the iron: 12 = 0.2 s, even if
## both have chosen), and how long the other may still decide after the first choice: the choices of a bind are simultaneous when they come within
## this many ticks of each other, the grace being counted from the later of the first choice and the end of the reading time (an early press does
## not take the time to read from the other). The slowest reading of the duel AI must stay under read + grace (`DuelAIDifficulty.bind_read_ticks`), or it never chooses.
@export var bind_window_ticks: int = 36
@export var bind_read_ticks: int = 12
## A choice made in the first ticks of a bind is not heard: a player who hammers a button forces nothing by reflex, he has to see the iron first.
@export var bind_choice_delay_ticks: int = 4
@export var commit_grace_ticks: int = 12
## Walking speed and turning speed (degrees per second) of a fighter in a bind: the feet hold, the body pushes.
@export_range(0.0, 1.0) var bind_move_mult: float = 0.2
@export var bind_turn_degrees: float = 120.0
## To force against a blade that holds still, the power must beat it by this factor; two forcing blades within this share of the stronger one lock again.
@export var force_margin: float = 1.15
@export_range(0.0, 1.0) var tie_band: float = 0.1
## What each fighter gets for its choice against the choice of the other (docs/TECH.md 5.13): 16 entries, row = own choice, column = the other's, in the order
## of `Bind.Choice` (hold = nobody chose, force, disengage, break); the value is a `Bind.Result`, or -1 when the power decides (forcing against a hold,
## two forces). The cycle of the fencers: force beats hold, hold beats disengage, disengage beats force; breaking is safe and gives the initiative.
## The matrix is symmetric by construction: the result of one is the entry of the other read the other way round (`Bind.results`).
@export var bind_table: PackedInt32Array = PackedInt32Array([
	1, -1, 7, 8,
	-1, -1, 5, 8,
	5, 4, 4, 8,
	6, 6, 6, 6,
])
## The blow that follows a won bind starts that many ticks into its preparation (a bind that is won is a blow in advance): after a won force, a won
## hold and a disengagement.
@export var force_skip_ticks: int = 5
@export var hold_skip_ticks: int = 6
@export var disengage_skip_ticks: int = 8
## And it follows with a step towards the fighter who lost (m/s, the *Nachreisen* of the fencers): blades bind at the reach of two swords, a body's length
## from a blow that has to land, so whoever wins the iron steps in with his blow; he does not wait for the other to come. 0: no step.
@export var follow_step: float = 4.0
## The initiative a break gives is a lead in TIME, not a blow: the one who broke is out of tempo for `break_recover_ticks` (he stepped back, he has to
## find his feet) and the other is free at once and holds the initiative for `initiative_ticks`. What he does with it is his: he strikes (a light blow
## pressed in the window follows with a step of `initiative_step` m/s and starts `initiative_skip_ticks` ahead in its preparation: the *Nachreisen*, the
## following-after), or he returns to guard and nothing is lost. The window is spent by the blow; it is lost with a hit received or a new bind.
@export var break_recover_ticks: int = 18
@export var initiative_ticks: int = 22
@export var initiative_step: float = 4.0
@export var initiative_skip_ticks: int = 4
## Stamina each choice costs when it is made, and what a force that fails (the other held) or one that is beaten costs on top. Breaking costs
## the most of the three: stepping back out of the iron is safe, and it gives the other the blow.
@export var force_stamina: float = 8.0
@export var disengage_stamina: float = 10.0
@export var break_stamina: float = 14.0
@export var failed_force_stamina: float = 10.0
@export var beaten_stamina: float = 12.0
## Pushes (m/s): the two that are pushed apart, a tie of two forces, the step back of a break, and what the beaten one is moved (nothing that takes it out of
## reach of the blow he has given: a choice that wins must be able to hit).
@export var push_apart_shove: float = 2.4
@export var tie_shove: float = 3.4
@export var break_shove: float = 3.2
@export var beaten_shove: float = 0.0
