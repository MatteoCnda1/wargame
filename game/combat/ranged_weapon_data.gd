class_name RangedWeaponData
extends Resource
## A bow or a crossbow: tension, hold, tremble, reload, quiver, and where the shot leaves from.
## Durations in physics ticks (60 per second). Balance data (game/data/ranged/*.tres): every field is written
## in the .tres. Sources of the numbers: docs/TECH.md 5.6.

enum Kind { BOW, CROSSBOW }

@export var display_name: String = "Longbow"
## What the quiver holds, in the plural, for the HUD ("arrows", "bolts").
@export var ammo_name: String = "arrows"
@export var kind: Kind = Kind.BOW
@export var projectile: ProjectileData

@export_group("Shot")
## Speed of the projectile at full tension (m/s).
@export var full_speed: float = 53.0
## Fraction of `full_speed` at the lowest tension that still looses (a lob).
@export_range(0.0, 1.0) var min_speed_fraction: float = 0.22
## Tension below which the string is let down without a shot (a bow drawn then released at once).
@export_range(0.0, 1.0) var min_loose_tension: float = 0.12
## speed = full_speed * (min_speed_fraction + (1 - min_speed_fraction) * tension ^ tension_exponent).
@export var tension_exponent: float = 1.0
## Natural spread of a shot at rest (degrees, half angle of the cone).
@export var spread_degrees: float = 0.35
## The shot crosses the line of sight at this distance (m): what the sights are set for. 0 = parallel.
@export var zero_distance: float = 28.0

@export_group("Draw (bow)")
## Ticks from the first pull to full tension.
@export var draw_ticks: int = 96
## Stamina paid when the draw starts.
@export var draw_stamina_cost: float = 6.0
## Ticks held at full tension for free; after that the arms tire.
@export var hold_free_ticks: int = 60
## Stamina per second while holding a full draw beyond the free time.
@export var hold_stamina_per_second: float = 13.0
## The ring of the HUD goes from orange to green over this many ticks of holding (presentation).
@export var hold_tired_fade_ticks: int = 240
## The arrow is loosed by itself when the stamina is gone.
@export var loose_when_exhausted: bool = true
## Ticks after a shot before the hand goes to the arrow bag (bow) or before the winch starts (crossbow).
@export var recovery_ticks: int = 28
## Ticks to take an arrow from the bag and nock it on the string (bow): the simulation decides how long, the
## gesture on screen follows it. The same interruptions as a crossbow reload stop it (dodge, stagger, jump, sprint, change of weapon).
@export var nock_ticks: int = 90
## Ticks the bow hand stays up after a loose (visual only).
@export var loose_pose_ticks: int = 10

@export_group("Tremble")
## Amplitude of the sway of the aim (degrees) once the draw is steady.
@export var tremble_base_degrees: float = 0.12
## Growth per second held beyond the free time (degrees).
@export var tremble_growth_degrees_per_second: float = 0.9
@export var tremble_max_degrees: float = 3.2
## Extra amplitude at zero stamina (degrees, scaled by 1 - stamina ratio).
@export var tremble_tired_degrees: float = 1.4
## Extra amplitude per m/s of walking speed (degrees).
@export var tremble_per_move_speed: float = 0.22
## Multiplier of the whole tremble while aiming (the zoomed, steadier hold of the right mouse button).
@export var aim_steady_multiplier: float = 0.35
@export var tremble_frequency_hz: float = 1.35

@export_group("Crossbow")
## Ticks to span the crossbow again after a shot.
@export var reload_ticks: int = 240
@export var reload_stamina_cost: float = 12.0
## Ticks between the press and the bolt leaving (the trigger).
@export var trigger_ticks: int = 4
@export var starts_loaded: bool = true
## A reload cancelled by a dodge, a jump, a sprint, a stagger or a change of weapon: false = starts again from
## zero, true = keeps what was done.
@export var keep_reload_progress: bool = false

@export_group("Quiver")
@export var ammo_capacity: int = 24
@export var ammo_start: int = 24

@export_group("Movement")
@export var move_mult_drawing: float = 0.55
@export var move_mult_aiming: float = 0.6
@export var move_mult_reloading: float = 0.7
@export var move_mult_ready: float = 0.9
@export var can_sprint: bool = false

@export_group("Aim limits")
## How far down and up the weapon can be pointed (degrees, a look pitch beyond them is cut): a bow can be shot high
## for distance and low at the feet, not straight up through the head.
@export_range(-89.0, 0.0) var aim_pitch_min_degrees: float = -60.0
@export_range(0.0, 89.0) var aim_pitch_max_degrees: float = 75.0
## Presentation: the torso leans back when the weapon points up and forward when it points down, this part of the pitch,
## up to `aim_lean_max_degrees` (the arm that holds the weapon follows it, the muzzle of the simulation does not move).
@export_range(0.0, 1.0) var aim_lean_per_pitch: float = 0.3
@export_range(0.0, 45.0) var aim_lean_max_degrees: float = 18.0
## The archer stands side on while the weapon is up (bow: aiming, nocking, drawing, holding, loosing; the simulation turns the
## trunk, left shoulder towards the target, and everything that depends on it follows: the slung shield and its solid, the hit
## volumes of the shoulders, the head and the trunk). `stance_turn_degrees` is the angle (0 = faces the target); it is reached in
## `stance_turn_ticks` ticks and left in `stance_return_ticks` (smoothstepped). `stance_shift` moves the whole upper body at the same
## time (x to the right, y up, z back, in the frame of the unit; m): the archer sits back and away from the string, which is
## drawn along the line of the arrow, so that it passes by the side of the head instead of through it. How the angle is shared along
## the body on screen is in BodyTurnProfile.
@export_range(0.0, 100.0) var stance_turn_degrees: float = 0.0
@export_range(1, 120) var stance_turn_ticks: int = 21
@export_range(1, 120) var stance_return_ticks: int = 27
@export var stance_shift: Vector3 = Vector3.ZERO
## An arrow nocked (and the string not drawn) keeps the archer side on: a war archer does not turn to face the enemy between two shots
## (decision of the developer, 15/12/2026). False: the trunk comes back as soon as the string is let down.
@export var stance_hold_when_nocked: bool = true
## Presentation: the farthest (m) the arm solve may push a hand out of the body to keep the arm clear of it (0 = the default of
## BodyClearanceProfile). The crossbow is held against the chest, its grip is nearer the trunk than the string hand of the bow.
@export_range(0.0, 0.2) var hand_push_limit: float = 0.0
## Presentation (the simulation never reads it): the bow is carried and nocked LOW (chest height, this pitch whatever the aim, so the arms stay below the head) and
## comes up to the aim over `raise_seconds` when the arrow is on the string and the draw starts. `nock_drop` is how far under the
## eye (m) the string hand is then. 0 and the pitch of the aim = no low carry (the crossbow).
@export_range(-45.0, 45.0) var nock_pitch_degrees: float = -8.0
@export_range(0.0, 0.6) var nock_drop: float = 0.0
## And how far back towards the body (m, along the aim): the bow is held nearer to the chest while the arrow is nocked, so the string arm
## is not stretched straight across the chest to reach the string.
@export_range(0.0, 0.4) var nock_back: float = 0.0
@export_range(0.05, 2.0) var raise_seconds: float = 0.35

@export_group("Muzzle and view")
## Where the projectile leaves, from the eye point (the head height of the unit): x to the right, y up, z forward.
@export var muzzle_offset: Vector3 = Vector3(0.06, -0.05, 0.45)
## Field of view multiplier while aiming (smaller = zoom).
@export_range(0.2, 1.0) var aim_fov_multiplier: float = 0.74
## Third person while aiming: the camera is this far behind the pivot (metres), over the shoulder.
@export var aim_camera_distance: float = 1.9
## Ticks for the change of weapon (half to put the old one away, half to bring the new one).
@export var swap_ticks: int = 36


func is_crossbow() -> bool:
	return kind == Kind.CROSSBOW


## The speed of a shot at `tension` (0..1).
func speed_at(tension: float) -> float:
	var t := clampf(tension, 0.0, 1.0)
	return full_speed * (min_speed_fraction + (1.0 - min_speed_fraction) * pow(t, tension_exponent))
