class_name ShieldStance
extends Resource
## Where the solid shield of a unit is, per state of the SIMULATION: carried low, raised in guard, held out
## during a swing. Never read from the pose on screen: the pose depends on the animation level of detail
## and on the camera, the simulation must not (docs/TECH.md 5.3), and a server with no visual has no pose.
## The values were measured on the mannequin (tools/measure_shield_poses.gd) and are checked against the
## render with a board of the collision shape drawn over the picture (tests/duel/shield_solid_board.tscn).
##
## Frame of the unit: x to the right, y up, z forward, metres, from the foot point. Angles are degrees:
## `yaw` turns the face of the shield (the way it looks) to the left when positive, 0 = straight ahead;
## `pitch` tilts the face upwards when positive.

@export_group("Carried (idle, walking, dodging, staggered)")
@export var carry_position: Vector3 = Vector3(-0.39, 1.05, 0.0)
@export var carry_yaw_degrees: float = 66.0
@export var carry_pitch_degrees: float = 17.0

@export_group("Raised in guard (BLOCKING, BLOCK_IMPACT)")
@export var raised_position: Vector3 = Vector3(-0.04, 1.24, 0.42)
@export var raised_yaw_degrees: float = 0.0
@export var raised_pitch_degrees: float = 0.0
## BLOCK_IMPACT: the raised shield is shoved back by this much (metres) and comes back as the reaction ends.
@export var impact_pushback: float = 0.10

@export_group("Held out during a swing (WINDUP, ACTIVE, RECOVERY)")
@export var strike_position: Vector3 = Vector3(-0.45, 0.98, 0.28)
@export var strike_yaw_degrees: float = 30.0
@export var strike_pitch_degrees: float = 38.0

@export_group("Slung on the back (a bow or a crossbow in the hands)")
## The shield hangs on the back, its outer face behind: it still stops an arrow that reaches it from either side, but it is
## no obstacle on the ground (UnitContacts ignores it) and is not a guard.
@export var slung_position: Vector3 = Vector3(0.0, 1.12, -0.24)
@export var slung_yaw_degrees: float = 180.0
@export var slung_pitch_degrees: float = 0.0
## The shield turns with the trunk of an archer standing side on (UnitRanged.stance_angle) about the spine: how far behind the
## point of the foot (z forward, so negative here) that axis is, metres.
@export var slung_turn_pivot_z: float = -0.065

@export_group("Solid")
## Thickness of the shield with its boss and rim (metres). Half of it is on each side of the face.
@export var thickness: float = 0.06
## How much of the depth a tilted disc takes in the horizontal plane (half its height times the sine of the tilt) the
## solid counts: a slanted disc is a slanted line, not a slab; 1.0 would make a shield held out in a swing a fat wall.
@export_range(0.0, 1.0) var tilt_depth_share: float = 0.3
## Largest step of the solid per tick towards its pose (metres, degrees): the raise takes about 6 ticks, and a
## pose that changes at once never makes the shield jump through somebody.
@export var move_per_tick: float = 0.09
@export var turn_per_tick_degrees: float = 12.0
## The shield sinks by this much when its unit crouches.
@export var crouch_drop: float = 0.46
