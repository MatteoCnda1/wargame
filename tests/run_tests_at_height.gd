extends "res://tests/run_tests.gd"
## The test runner with every soldier forced to one height (lot `mpfb2-body`: the soldiers are drawn 1.66 to 1.78 m, the poses and the sim-versus-drawn checks must hold at both ends).
##   SOLDIER_HEIGHT=1.66 godot --headless --audio-driver Dummy --path . --script res://tests/run_tests_at_height.gd -- <filters>
var _keep: Resource


func _initialize() -> void:
	var height: float = float(OS.get_environment("SOLDIER_HEIGHT")) if OS.get_environment("SOLDIER_HEIGHT") != "" else 1.72
	var original: SoldierBodyProfile = load("res://game/data/visual/soldier_body_profile.tres")
	var saved: Dictionary = {}
	for prop: Dictionary in original.get_property_list():
		if int(prop["usage"]) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			saved[prop["name"]] = original.get(prop["name"])
	original.set_script(ForcedHeightProfile)
	for key: String in saved:
		original.set(key, saved[key])
	(original as ForcedHeightProfile).forced_height = height
	_keep = original
	print("every soldier is %.2f m tall" % original.height_for(1))
	await super()
