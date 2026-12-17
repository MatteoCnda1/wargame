class_name UnitStats
extends Resource
## Per-unit movement and resource balance. Durations in physics ticks, speeds in m/s.

@export_group("Equipment")
## The shield this kind of soldier carries (a ShieldData: the round shield or the pointed one). Null: the one of the scene's Equipment node.
@export var shield: ShieldData

@export_group("Health and stamina")
@export var max_health: float = 100.0
@export var max_stamina: float = 100.0
@export var stamina_regen_per_second: float = 22.0
## Regeneration only starts this many ticks after the last stamina spending.
@export var stamina_regen_delay_ticks: int = 40
## At zero stamina the unit is exhausted (no sprint, no attack) until it climbs back to this value.
@export var exhaustion_recover_threshold: float = 25.0
## While stamina regenerates, `stamina_changed` is emitted each time the value crosses a multiple of this
## (points), when it is full, and the tick after the unit stops being exhausted. Spending always emits. The
## exact value is always `stamina.value`. 0 or less: every tick (the old behaviour). See docs/TECH.md 5.1.
@export var stamina_signal_step: float = 1.0

@export_group("Speeds")
@export var walk_speed: float = 1.7
@export var run_speed: float = 4.2
@export var sprint_speed: float = 6.2
@export var crouch_speed: float = 1.6
@export var sideways_speed_mult: float = 0.9
@export var backward_speed_mult: float = 0.7
@export var acceleration: float = 32.0
@export var deceleration: float = 42.0
## Fraction of the ground acceleration available in the air.
@export var air_control: float = 0.25

@export_group("Jump and gravity")
@export var gravity: float = 19.6
@export var jump_height: float = 1.0
@export var terminal_velocity: float = 40.0

@export_group("Shape")
@export var radius: float = 0.35
@export var stand_height: float = 1.8
@export var crouch_height: float = 1.2
## Mass of the body (kg), without armor: who gives way when two units push each other, and how far a clash throws them.
@export var body_mass: float = 80.0

@export_group("Eyes (the shot of a bow leaves from here, never from the pose)")
@export var eye_height_stand: float = 1.62
@export var eye_height_crouch: float = 1.12

@export_group("Stamina costs")
@export var sprint_cost_per_second: float = 12.0
@export var jump_cost: float = 8.0
@export var dodge_cost: float = 18.0

@export_group("Dodge")
@export var dodge_ticks: int = 20
@export var dodge_speed: float = 8.0
## Ticks (from the start of the dodge) before the invulnerability window opens.
@export var dodge_iframe_start: int = 3
@export var dodge_iframe_ticks: int = 10

@export_group("Weapon change")
## Ticks to put the sword away or bring it out (a bow or a crossbow brings its own, RangedWeaponData.swap_ticks).
@export var sword_swap_ticks: int = 30

@export_group("Input")
## A press made while busy is kept this long and used as soon as possible.
@export var input_buffer_ticks: int = 8

@export_group("Turning during attacks")
## Maximum turn rate (degrees per second) while winding up and while the blade is active. A unit
## cannot spin round during a swing: its blade would sweep the space behind it.
@export var windup_turn_rate_deg: float = 360.0
@export var active_turn_rate_deg: float = 90.0

@export_group("Airborne rules")
## False: attack and dodge presses are held back (they stay buffered) until the unit lands.
@export var attack_in_air: bool = false
@export var dodge_in_air: bool = false
## Ticks without ground contact before the unit counts as airborne for the rules above (a bump
## on a slope or a step does not forbid an attack).
@export var airborne_grace_ticks: int = 1
## The `landed` signal needs at least this many ticks in the air.
@export var landing_min_air_ticks: int = 4
## Distance (m) the body is glued down to the floor when walking down a slope (CharacterBody3D
## floor_snap_length): the engine default.
@export var floor_snap_length: float = 0.1
## The same while sprinting: at 44 degrees the floor drops 10 cm per tick at the sprint speed, so
## the default lets go of the ground. A longer snap costs more per move, hence sprint only.
@export var sprint_floor_snap_length: float = 0.3

@export_group("Movement thresholds")
## Sprinting needs at least this much forward input (0..1).
@export var sprint_min_forward: float = 0.3
## A unit standing still on the floor only re-grounds itself every N ticks.
@export var idle_ground_check_interval: int = 8

@export_group("Death")
## A dead unit keeps simulating (gravity, fall animation) this many ticks, then stops completely.
@export var corpse_settle_ticks: int = 90

@export_group("Footsteps")
@export var step_length: float = 1.3
