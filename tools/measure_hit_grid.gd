extends SceneTree
## Which zone does each swing of the arming sword reach, against a mannequin standing still at
## 0.8 .. 2.0 m with a sideways shift of -0.3, 0 and +0.3 m? Real units (UnitVisual both sides),
## real weapon traces, the three light blows as a chain, then the heavy blow.
##
##   godot --headless --path . --script res://tools/measure_hit_grid.gd [-- greybox]
##
## Prints one line per blow (cells: H head, T torso, A arms, L legs, . miss) and the count per zone.

const DISTANCES: Array[float] = [0.8, 1.0, 1.2, 1.4, 1.6, 1.8, 2.0]
const SHIFTS: Array[float] = [-0.3, 0.0, 0.3]
const LETTERS: String = "HTAL"


func _initialize() -> void:
	await process_frame
	var greybox: bool = OS.get_cmdline_user_args().has("greybox")
	var fixture := Phase2Fixture.new()
	await fixture.setup(self)
	var scene: PackedScene = UnitSpawner.GREYBOX_SCENE if greybox else UnitSpawner.UNIT_SCENE
	var tough := UnitStats.new()
	tough.max_health = 1.0e9
	var rows: Dictionary = {"light 1": [], "light 2": [], "light 3": [], "heavy": []}
	var counts: Dictionary = {"light 1": [0, 0, 0, 0, 0], "light 2": [0, 0, 0, 0, 0], "light 3": [0, 0, 0, 0, 0], "heavy": [0, 0, 0, 0, 0]}
	var lane: int = 0
	for kind: String in ["light", "heavy"]:
		for shift: float in SHIFTS:
			for distance: float in DISTANCES:
				lane += 1
				var origin := Vector3(-2000.0 + float(lane) * 0.0, 0.0, 0.0)
				var script := ScriptedController.new()
				if kind == "light":
					script.attack(2).attack(28).attack(54)
				else:
					script.attack(2, 40)
				var attacker := UnitSpawner.spawn(fixture.root, origin, 0.0, 10 + lane, 0, script, 0, false, tough, scene)
				var target := UnitSpawner.spawn(fixture.root, origin + Vector3(shift, 0.0, -distance), PI, 900 + lane, 1, DummyController.new(), 0, false, tough, scene)
				var zones: Dictionary = {}
				attacker.hit_landed.connect(func(info: HitInfo) -> void: zones[info.combo_index] = info.zone)
				var units: Array[Unit] = [attacker, target]
				fixture.step(units, 130)
				attacker.free()
				target.free()
				for combo: int in (3 if kind == "light" else 1):
					var key: String = "light %d" % (combo + 1) if kind == "light" else "heavy"
					var zone: int = int(zones.get(combo if kind == "light" else 0, -1))
					rows[key].append(zone)
					counts[key][zone if zone >= 0 else 4] += 1
	print("grid: distance %s, shifts %s (3 blocks per blow)" % [DISTANCES, SHIFTS])
	for key: String in rows:
		var line: String = "%-8s " % key
		for i: int in rows[key].size():
			if i > 0 and i % DISTANCES.size() == 0:
				line += " | "
			var zone: int = rows[key][i]
			line += LETTERS[zone] if zone >= 0 else "."
		var c: Array = counts[key]
		print("%s   H %d  T %d  A %d  L %d  miss %d" % [line, c[0], c[1], c[2], c[3], c[4]])
	await fixture.teardown()
	quit(0)
