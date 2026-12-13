extends SceneTree
## Measures how close fighters get to each other in a demo scene (headless, no rendering).
##   godot --headless --path . --script res://tools/measure_contact.gd -- <res://scene.tscn> [ticks=1800]
## Reports, over all pairs of live units from different armies:
##  - the distance between the two capsule axes (horizontal), its minimum and the share of ticks under
##    the sum of the two capsule radii (the capsules push each other apart: this should never be);
##  - the share of ticks in which a head sits inside the volume of an opponent's shield disc or beyond its
##    plane within the disc (a body through a shield);
##  - the distance from the eyes of each unit to the nearest other unit's capsule axis.

const CONTACT_RANGE: float = 1.6

var _units: Array[Unit] = []
var _ticks: int = 1800
var _scene_node: Node
var _axis_min: float = 1.0e9
var _axis_samples: PackedFloat32Array = PackedFloat32Array()
var _inside_ticks: int = 0
var _head_through_ticks: int = 0
var _contact_ticks: int = 0
var _eye_min: float = 1.0e9


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		push_error("usage: -- <res://scene.tscn> [ticks]")
		quit(2)
		return
	if args.size() > 1:
		_ticks = int(args[1])
	var packed := load(args[0]) as PackedScene
	_scene_node = packed.instantiate()
	root.add_child(_scene_node)
	await process_frame
	for i: int in _ticks:
		await physics_frame
		_sample()
	_report(args[0])
	quit()


func _collect() -> void:
	_units.clear()
	for node: Node in _scene_node.find_children("*", "Unit", true, false):
		_units.append(node as Unit)


func _sample() -> void:
	if _units.is_empty() or _ticks % 120 == 0:
		_collect()
	for i: int in _units.size():
		var a := _units[i]
		if a.is_dead:
			continue
		for j: int in range(i + 1, _units.size()):
			var b := _units[j]
			if b.is_dead or a.army_id == b.army_id and false:
				continue
			var offset := b.global_position - a.global_position
			offset.y = 0.0
			var d := offset.length()
			if d > CONTACT_RANGE:
				continue
			_contact_ticks += 1
			_axis_samples.append(d)
			_axis_min = minf(_axis_min, d)
			if d < a.stats.radius + b.stats.radius - 0.02:
				_inside_ticks += 1
			if _head_in_shield(a, b) or _head_in_shield(b, a):
				_head_through_ticks += 1
			for pair: Array in [[a, b], [b, a]]:
				var eyes := (pair[0] as Unit).get_socket(&"head")
				if eyes != null:
					var other := (pair[1] as Unit).global_position
					var e := eyes.global_position - other
					e.y = 0.0
					_eye_min = minf(_eye_min, e.length())


## True when the head of `a` is inside the thin volume of the shield disc of `b` or just behind it.
func _head_in_shield(a: Unit, b: Unit) -> bool:
	var shield := b.get_socket(&"shield_l")
	var head := a.get_socket(&"head")
	if shield == null or head == null or b.equipment.shield == null:
		return false
	var node: Node3D = null
	if b.visual != null and "_shield_node" in b.visual:
		node = b.visual.get("_shield_node") as Node3D
	if node == null:
		node = shield
	var local := node.global_transform.affine_inverse() * head.global_position
	var radius := maxf(b.equipment.shield.width, b.equipment.shield.height) * 0.5
	return Vector2(local.x, local.y).length() < radius and absf(local.z) < 0.12


func _report(scene: String) -> void:
	_axis_samples.sort()
	var count := _axis_samples.size()
	var p5 := _axis_samples[int(count * 0.05)] if count > 0 else -1.0
	var p50 := _axis_samples[count / 2] if count > 0 else -1.0
	print("%s: %d ticks, %d pair-ticks within %.1f m" % [scene, _ticks, _contact_ticks, CONTACT_RANGE])
	print("  axis distance: min %.3f m, p5 %.3f m, median %.3f m" % [_axis_min, p5, p50])
	print("  capsules overlapping (axis distance under the radii sum): %d pair-ticks" % _inside_ticks)
	print("  head inside an opponent's shield volume: %d pair-ticks" % _head_through_ticks)
	print("  eyes to the nearest opponent's axis: min %.3f m" % _eye_min)
