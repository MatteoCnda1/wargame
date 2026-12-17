class_name AmbienceLayer
extends RefCounted
## One looping layer of the ambience (the body of the wind, the leaves, the river...): a player whose level glides to a
## target instead of jumping, and which stops decoding when it is silent (a calm day costs no wind layer).
## `player` is an AudioStreamPlayer (a bed that fills the head) or an AudioStreamPlayer3D (a source with a place).

## Below this level (dB) a layer is silent: its player is stopped.
const SILENT_DB: float = -58.0

var name: StringName
var player: Node
## Where the level is going and where it is now (dB, before the layer's own `trim_db`).
var target_db: float = -80.0
var current_db: float = -80.0
## Fixed offset of the layer (dB), from the sound set.
var trim_db: float = 0.0
var pitch: float = 1.0
var _bus: StringName = &""


## `player` must already be in the tree, its stream set (looping).
func _init(layer_name: StringName, layer_player: Node, layer_trim_db: float = 0.0) -> void:
	name = layer_name
	player = layer_player
	trim_db = layer_trim_db
	_apply()


func is_audible() -> bool:
	return current_db > SILENT_DB


func is_playing() -> bool:
	return bool(player.get(&"playing"))


## Moves the level toward the target by at most `rate_db` per second (`rate_db` <= 0 jumps), starts or stops the stream
## when the layer becomes audible or silent. `start_at` (s) is where a stream that was silent begins again.
func step(delta: float, rate_db: float, start_at: float = 0.0) -> void:
	if rate_db <= 0.0:
		current_db = target_db
	else:
		current_db = move_toward(current_db, target_db, rate_db * delta)
	if current_db > SILENT_DB:
		if not is_playing():
			_apply()
			player.call(&"play", start_at)
		else:
			_apply()
	elif is_playing():
		player.call(&"stop")


func set_bus(bus: StringName) -> void:
	if bus != _bus:
		_bus = bus
		player.set(&"bus", bus)


func _apply() -> void:
	player.set(&"volume_db", maxf(current_db + trim_db, -80.0))
	player.set(&"pitch_scale", pitch)
