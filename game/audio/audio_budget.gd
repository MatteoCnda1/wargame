class_name AudioBudget
extends Resource
## Limits of the combat sound system (docs/TECH.md 5.2). One player pool per SoundRole.Category.

## Maximum simultaneous sounds per category, indexed by SoundRole.Category [IMPACT, VOICE, FOOTSTEP, FOLEY].
@export var max_voices: PackedInt32Array = PackedInt32Array([14, 10, 20, 12])
## Priority lost per metre of distance to the listener (a close footstep beats a far one).
@export var distance_penalty: float = 1.0
## Priority added to every sound that involves the local player (their steps, breath, hits given and taken).
@export var local_player_bonus: float = 100.0
@export_group("Ducking of Ambient and Music")
## Hits closer than this to the listener duck the ambience.
@export var duck_range: float = 14.0
## Ducking depth (dB, negative) for a normal and for a heavy or lethal hit.
@export var duck_db_hit: float = -3.0
@export var duck_db_heavy: float = -6.0
## The duck is held this long (s) then released over duck_release.
@export var duck_hold: float = 0.25
@export var duck_release: float = 0.9
