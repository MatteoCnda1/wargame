extends Node
## Saves stills of the ranged HUD (the kit's reticle, plain and blocked) from the `blocked` archery scenario, in real time
## (the Movie Maker lays the HUD out for another window size): `-- --out <dir>`, run with tools/render_offscreen.sh run.

const STILLS: Dictionary = {"aim_plain": 90, "aim_blocked": 190}


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	var at := args.find("--out")
	var out := args[at + 1] if at >= 0 and at + 1 < args.size() else "/tmp/aim_stills"
	DirAccess.make_dir_recursive_absolute(out)
	# The window is scaled the way the game scales it (canvas items, 1920 x 1080 reference): without it a 720 p still would not be a 720 p game.
	UiScaling.apply(get_window(), MenuSettings.current())
	var scene := (load("res://tests/duel/aim_blocked.tscn") as PackedScene).instantiate()
	add_child(scene)
	var start := Engine.get_physics_frames()
	var done: Array[String] = []
	while done.size() < STILLS.size():
		await get_tree().process_frame
		for still_name: String in STILLS:
			if not done.has(still_name) and Engine.get_physics_frames() - start >= int(STILLS[still_name]):
				await get_tree().process_frame
				get_viewport().get_texture().get_image().save_png("%s/%s.png" % [out, still_name])
				done.append(still_name)
	print("AIM_STILLS done")
	get_tree().quit()
