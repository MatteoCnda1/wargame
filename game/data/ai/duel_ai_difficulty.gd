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

@export_group("Spacing")
@export var preferred_distance: float = 2.0
## Half-width of the comfortable band around preferred_distance.
@export var distance_tolerance: float = 0.35
## An attack is started only within this distance.
@export var engage_distance: float = 1.8
## Duration of a strafe direction (drawn between the two).
@export var strafe_min_ticks: int = 50
@export var strafe_max_ticks: int = 130
## Chance that the next strafe is a pause rather than a movement.
@export_range(0.0, 1.0) var strafe_pause_chance: float = 0.2
## Farther than this, the AI sprints when it has the stamina.
@export var sprint_distance: float = 7.0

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

@export_group("Decisions")
@export var decision_interval_ticks: int = 10
