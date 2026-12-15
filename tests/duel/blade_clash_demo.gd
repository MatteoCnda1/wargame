extends DemoStage
## Two swordsmen without shields: the sword parry (a heavy blow carries a lone sword away), two heavy blows that cross, then the ways out of the bind (docs/TECH.md 5.11). Each case is
## staged again on its own lane; the caption tells what the signals said. Provisional sparks and the iron sound play at each meeting.
##   flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/blade_clash_demo.tscn 600 <dir> <name> 30 4

const SLOT_TICKS: int = 190
const SPACING: float = 14.0
const GAP: float = 1.6

## [title, attacker blow is heavy, defender swings too, choice of the left fighter, choice of the right fighter, camera angle]
const CASES: Array[Dictionary] = [
	{"title": "Sword parry: a heavy blow on a lone sword (it is carried away, the blow is weakened)", "heavy": true, "both": false, "a": 0, "b": 0, "angle": 0},
	{"title": "Two blows cross: the bind", "heavy": true, "both": true, "a": 0, "b": 0, "angle": 0},
	{"title": "Bind: the left fighter forces", "heavy": true, "both": true, "a": 1, "b": 0, "angle": 1},
	{"title": "Bind: the left fighter disengages", "heavy": true, "both": true, "a": 2, "b": 0, "angle": 1},
	{"title": "Bind: both break", "heavy": true, "both": true, "a": 3, "b": 3, "angle": 1},
]
const CHOICE_NAMES: Array[String] = ["-", "force", "disengage", "break"]

var _pair: Array = []
var _log: Array[String] = []


func _stage(slot: int) -> void:
	var case: Dictionary = CASES[slot]
	var origin := Vector3(float(slot) * SPACING, 0.0, 0.0)
	var ca := BindTestController.new()
	ca.attack_at = 25
	ca.hold = 40 if case["heavy"] else 1
	var crossing: bool = case["both"]
	ca.choice = case["a"]
	ca.delay = 10
	var cb := BindTestController.new()
	cb.look_yaw = PI + (0.6 if crossing else 0.0) # off the line: the two blows cross
	if crossing:
		cb.attack_at = 25
		cb.hold = 40
	else:
		cb.guard = true
	cb.choice = case["b"]
	cb.delay = 10
	var a := spawn(origin, 0.0, 10 + slot * 2, 0, ca, 1000.0)
	var b := spawn(origin + (Vector3(-0.3, 0.0, -1.4) if crossing else Vector3(0.0, 0.0, -GAP)), PI + (0.6 if crossing else 0.0), 11 + slot * 2, 1, cb, 1000.0)
	for unit: Unit in [a, b]:
		unit.equipment.shield = null
		(unit.visual as UnitVisual).show_shield = false
		((unit.visual as UnitVisual).get("_shield_node") as Node3D).visible = false
	_log = []
	a.blades_met.connect(func(_o: Unit, _p: Vector3, strength: float, _us: float, _uo: float) -> void: _log.append("blades met %.2f" % strength))
	a.bind_started.connect(func(_o: Unit, _p: Vector3) -> void: _log.append("bound"))
	a.bind_ended.connect(func(result: int) -> void: _log.append("A: " + str(Bind.Result.keys()[result]).to_lower()))
	b.bind_ended.connect(func(result: int) -> void: _log.append("B: " + str(Bind.Result.keys()[result]).to_lower()))
	_pair = [a, b]


func _physics_process(delta: float) -> void:
	super(delta)
	var slot := mini(tick() / SLOT_TICKS, CASES.size() - 1)
	var local := tick() - slot * SLOT_TICKS
	if local == 0 or _pair.is_empty() or (_pair[0] as Unit).unit_id != 10 + slot * 2:
		_stage(slot)
	var a: Unit = _pair[0]
	var b: Unit = _pair[1]
	var case: Dictionary = CASES[slot]
	caption("%d / %d   %s\nleft %s, right %s\n%s" % [slot + 1, CASES.size(), case["title"], CHOICE_NAMES[case["a"]], CHOICE_NAMES[case["b"]], ", ".join(_log)])
	var centre := a.global_position.lerp(b.global_position, 0.5) + Vector3(0.0, 1.35, 0.0)
	centre.z = a.global_position.z - GAP * 0.5
	if case["angle"] == 0:
		look_camera(Vector3(centre.x + 2.6, 1.7, centre.z + 0.6), centre)
	else:
		look_camera(Vector3(centre.x - 2.0, 1.7, centre.z + 2.4), centre)
