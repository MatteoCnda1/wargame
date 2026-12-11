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
