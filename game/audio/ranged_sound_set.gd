class_name RangedSoundSet
extends Resource
## The sounds of the bow and the crossbow (game/data/audio/ranged_sounds.tres, built by tools/synthesize_ranged_audio.py):
## the string drawn, let go, the whistle of the flight, the arrow in the ground, a body, wood or metal, the crossbow
## shot and its windlass. Provisional, made by script (assets/LICENSES.md).

@export_group("Roles")
@export var draw_creak: SoundRole
@export var loose_snap: SoundRole
@export var whistle: SoundRole
@export var hit_ground: SoundRole
@export var hit_body: SoundRole
@export var hit_wood: SoundRole
@export var hit_metal: SoundRole
@export var crossbow_shot: SoundRole
@export var crossbow_reload: SoundRole
@export var crossbow_ready: SoundRole

@export_group("Rules")
## The whistle starts this many ticks after the shot.
@export var whistle_delay_ticks: int = 4
## No whistle for a slow arrow (m/s).
@export var whistle_min_speed: float = 25.0
## The creak of the draw is not played for a draw let go before this tension.
@export var creak_min_tension: float = 0.05
## Height (m) added to the muzzle for the sound of the shot.
@export var loose_height_offset: float = 0.0
## A projectile slower than this (m/s) makes no sound when it lands.
@export var world_hit_min_speed: float = 4.0
## The shooter driven by the local player hears its own bow louder (dB).
@export var local_loose_db: float = 3.0
@export var local_creak_db: float = 3.0
