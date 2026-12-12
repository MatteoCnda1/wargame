extends "res://tests/map_view/map_tour.gd"
## Tour of the cave openings of a map. For each opening: a view from the front at
## 35 m, one from the side at 25 m, one at 9 m and one at the threshold (2.5 m),
## all at eye level. The openings are found from the metadata of the
## "Entrance*" nodes under "Caves". View numbers: opening index x views + view.
##   tools/render_offscreen.sh run res://tests/map_view/cave_entrances_tour.tscn 5000 -- --out <dir> [--only 0,1]
## Other views: --views "out,side,height[,aim_height];..." in meters (out of the
## opening along its axis, to its right, above the ground; the aim, in meters above the floor of the mouth, defaults to
## the middle of the opening). --hide "Mist,Timber" hides the nodes of the
## openings with those names (to see what shows through).

const DEFAULT_VIEWS := "35,0,3;22,18,2.5;9,0,1.7;2.5,0,1.7,1.5"


func _prepare(map: Node) -> void:
	ground_relative = true
	aim_absolute = true
	for name in _arg("--hide", "").split(",", false):
		for node in map.find_children(name + "*", "Node3D", true, false):
			(node as Node3D).visible = false
	var views := _arg("--views", DEFAULT_VIEWS).split(";", false)
	var points := PackedVector3Array()
	for cave in map.get_node("Caves").get_children():
		for holder in cave.get_children():
			if not String(holder.name).begins_with("Entrance"):
				continue
			var mouth: Vector3 = holder.get_meta(&"mouth")
			var out: Vector3 = holder.get_meta(&"out")
			var top: float = holder.get_meta(&"top")
			var side := Vector3(-out.z, 0.0, out.x)
			for view in views:
				var v := view.split_floats(",")
				var at := mouth + out * v[0] + side * v[1]
				# Heights are above the ground under each point (ground_relative).
				points.append_array([Vector3(at.x, v[2], at.z), Vector3(mouth.x, mouth.y + (v[3] if v.size() > 3 else top * 0.5), mouth.z)])
	viewpoints = points
