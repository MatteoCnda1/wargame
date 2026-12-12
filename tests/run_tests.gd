extends SceneTree
## Headless test runner.
##   godot --headless --path . --script res://tests/run_tests.gd
## Runs every test_* method of every res://tests/unit/test_*.gd suite (TestSuite subclasses),
## with optional before_all() / after_all() hooks around each suite.
## Exit code is 1 if any check failed or any test did not finish.
## Optional filter: `... --script res://tests/run_tests.gd -- phase2_combat` runs only the suites
## whose file name contains one of the given words.

const SUITES_DIR := "res://tests/unit"


func _initialize() -> void:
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
		var suite := script.new() as TestSuite
		if suite == null:
			total_failed += 1
			push_error("FAIL %s does not extend TestSuite" % file)
			continue
		suite.tree = self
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
