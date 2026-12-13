class_name BenchUnitKind
extends RefCounted
## Which unit a bench spawns, named on the command line so that no bench result is ever read as the other:
## `greybox` is the capsule-and-boxes unit (the cost of the simulation alone), `mannequin` the real unit
## scene (the simulation plus the mannequin's pose, hit zones and first person arms: what the game ticks).
## The default scene of the project is the mannequin, so a bench that said nothing used to measure it while
## its header said "greybox".
##   godot --headless --path . --script res://tests/bench/<bench>.gd -- mannequin [other arguments]

const KINDS: PackedStringArray = ["greybox", "mannequin"]


## The scene named by the first `greybox` / `mannequin` among the user arguments, or null (with a message).
static func scene_from_args(args: PackedStringArray) -> PackedScene:
	for arg: String in args:
		if arg == "greybox":
			return UnitSpawner.GREYBOX_SCENE
		if arg == "mannequin":
			return UnitSpawner.UNIT_SCENE
	push_error("This bench needs the kind of unit to spawn after `--`: %s" % " or ".join(KINDS))
	return null


static func name_of(scene: PackedScene) -> String:
	return "greybox" if scene == UnitSpawner.GREYBOX_SCENE else "mannequin"
