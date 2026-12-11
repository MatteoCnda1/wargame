class_name UnitVisualTuning
extends Resource
## Presentation tuning for UnitVisual: blend times, animation speeds, attack clip timings.
## Lives in a .tres (game/data/visual/unit_visual_tuning.tres); nothing here is gameplay.

@export_group("Blending")
## Default cross-fade between two animation states, in seconds.
@export var xfade_default: float = 0.12
## Per destination state overrides (state name -> seconds).
@export var xfade_overrides: Dictionary = {
	"Attack1": 0.06, "Attack2": 0.05, "Attack3": 0.05,
	"HeavyCharge": 0.10, "HeavyHold": 0.0, "HeavyStrike": 0.0,
	"BlockImpact": 0.04, "BlockEnter": 0.08, "BlockHold": 0.10,
	"HitFront": 0.04, "HitBack": 0.04, "HitLeft": 0.04, "HitRight": 0.04,
	"JumpStart": 0.06, "Fall": 0.15, "Land": 0.05,
	"DodgeForward": 0.06, "DodgeBack": 0.06, "DodgeLeft": 0.06, "DodgeRight": 0.06,
	"Stunned": 0.08, "Death": 0.12,
}

@export_group("Locomotion")
## Ground speed (m/s) that each clip covers at 1x, to keep the feet from sliding.
@export var walk_clip_speed: float = 1.1
@export var run_clip_speed: float = 3.6
@export var sprint_clip_speed: float = 4.8
@export var crouch_clip_speed: float = 0.85
## Blend-space radius of the walk ring and the run ring, in m/s (the blend position is the
## unit's local velocity, so these are the speeds of the two rings).
@export var walk_ring_speed: float = 1.2
@export var run_ring_speed: float = 3.8
## Above this horizontal speed (m/s) the unit is drawn sprinting (unless the unit says so).
@export var sprint_speed_threshold: float = 5.0
@export var min_time_scale: float = 0.6
@export var max_time_scale: float = 1.6
## Below this horizontal speed (m/s) the unit counts as standing still.
@export var idle_speed_threshold: float = 0.15

@export_group("Strafe twist")
## How much of the movement angle (against the look direction) turns the pelvis, 0..1.
@export var twist_factor: float = 0.55
@export var twist_max_degrees: float = 50.0
## Smoothing of the twist, in seconds.
@export var twist_smoothing: float = 0.10
## Share of the twist that the three spine bones take back (so the torso keeps facing the target).
@export var twist_spine_counter: float = 1.0

@export_group("Air and landing")
## Time the JumpStart clip plays before the fall loop takes over.
@export var jump_start_time: float = 0.35
## Minimum landing animation time; moving cancels the rest after this.
@export var land_min_time: float = 0.25
@export var land_hard_speed: float = 6.0

@export_group("Reactions")
## Minimum time a hit reaction stays on screen before locomotion can resume.
@export var hit_reaction_time: float = 0.35
@export var block_enter_time: float = 0.30
## Hits arriving while the unit is in these combat states are not drawn as a flinch.
@export var hit_ignored_states: PackedStringArray = ["WINDUP", "ACTIVE", "DODGING", "DEAD", "STAGGERED"]

@export_group("Attack timings")
## Clip name -> Vector2(windup_end, active_end): seconds inside the clip where the weapon
## starts to move and where it stops being dangerous. The windup state plays [0, windup_end]
## over its own duration, ACTIVE plays [windup_end, active_end], RECOVERY the rest, so the
## weapon data (not the clip length) decides how long an attack lasts.
@export var attack_timings: Dictionary = {
	"attack_light_1": Vector2(0.20, 0.43),
	"attack_light_2": Vector2(0.25, 0.53),
	"attack_light_3": Vector2(0.45, 1.10),
	"attack_heavy": Vector2(0.30, 0.75),
}

@export_group("Death and ragdoll")
## Seconds of death animation before the ragdoll takes over. Negative = never (animation only).
@export var death_ragdoll_delay: float = 0.45
## Impulse (N·s) given to the ragdoll when the death info carries no direction.
@export var default_ragdoll_impulse: float = 40.0
## Active ragdolls at most (TECH §2.2). Older ones are frozen where they lie.
@export var max_active_ragdolls: int = 20
## Seconds after which a ragdoll that stopped moving is put to sleep (frozen).
@export var ragdoll_freeze_after: float = 6.0

@export_group("Animation level of detail")
## Level 1 (beyond about 40 m, TECH §3): the AnimationTree advances by hand every N physics ticks.
@export var lod_manual_interval_ticks: int = 4

@export_group("Sockets")
## Eye position relative to the Head bone, in model space (+Z is forward in the glTF).
@export var eye_offset: Vector3 = Vector3(0.0, 0.085, 0.09)
## Grip in the hand: offset from the Hand bone and rotation (Euler degrees) in bone space.
@export var weapon_offset: Vector3 = Vector3(0.0, 0.08, 0.03)
@export var weapon_rotation_degrees: Vector3 = Vector3(0.0, 0.0, -90.0)
## Shield on the outside of the left forearm: offset along the bone and rotation.
@export var shield_offset: Vector3 = Vector3(-0.075, 0.13, 0.0)
@export var shield_rotation_degrees: Vector3 = Vector3(0.0, -90.0, 0.0)
