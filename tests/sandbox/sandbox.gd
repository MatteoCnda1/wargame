extends Node3D
## Phase 0 sandbox: rendering, Jolt rigid bodies and Effekseer effects in one scene.
## Sample effects are looped so they stay visible while flying around.


func _ready() -> void:
	for emitter: Node in find_children("*", "EffekseerEmitter3D", true, false):
		emitter.connect("finished", Callable(emitter, "play"))
