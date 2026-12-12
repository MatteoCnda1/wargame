class_name DummyController
extends UnitController
## Training dummy: stands still, optionally blocks all the time, optionally turns to face a node.

@export var block: bool = false
## When set, the dummy turns on the spot to face this node (path relative to the controller).
@export var face_target: NodePath

var _facing_yaw: float = 0.0
var _has_facing: bool = false


func produce(unit: Unit, tick: int) -> UnitCommand:
	if not _has_facing:
		_facing_yaw = unit.look_yaw
		_has_facing = true
	var target := get_node_or_null(face_target) as Node3D
	if target != null:
		var offset := target.global_position - unit.global_position
		if Vector2(offset.x, offset.z).length_squared() > 0.01:
			_facing_yaw = atan2(-offset.x, -offset.z)
	var cmd := UnitCommand.new()
	cmd.tick = tick
	cmd.look_yaw = _facing_yaw
	cmd.look_pitch = 0.0
	cmd.block = block
	return cmd
