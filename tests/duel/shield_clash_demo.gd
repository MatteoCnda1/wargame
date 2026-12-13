extends DemoStage
## Two fighters with their shields up charge at each other: walking, one sprinting, both sprinting; each charge
## is filmed twice, from the side and from the front corner. The shields stop each other, the two bodies are
## pushed back (more the faster the charge), they pay endurance, and the wood-on-wood sound plays once.
##   flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/shield_clash_demo.tscn 370 <dir> <name> 30 4

const SLOT_TICKS: int = 120
const SPACING: float = 14.0
const START_GAP: float = 5.0

## [title, left runs, right runs, camera]
const CASES: Array[Dictionary] = [
	{"title": "Both walk, shields up", "a": false, "b": false, "angle": 0},
	{"title": "Both walk, shields up", "a": false, "b": false, "angle": 1},
	{"title": "One sprints, one walks", "a": true, "b": false, "angle": 0},
	{"title": "One sprints, one walks", "a": true, "b": false, "angle": 1},
	{"title": "Both sprint", "a": true, "b": true, "angle": 0},
	{"title": "Both sprint", "a": true, "b": true, "angle": 1},
]

var _pair: Array = []
var _clashes: Array[String] = []


func _stage(slot: int) -> void:
	var case: Dictionary = CASES[slot]
	var origin := Vector3(float(slot) * SPACING, 0.0, 0.0)
	var script_a := ScriptedController.new().look(0, 0.0).block(0, true).move(15, Vector2(0.0, 1.0)).sprint(15, case["a"]).move(95, Vector2.ZERO)
	var script_b := ScriptedController.new().look(0, PI).block(0, true).move(15, Vector2(0.0, 1.0)).sprint(15, case["b"]).move(95, Vector2.ZERO)
	var a := spawn(origin, 0.0, 10 + slot * 2, 0, script_a, 1000.0)
	var b := spawn(origin + Vector3(0.0, 0.0, -START_GAP), PI, 11 + slot * 2, 1, script_b, 1000.0)
	var log: Array[String] = []
	a.shield_clashed.connect(func(_other: Unit, _point: Vector3, strength: float) -> void: log.append("clash %.2f" % strength))
	_clashes = log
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
	caption("%d / %d   %s\n%s" % [slot + 1, CASES.size(), case["title"], ", ".join(_clashes) if not _clashes.is_empty() else "charging..."])
	var centre := a.global_position.lerp(b.global_position, 0.5) + Vector3(0.0, 1.0, 0.0)
	centre.z = a.global_position.z - START_GAP * 0.35 # a steady look-at point: the meeting place
	if case["angle"] == 0:
		look_camera(Vector3(centre.x + 4.5, 1.5, centre.z), centre)
	else:
		look_camera(Vector3(centre.x - 3.2, 1.6, centre.z + 4.2), centre)
