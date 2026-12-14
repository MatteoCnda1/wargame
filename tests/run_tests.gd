extends SceneTree
## Headless test runner.
##   godot --headless --path . --script res://tests/run_tests.gd
## Runs every test_* method of every res://tests/unit/test_*.gd suite (TestSuite subclasses),
## with optional before_all() / after_all() hooks around each suite.
## Exit code is 1 if any check failed or any test did not finish.
## Optional filter: `... --script res://tests/run_tests.gd -- phase2_combat` runs only the suites
## whose file name contains one of the given words.

const SUITES_DIR := "res://tests/unit"
## Classes of the C++ extension (native/, docs/TECH.md 2.1) that game scripts use. Without them those
## scripts do not compile, so the runner stops here with a clear message instead of hanging.
const REQUIRED_NATIVE_CLASSES: Array[StringName] = [&"DuelGeometry", &"SimInfo"]


func _initialize() -> void:
	var missing := PackedStringArray()
	for native_class in REQUIRED_NATIVE_CLASSES:
		if not ClassDB.class_exists(native_class):
			missing.append(native_class)
	if not missing.is_empty():
		push_error("C++ extension missing (%s): git lfs pull, then godot --headless --path . --import" % ", ".join(missing))
		quit(1)
		return
	await process_frame
	var total_passed := 0
	var total_failed := 0
	var filters: Array = Array(OS.get_cmdline_user_args())
	for file: String in DirAccess.get_files_at(SUITES_DIR):
		if not (file.begins_with("test_") and file.ends_with(".gd")):
			continue
		if not filters.is_empty() and not filters.any(func(word: String) -> bool: return file.contains(word)):
			continue
		var script := load(SUITES_DIR.path_join(file)) as GDScript
		if script == null or not script.can_instantiate():
			total_failed += 1
			push_error("FAIL %s does not load (script error above)" % file)
			continue
		var suite := script.new() as TestSuite
		if suite == null:
			total_failed += 1
			push_error("FAIL %s does not extend TestSuite" % file)
			continue
		suite.tree = self
		# The global round tick seeds the deaths (hash of unit id and tick): every suite starts from the same one,
		# whatever the earlier suites consumed (docs/TECH.md, ragdoll lay-down times).
		CombatResolver.new_game()
		if suite.has_method("before_all"):
			await suite.call("before_all")
		for method: Dictionary in script.get_script_method_list():
			var method_name: String = method.get("name", "")
			if not method_name.begins_with("test_"):
				continue
			var finished: Variant = await suite.call(method_name)
			if finished != true:
				suite.failed += 1
				push_error("FAIL %s::%s did not finish (runtime error?)" % [file, method_name])
		if suite.has_method("after_all"):
			await suite.call("after_all")
		print("%s: %d passed, %d failed" % [file, suite.passed, suite.failed])
		total_passed += suite.passed
		total_failed += suite.failed
	print("TOTAL: %d passed, %d failed" % [total_passed, total_failed])
	quit(1 if total_failed > 0 else 0)
