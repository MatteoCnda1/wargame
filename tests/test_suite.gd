class_name TestSuite
extends RefCounted
## Base class for headless test suites run by res://tests/run_tests.gd.
## Each method named test_* must end with `return true`, so a test that dies
## halfway on a runtime error is still counted as a failure by the runner.

var passed: int = 0
var failed: int = 0
var tree: SceneTree


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s" % label)


func check_eq(actual: Variant, expected: Variant, label: String) -> void:
	if typeof(actual) == typeof(expected) and actual == expected:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s: expected %s, got %s" % [label, expected, actual])


## Awaits frames until `condition` holds, or `timeout_sec` of real time have gone by. Returns whether it held.
## For what depends on elapsed time (a timer, a decay): a fixed wait is too short on a loaded machine and
## a fixed frame count means a different time on a fast one; a condition with a generous cap is neither.
func wait_until(condition: Callable, timeout_sec: float = 5.0) -> bool:
	var deadline: int = Time.get_ticks_msec() + int(timeout_sec * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			return false
		await tree.process_frame
	return true
