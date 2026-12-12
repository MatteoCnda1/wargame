class_name FakeHitInfo
extends RefCounted
## The members of the simulation's HitInfo that the presentation reads.

var direction: Vector3 = Vector3.FORWARD
var blocked: bool = false
var attacker: Node3D
var zone: int = 1
var damage: float = 10.0
var lethal: bool = false


static func make(direction_value: Vector3, blocked_value: bool = false, attacker_node: Variant = null) -> FakeHitInfo:
	var info := FakeHitInfo.new()
	info.direction = direction_value
	info.blocked = blocked_value
	info.attacker = attacker_node as Node3D
	return info
