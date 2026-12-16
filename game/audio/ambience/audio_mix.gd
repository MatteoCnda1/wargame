class_name AudioMix
extends Resource
## The level of every bus, in decibels (docs/TECH.md 5.12). One file for the whole mix, game/data/audio/audio_mix.tres:
## to balance the game by ear one changes a number here, never a clip. The player's sliders (phase 9) will act on top of it.

@export var master_db: float = 0.0
@export var sfx_db: float = 0.0
@export var voice_db: float = 0.0
@export var ambient_db: float = -4.0
@export var music_db: float = -10.0
@export var ui_db: float = 0.0

const DEFAULT_PATH := "res://game/data/audio/audio_mix.tres"

## The mix applies once per process: the player's own settings, set later, must not be stomped by a reload.
static var _applied: bool = false


## Sets the volume of each bus from the resource. `force` applies it again (tests, tools that change the mix).
static func apply_default(force: bool = false) -> void:
	if _applied and not force:
		return
	var mix := load(DEFAULT_PATH) as AudioMix
	if mix != null:
		mix.apply()
		_applied = true


func apply() -> void:
	_set_bus(&"Master", master_db)
	_set_bus(&"SFX", sfx_db)
	_set_bus(&"Voice", voice_db)
	_set_bus(&"Ambient", ambient_db)
	_set_bus(&"Music", music_db)
	_set_bus(&"UI", ui_db)


static func _set_bus(bus: StringName, db: float) -> void:
	var index := AudioServer.get_bus_index(bus)
	if index != -1:
		AudioServer.set_bus_volume_db(index, db)
