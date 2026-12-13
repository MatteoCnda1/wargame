class_name FakeHitInfo
extends HitInfo
## A HitInfo for the presentation tests, made by hand (no weapon, no resolver behind it).


static func make(direction_value: Vector3, blocked_value: bool = false, attacker_node: Variant = null) -> FakeHitInfo:
	var info := FakeHitInfo.new()
	info.direction = direction_value
	info.blocked = blocked_value
	info.attacker = attacker_node as Unit
	info.zone = Unit.Zone.TORSO
	info.damage = 10.0
	return info
