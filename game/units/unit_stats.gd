class_name UnitStats
extends Resource
## Per-unit movement and resource balance. Durations in physics ticks, speeds in m/s.

@export_group("Health and stamina")
@export var max_health: float = 100.0
@export var max_stamina: float = 100.0
@export var stamina_regen_per_second: float = 22.0
## Regeneration only starts this many ticks after the last stamina spending.
@export var stamina_regen_delay_ticks: int = 40
## At zero stamina the unit is exhausted (no sprint, no attack) until it climbs back to this value.
@export var exhaustion_recover_threshold: float = 25.0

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

@export_group("Input")
## A press made while busy is kept this long and used as soon as possible.
@export var input_buffer_ticks: int = 8

@export_group("Footsteps")
@export var step_length: float = 1.3
