class_name DuelAIDifficulty
extends Resource
## Balance of the duel AI (DuelAIController). Durations are physics ticks (60 per second),
## distances are metres between unit centres. The three presets are the .tres files next to
## this script: duel_ai_easy / duel_ai_normal / duel_ai_hard.
##
## Reference values for the arming sword (measured with the greybox visual): a light attack hits
## up to 1.6 m, a heavy one up to 1.9 m. The distances below are tuned around these numbers.

@export var display_name: String = "Normal"

@export_group("Perception")
## Delay between what the opponent does and what the AI sees of it (animation phase only:
## position and facing are tracked in real time).
@export var reaction_ticks: int = 14
## The delay is drawn again from reaction_ticks +- this, now and then (attention varies).
@export var reaction_jitter_ticks: int = 3
## Targets farther than this are ignored.
@export var sight_range: float = 60.0
## Ticks between the start of the opponent's ACTIVE phase and the blade reaching the AI.
## The AI uses it to time its dodges (learned by playing, like a human would).
@export var swing_travel_ticks: int = 2
## A raised swing shown for this many consecutive observations is read as a held (heavy) one.
@export var held_windup_ticks: int = 3
## Opponent stamina below this ratio looks exhausted (visible breathing), below the second one winded.
@export_range(0.0, 1.0) var fatigue_spent_ratio: float = 0.2
@export_range(0.0, 1.0) var fatigue_winded_ratio: float = 0.5
## Estimated time to impact of a held swing when the opponent's weapon is unknown.
@export var held_eta_fallback_ticks: int = 20
## Target selection: how often it is looked for again, and how much closer a new target must be.
@export var retarget_ticks: int = 30
@export var target_switch_margin: float = 3.0

@export_group("Defence")
## Chance to block an attack it noticed. Block and dodge are drawn from the same roll: when
## block_chance + dodge_chance < 1, the rest of the attacks are not answered (a mistake).
@export_range(0.0, 1.0) var block_chance: float = 0.5
@export_range(0.0, 1.0) var dodge_chance: float = 0.2
## The dodge chance is multiplied by this against a heavy attack (slow and readable, but
## costly to block).
@export var heavy_dodge_multiplier: float = 2.0
## Chance that the AI keeps its shield up while the opponent is within threat range. This is
## the anticipation: a light attack is too fast to be seen and blocked from the windup alone.
@export_range(0.0, 1.0) var guard_stance_chance: float = 0.4
## How long a guard (or no-guard) posture lasts before the AI draws it again.
@export var guard_stance_min_ticks: int = 40
@export var guard_stance_max_ticks: int = 100
## After an attack it blocked, the shield stays up this long (the next hit of a combo comes).
@export var guard_linger_ticks: int = 30
## A dodge is started this many ticks before the expected impact (the invulnerability window
## of the dodge is centred there).
@export var dodge_lead_ticks: int = 7
## +- timing error of a dodge.
@export var dodge_timing_error_ticks: int = 3
## Share of the dodges done sideways (the others go backwards).
@export_range(0.0, 1.0) var dodge_sideways_share: float = 0.6
## Opponents farther than this are not a threat.
@export var threat_distance: float = 2.5
## An attack is "aimed at us" when the opponent faces us within this angle (degrees).
@export var front_arc_degrees: float = 75.0
## The AI is "behind" its opponent beyond this angle between the opponent's facing and the line to us.
@export var behind_arc_degrees: float = 100.0
## Threat range bonus against a heavy attack (longer blade swing).
@export var heavy_threat_extra_distance: float = 0.3
## A dodge ordered more than this many ticks ago and not yet possible is forgotten.
@export var dodge_late_ticks: int = 14
## Added to guard_stance_chance while the AI recovers its stamina.
@export var recovering_guard_bonus: float = 0.3
## Duration of the window in which an opening is punished.
@export var punish_window_ticks: int = 36
## After a dodge, the AI looks for a counter-attack this long after the dodge ends.
@export var counter_window_extra_ticks: int = 16

@export_group("Offence")
## 0 = timid, 1 = relentless. Scales the rate of attacks, the chain length and the heavy attacks.
@export_range(0.0, 1.0) var aggression: float = 0.5
## Longest chain of light attacks (the arming sword has 3).
@export_range(1, 3) var max_chain: int = 3
## Chance to start an attack at each decision when the opponent is within engage_distance
## and not especially open (multiplied by aggression).
@export_range(0.0, 1.0) var attack_chance_per_decision: float = 0.35
## Minimum pause between two attack plans (+- 30%).
@export var attack_cooldown_ticks: int = 50
## Chance to hit back when the opponent is open (recovering, staggered, exhausted, turned away).
@export_range(0.0, 1.0) var punish_chance: float = 0.6
## Chance to use a heavy attack when it is a good idea (guard-breaking an opponent with little
## stamina, back turned, exhausted).
@export_range(0.0, 1.0) var heavy_chance: float = 0.5
## Random delay (0..this) added to the moment a chained hit is pressed: a clean rhythm is
## harder to defend against.
@export var chain_gap_jitter_ticks: int = 6
## The heavy attack is held up to this many ticks longer than needed (delayed release).
@export var heavy_hold_jitter_ticks: int = 8
## Chance to carry on a chain after a hit was blocked.
@export_range(0.0, 1.0) var chain_after_block_chance: float = 0.5
## An open opponent is punished when closer than this (the AI steps in).
@export var punish_distance: float = 2.6
## Attack decisions: chance multiplier = attack_chance_per_decision * (this + aggression) * (1 + openness).
@export var attack_aggression_base: float = 0.5
## Chance multiplier when the opponent is attacking and we did not answer (trading blows), or guarding.
@export var attack_into_attacker_multiplier: float = 0.1
@export var attack_into_guard_multiplier: float = 0.8
## Chance to add one more hit to a chain: aggression * scale + base.
@export var chain_aggression_scale: float = 0.85
@export var chain_base_chance: float = 0.1
## An attack may be decided up to preferred_distance + tolerance + this (the AI steps in before swinging).
@export var attack_start_extra_distance: float = 0.25
## An attack on an opponent already open is decided up to punish_distance + this.
@export var punish_attack_extra_distance: float = 0.4
## How open the opponent looks (added up, then used to raise the chance to attack).
@export var open_recovery: float = 0.8
@export var open_stagger: float = 1.2
@export var open_block_impact: float = 0.5
@export var open_dodging: float = 0.3
@export var open_spent: float = 0.4
@export var open_winded: float = 0.1
@export var open_behind: float = 0.5
## An attack decided while the opponent is at least this open is reported as taking an opening (debug text).
@export var opening_reason_threshold: float = 0.3
## A punishing attack may dip this fraction deeper into the stamina reserve.
@export var punish_reserve_multiplier: float = 0.5
## A plan that is cancelled leaves this fraction of the usual cooldown.
@export var cancelled_plan_cooldown_ratio: float = 0.5
## The cooldown after a plan is drawn within +- this fraction.
@export_range(0.0, 1.0) var cooldown_jitter: float = 0.3
## The unit closes in while it is farther than engage_distance * this.
@export var advance_distance_ratio: float = 0.85
## A plan is dropped when the opponent is farther than punish_distance + this, or after this many ticks of waiting.
@export var plan_abandon_extra_distance: float = 0.8
@export var plan_wait_limit_ticks: int = 30
## A heavy attack whose upgrade never came is released after threshold + this many ticks.
@export var heavy_hold_failsafe_ticks: int = 24
## Chained hits: stamina reserve kept (ratio of stamina_reserve) and extra distance accepted.
@export var chain_reserve_ratio: float = 0.5
@export var chain_extra_distance: float = 0.7

@export_group("Spacing")
@export var preferred_distance: float = 2.0
## Half-width of the comfortable band around preferred_distance.
@export var distance_tolerance: float = 0.35
## The distance mode (closer / away) ends once within this fraction of the tolerance of the target (hysteresis).
@export_range(0.0, 1.0) var distance_exit_ratio: float = 0.25
## An attack is started only within this distance.
@export var engage_distance: float = 1.8
## Duration of a strafe direction (drawn between the two).
@export var strafe_min_ticks: int = 50
@export var strafe_max_ticks: int = 130
## Chance that the next strafe is a pause rather than a movement.
@export_range(0.0, 1.0) var strafe_pause_chance: float = 0.2
## Farther than this, the AI sprints when it has the stamina.
@export var sprint_distance: float = 7.0
## Sprinting needs at least this much stamina (ratio); the AI walks while this close to the comfortable band.
@export_range(0.0, 1.0) var sprint_min_stamina_ratio: float = 0.6
@export var run_within_extra_distance: float = 1.5
## Stuck detection: every N ticks, a unit that wants to move but moved less than this backs off and changes side.
@export var stuck_check_ticks: int = 40
@export var stuck_min_move: float = 0.2
@export var unstick_strafe_ticks: int = 60
@export var unstick_back_ticks: int = 25

@export_group("Stamina")
## Below this fraction of stamina the AI backs off and stops attacking...
@export_range(0.0, 1.0) var retreat_stamina_ratio: float = 0.25
## ... until it is back above this one.
@export_range(0.0, 1.0) var resume_stamina_ratio: float = 0.6
## Stamina points kept for a dodge or a block: the AI starts no attack that would leave it
## below this amount.
@export var stamina_reserve: float = 20.0
## While recovering, the AI keeps this much more distance.
@export var retreat_extra_distance: float = 1.0

@export_group("Movement")
## Turn speed toward the opponent, degrees per second.
@export var turn_speed_degrees: float = 360.0
## Turn speed multiplier during the windup and the swing of an attack (a committed attack
## cannot follow a target that circles).
@export var attack_turn_multiplier: float = 0.35
## The AI does not walk toward an opponent that is more than this far from its facing (degrees).
@export var no_advance_bearing_degrees: float = 120.0

@export_group("Decisions")
@export var decision_interval_ticks: int = 10
## Random extra ticks (0..this) between two decisions.
@export var decision_jitter_ticks: int = 3
## A calm intent shown after a committed one must last this long to be announced (debug label only).
@export var intent_debounce_ticks: int = 8

@export_group("Against shooters")
## Seen from the end of the previous round, an enemy projectile is a threat when, within this many ticks, it passes within
## `arrow_threat_radius` metres of the AI's chest (gravity included).
@export var arrow_horizon_ticks: int = 45
@export var arrow_threat_radius: float = 1.1
## It only counts when it comes from within this angle (degrees) of the AI's facing: a shield does not stop what comes from behind.
@export var arrow_front_arc_degrees: float = 100.0
## Ticks between the first sight of a volley and the shield going up.
@export var arrow_reaction_ticks: int = 10
## Chance to cover itself for a volley (drawn once per volley, seeded).
@export_range(0.0, 1.0) var arrow_guard_chance: float = 0.85
## The shield stays up this long after the last arrow went by.
@export var arrow_guard_hold_ticks: int = 20
## A gap of more than this many ticks without an arrow in the air makes the next one a new volley (a new draw of the chance).
@export var arrow_volley_gap_ticks: int = 6
## Against a shooter farther than this it closes in (running), below it the normal duel takes over.
@export var close_in_distance: float = 3.2
## It runs while the shooter is farther than this (and has the stamina), else it walks with the shield up.
@export var close_in_sprint_distance: float = 15.0
## Stamina ratio under which it stops sprinting towards a shooter.
@export_range(0.0, 1.0) var close_in_sprint_stamina_ratio: float = 0.35


@export_group("In a bind (docs/TECH.md 5.13)")
## Ticks it takes to feel the iron and decide, from the start of the bind (the window is 24).
@export var bind_read_ticks: int = 9
## How badly it reads the lever: the ratio of its power to the other's is estimated with a log-normal error of this spread (0 = exact).
@export var bind_read_error: float = 0.25
## Estimated ratio above which it forces, and below which it breaks; between the two it disengages or forces / breaks by whichever side of 1 it is on.
@export var bind_force_ratio: float = 1.35
@export var bind_break_ratio: float = 0.8
## In the middle band, the chance to disengage rather than to press or to give way.
@export_range(0.0, 1.0) var bind_disengage_taste: float = 0.3
## The chance to choose at random instead (a fighter who loses his head).
@export_range(0.0, 1.0) var bind_mistake: float = 0.12
