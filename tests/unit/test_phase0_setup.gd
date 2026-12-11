extends TestSuite
## Phase 0: engine version, physics backend and plugins match the stack pinned in docs/TECH.md.


func test_godot_version_is_pinned() -> bool:
	var version: Dictionary = Engine.get_version_info()
	check_eq("%d.%d.%d" % [version.major, version.minor, version.patch], "4.7.2", "Godot version")
	return true


func test_jolt_is_the_3d_physics_engine() -> bool:
	# Godot does not expose the concrete server class to scripts (the singleton reports
	# "PhysicsServer3D"), so we check the setting Godot uses to pick the server.
	check_eq(ProjectSettings.get_setting("physics/3d/physics_engine"), "Jolt Physics", "physics engine setting")
	check(ClassDB.class_exists("JoltPhysicsServer3D"), "Jolt physics server compiled in")
	return true


func test_plugins_are_registered() -> bool:
	for class_id: String in ["Terrain3D", "Terrain3DData", "BTPlayer", "BehaviorTree", "LimboHSM", "EffekseerEmitter3D", "EffekseerEffect"]:
		check(ClassDB.class_exists(class_id), "class %s registered" % class_id)
	return true


func test_effekseer_sample_effect_loads() -> bool:
	var effect := load("res://assets/vfx/effekseer_samples/Laser01.efkefc")
	check(effect != null and effect.is_class("EffekseerEffect"), "Laser01.efkefc loads as EffekseerEffect")
	return true


func test_sandbox_scene_instantiates() -> bool:
	var packed := load("res://tests/sandbox/sandbox.tscn") as PackedScene
	check(packed != null, "sandbox scene loads")
	if packed == null:
		return true
	var scene := packed.instantiate()
	check(scene.get_node_or_null("DebugCamera") is DebugFreeCamera, "sandbox has a DebugFreeCamera")
	check(scene.get_node_or_null("DebugOverlay") is DebugOverlay, "sandbox has a DebugOverlay")
	check_eq(scene.find_children("*", "EffekseerEmitter3D", true, false).size(), 3, "sandbox effect emitters")
	check_eq(scene.find_children("*", "RigidBody3D", true, false).size(), 3, "sandbox rigid bodies")
	scene.free()
	return true
