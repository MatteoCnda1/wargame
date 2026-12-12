class_name SoundRole
extends Resource
## One kind of sound (e.g. "light swing", "mail hit by a slash"): its variants and how it is played.
## The variants live in an AudioStreamRandomizer (random pick without immediate repeat, random pitch
## and volume), so the same event never sounds twice the same.

## Which voice budget the sound counts against (see AudioBudget) and which bus it plays on.
enum Category { IMPACT, VOICE, FOOTSTEP, FOLEY }

@export var stream: AudioStream
@export var category: Category = Category.IMPACT
## Level of the role relative to the normalized files (-20 LUFS).
@export var volume_db: float = 0.0
## Beyond this distance to the listener the sound is not played at all.
@export var max_distance: float = 40.0
## Base priority when the voice budget is full: the loudest-needed sounds win (see CombatAudio).
@export var priority: float = 50.0
## AudioStreamPlayer3D.unit_size: distance at which the sound is at its nominal level.
@export var unit_size: float = 8.0
