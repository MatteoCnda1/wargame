class_name RangedAIDifficulty
extends Resource
## Balance of the archer and crossbowman AI (RangedAIController). Durations are physics ticks (60 per second),
## distances metres between unit centres, angles degrees. The presets are the .tres files next to this script
## (ranged_ai_easy / ranged_ai_normal / ranged_ai_hard); every value is written in them.

@export var display_name: String = "Normal"

@export_group("Perception")
## What the shooter knows of its target is what it was this many ticks ago (it looks, then reacts).
@export var reaction_ticks: int = 14
## Targets farther than this are ignored.
@export var sight_range: float = 90.0
## The speed of the target is measured over this many ticks of its snapshots.
@export var velocity_window_ticks: int = 8
## Ticks between two looks for the nearest enemy, and how much closer a new one must be to take over.
@export var retarget_ticks: int = 30
@export var target_switch_margin: float = 4.0

@export_group("Aim")
## Standard deviation of the error of one shot (degrees, yaw and pitch each), drawn when the aim starts and kept
## for that shot. The error is cut at 2.5 deviations. This is the skill of the shooter; the sway of its arms comes on top.
@export var dispersion_degrees: float = 1.5
## How much of the target's speed it allows for (0 = aims where it is seen, 1 = full lead).
@export_range(0.0, 1.0) var lead_factor: float = 0.8
## Turning speed of the aim (degrees per second).
@export var aim_turn_speed_degrees: float = 220.0
## The string is drawn once the aim is within this many degrees of the wanted direction.
@export var aim_tolerance_degrees: float = 2.0
## The tolerance of the elevation is this many times the one of the azimuth (a shot is longer than it is wide).
@export var aim_pitch_tolerance_scale: float = 1.5
## The tension at which the string is let go (a longbow gives its speed from the tension).
@export_range(0.3, 1.0) var release_tension: float = 0.95
## Extra ticks held at full draw before the release: 0 to this, drawn.
@export var extra_hold_max_ticks: int = 10
## Height above the feet of the point aimed at (the chest).
@export var aim_height: float = 1.25
## The firing solution (lead and elevation, an iteration of the ballistics) is worked out again every this many ticks, staggered
## by the number of the unit: between two the last one is used. It changes slowly, and a volley of fifty archers does not
## work fifty of them in the same tick.
@export_range(1, 30) var solution_interval_ticks: int = 6
## Ticks of rest after a draw is let go because the archer must back off or walk in.
@export var abort_pause_ticks: int = 20
## It aims down the sights (the aim button) beyond this distance.
@export var aim_min_distance: float = 14.0

@export_group("Rhythm")
## Ticks between the end of a shot and the next draw: drawn between the two.
@export var pause_min_ticks: int = 60
@export var pause_max_ticks: int = 120

@export_group("Distance")
## Where it likes to stand, and the band around it in which it just shoots.
@export var preferred_distance: float = 32.0
@export var min_distance: float = 16.0
@export var max_distance: float = 55.0
## Pressed this close, it takes the sword out (when it has one) or backs off (when it has none).
@export var pressed_distance: float = 6.0
## Back at this distance or more with arrows left, it takes the bow out again.
@export var switch_back_distance: float = 18.0
## Ticks it waits between two changes of weapon.
@export var switch_cooldown_ticks: int = 180
## Backing off, it moves at this share of its speed (1 = walk, the gait is the unit's).
@export_range(0.0, 1.0) var retreat_speed: float = 1.0
## Backing off faster than this share of the speed is done running, not walking.
@export_range(0.0, 1.0) var retreat_run_above: float = 0.9

@export_group("Melee fallback")
## With the sword in the hands: the swing is tried when the target is within this distance, every so often.
@export var melee_distance: float = 1.9
@export var melee_attack_interval_ticks: int = 55
@export var melee_guard_distance: float = 3.0
