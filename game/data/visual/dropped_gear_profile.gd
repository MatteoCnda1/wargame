class_name DroppedGearProfile
extends Resource
## Tuning of the weapons and shields that fall when a unit dies (DroppedGear). Purely visual: the
## simulation never reads it. The default instance is game/data/visual/dropped_gear.tres.

@export_group("Pool")
## Pieces of gear lying around at most; the oldest is removed first.
@export var max_pieces: int = 60

@export_group("Bodies")
@export var sword_mass: float = 1.2
@export var shield_mass: float = 3.5
@export var friction: float = 0.8
## A little bounce, so a sword that hits the ground rings instead of dropping dead.
@export var bounce: float = 0.15
@export var linear_damp: float = 0.15
@export var angular_damp: float = 0.8
## Blade thickness and width of the collision box of a sword (m): thin enough to lie flat.
@export var sword_box_width: float = 0.07
@export var sword_box_thickness: float = 0.03

@export_group("Launch")
## Share of the velocity of the hand (the blade) that the sword keeps when it leaves it.
@export var hand_velocity_share: float = 1.0
## Launch speed cap (m/s), whatever the swing was.
@export var max_launch_speed: float = 6.0
## Share of the death push (the body's momentum divided by its mass) that the gear gets, along the blow.
@export var push_velocity_scale: float = 3.0
## Random tumble (rad/s) given to a sword when it leaves the hand, seeded by the unit id.
@export var sword_spin: float = 7.0
## Mixed with the unit id to seed the tumble of the sword: the same unit always drops its sword the same way.
@export var seed_salt: int = 11
@export var shield_spin: float = 3.0
## Greybox visual: the shield has no arm to hang on, so it falls too.
@export var drop_shield_without_arm: bool = true
## Greybox visual only: width and height (m) of the shield that falls, and the share of the death push
## along the blow that the sword and the shield get (the sword also gets the speed of the hand).
@export var greybox_shield_size: Vector2 = Vector2(0.55, 0.7)
@export var greybox_sword_push_share: float = 0.5
@export var greybox_shield_push_share: float = 0.4

@export_group("Settling")
## The piece is frozen where it lies after sleeping this long (s), or after `max_seconds` anyway.
@export var settle_seconds: float = 0.5
@export var max_seconds: float = 6.0

@export_group("Sound")
## The sounds of the fighters; a piece of gear hitting the ground reuses two of its roles (a blade
## rings like a blocked blow on metal, a shield like one on wood), very quietly. No new asset.
@export var sounds: UnitSoundSet
@export var sword_sound_db: float = -15.0
@export var shield_sound_db: float = -13.0
## Impact speed (m/s) below which a piece makes no sound; at `sound_full_speed` it plays at its nominal level.
@export var sound_min_speed: float = 1.2
@export var sound_full_speed: float = 5.0
## A piece rings at most this many times (it bounces a little before it lies still).
@export var sound_max_per_piece: int = 2
