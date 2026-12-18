extends DemoStage
## Studio for the soldier body (lot `mpfb2-body`): real `Unit`s with the default UnitVisual, seen from fixed views, one view every `HOLD` ticks.
##   SOLDIER_CASE=turn    one soldier (sword and rondache) standing: front, back, side, three quarters, the head, the fists
##   SOLDIER_CASE=lineup  eight soldiers side by side (both armies, ids 1 to 8): the heights and the skins that the seed gives
##   SOLDIER_CASE=hands   the sword hand and the shield hand close up, from four sides each
##   SOLDIER_CASE=levels  the same soldier three times, forced to level 0, 1 and 2 (the engine picks the level by distance: here the ranges are set by hand)
## Dev tool, run through tools/render_offscreen.sh under the GPU lock, never on the developer's screen:
##   SOLDIER_CASE=turn flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tools/preview/soldier_stage.tscn <dir> <frames> 30
##   python3 -I tools/preview/make_sheet.py <dir> <out.jpg> --views N --cols C --hold H --warmup W
const ROUND_STATS := "res://game/data/units/infantry_stats.tres"
const HOLD: int = 12
const WARMUP: int = 6

var _case: String = "turn"
var _units: Array[Unit] = []


func _ready() -> void:
	super()
	_case = OS.get_environment("SOLDIER_CASE") if OS.get_environment("SOLDIER_CASE") != "" else "turn"
	var stats := load(ROUND_STATS) as UnitStats
	match _case:
		"lineup":
			for i: int in 8:
				_units.append(spawn(Vector3(-4.2 + 1.2 * float(i), 0.0, 0.0), 0.0, 1 + i, i % 2, UnitController.new(), 1.0e6, stats))
		"levels":
			for i: int in 3:
				var unit: Unit = spawn(Vector3(-1.4 + 1.4 * float(i), 0.0, 0.0), 0.0, 3, 0, UnitController.new(), 1.0e6, stats)
				_units.append(unit)
		_:
			_units.append(spawn(Vector3.ZERO, 0.0, 3, 0, UnitController.new(), 1.0e6, stats))
	if _case == "levels":
		await get_tree().process_frame
		for i: int in _units.size():
			var body := (_units[i].visual as UnitVisual)._model as SoldierBody
			for part: String in ["Body", "Cloth", "Face"]:
				for level: int in 3:
					var mesh: MeshInstance3D = body.mesh_of(part, level)
					if mesh != null:
						mesh.visibility_range_begin = 0.0
						mesh.visibility_range_end = 0.0
						mesh.visibility_range_begin_margin = 0.0
						mesh.visibility_range_end_margin = 0.0
						mesh.visible = level == i or (part == "Face" and level == mini(i, 1) and i < 2)


func _physics_process(delta: float) -> void:
	super(delta)
	var view: int = maxi(0, (tick() / 2 - WARMUP) / HOLD)
	var feet: Vector3 = Vector3.ZERO
	match _case:
		"turn":
			var views: Array = [["front", Vector3(0.0, 1.0, -3.2), Vector3(0.0, 0.95, 0.0)], ["back", Vector3(0.0, 1.0, 3.2), Vector3(0.0, 0.95, 0.0)],
					["side (right)", Vector3(-3.2, 1.0, 0.0), Vector3(0.0, 0.95, 0.0)], ["three quarters", Vector3(-2.2, 1.35, -2.4), Vector3(0.0, 0.95, 0.0)],
					["head", Vector3(-0.35, 1.7, -1.0), Vector3(0.0, 1.6, 0.0)], ["sword hand", Vector3(-0.6, 1.0, -1.0), Vector3(0.0, 0.85, 0.0)]]
			var v: Array = views[mini(view, views.size() - 1)]
			look_camera(v[1], v[2])
			caption(v[0])
		"lineup":
			look_camera(Vector3(0.0, 1.35, -7.4), Vector3(0.0, 0.95, 0.0))
			caption("eight soldiers, ids 1 to 8")
		"levels":
			look_camera(Vector3(0.0, 1.2, -3.6), Vector3(0.0, 0.9, 0.0))
			caption("level 0, 1, 2 (left to right)")
		"hands":
			var visual := _units[0].visual as UnitVisual
			var sword: Vector3 = visual.get_socket(&"weapon_r").global_position
			var shield: Vector3 = visual.get_socket(&"shield_l").global_position
			var offsets: Array = [Vector3(0.0, 0.1, -0.55), Vector3(-0.5, 0.15, -0.1), Vector3(0.0, 0.45, -0.25), Vector3(0.5, 0.1, 0.35)]
			var side: int = mini(view, 7)
			if side < 4:
				look_camera(sword + offsets[side], sword)
				caption("sword hand, view %d" % (side + 1))
			else:
				look_camera(shield + (offsets[side - 4] as Vector3) * Vector3(-1.0, 1.0, 1.0), shield)
				caption("shield hand, view %d" % (side - 3))
