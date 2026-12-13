extends DemoStage
## Every move of the mannequin, one after the other, with a caption: idle, walk, run, sprint, back,
## side steps, crouch, jump, the three light blows, the heavy blow, the parry, the four dodges. A
## spectator camera follows and turns slowly around the fighter.
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tests/duel/moves_gallery.tscn <dir> 1200 30

var _fighter: Unit
var _timeline: Array[Dictionary] = [] # {"name", "start", "end"}
var _angle: float = 0.6


func _ready() -> void:
	super()
	var script := ScriptedController.new().look(0, 0.0).run(0, false)
	var t: int = 0
	t = _segment(script, t, "Idle", 70, func(_s: ScriptedController, _a: int) -> void: pass)
	t = _segment(script, t, "Walk forward", 110, func(s: ScriptedController, a: int) -> void: s.run(a, false).move(a, Vector2(0.0, 1.0)))
	t = _segment(script, t, "Run forward", 110, func(s: ScriptedController, a: int) -> void: s.run(a, true).move(a, Vector2(0.0, 1.0)))
	t = _segment(script, t, "Sprint", 110, func(s: ScriptedController, a: int) -> void: s.sprint(a, true).move(a, Vector2(0.0, 1.0)))
	t = _segment(script, t, "Walk backwards", 100, func(s: ScriptedController, a: int) -> void: s.sprint(a, false).run(a, false).move(a, Vector2(0.0, -1.0)))
	t = _segment(script, t, "Step left", 90, func(s: ScriptedController, a: int) -> void: s.move(a, Vector2(-1.0, 0.0)))
	t = _segment(script, t, "Step right", 90, func(s: ScriptedController, a: int) -> void: s.move(a, Vector2(1.0, 0.0)))
	t = _segment(script, t, "Run diagonally", 90, func(s: ScriptedController, a: int) -> void: s.run(a, true).move(a, Vector2(0.7, 0.7)))
	t = _segment(script, t, "Crouch", 70, func(s: ScriptedController, a: int) -> void: s.move(a, Vector2.ZERO).crouch(a, true))
	t = _segment(script, t, "Crouch walk", 100, func(s: ScriptedController, a: int) -> void: s.run(a, false).move(a, Vector2(0.0, 1.0)))
	t = _segment(script, t, "Jump", 100, func(s: ScriptedController, a: int) -> void: s.crouch(a, false).move(a, Vector2.ZERO).jump(a + 10).jump(a + 55))
	t = _segment(script, t, "Running jump", 100, func(s: ScriptedController, a: int) -> void: s.run(a, true).move(a, Vector2(0.0, 1.0)).jump(a + 25).move(a + 90, Vector2.ZERO))
	t = _segment(script, t, "Light blows 1, 2, 3", 130, func(s: ScriptedController, a: int) -> void: s.attack(a + 6).attack(a + 38).attack(a + 70))
	t = _segment(script, t, "Heavy blow", 100, func(s: ScriptedController, a: int) -> void: s.attack(a + 6, 34))
	t = _segment(script, t, "Parry (shield raised)", 100, func(s: ScriptedController, a: int) -> void: s.block(a + 6, true).block(a + 85, false))
	t = _segment(script, t, "Dodge forward", 70, func(s: ScriptedController, a: int) -> void: s.dodge(a + 6, Vector2(0.0, 1.0)))
	t = _segment(script, t, "Dodge back", 70, func(s: ScriptedController, a: int) -> void: s.dodge(a + 6, Vector2(0.0, -1.0)))
	t = _segment(script, t, "Dodge left", 70, func(s: ScriptedController, a: int) -> void: s.dodge(a + 6, Vector2(-1.0, 0.0)))
	t = _segment(script, t, "Dodge right", 70, func(s: ScriptedController, a: int) -> void: s.dodge(a + 6, Vector2(1.0, 0.0)))
	_fighter = spawn(Vector3(0.0, 0.0, 0.0), 0.0, 1, 0, script, 1000.0)


func _segment(script: ScriptedController, start: int, title: String, length: int, apply: Callable) -> int:
	apply.call(script, start)
	_timeline.append({"name": title, "start": start, "end": start + length})
	return start + length


func _physics_process(delta: float) -> void:
	super(delta)
	var current := _timeline[-1]
	for entry: Dictionary in _timeline:
		if tick() < entry["end"]:
			current = entry
			break
	caption("%s" % current["name"])


func _process(delta: float) -> void:
	_angle += delta * 0.22
	var centre := _fighter.global_position + Vector3(0.0, 1.0, 0.0)
	var look := Vector3(sin(_angle), 0.0, cos(_angle)) * 4.6
	look_camera(centre + look + Vector3(0.0, 0.7, 0.0), centre)
