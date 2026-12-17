extends DemoStage
## Two swordsmen without shields: the sword parry (a heavy blow carries a lone sword away), two heavy blows that cross, then the ways out of the bind (docs/TECH.md 5.13). Each case is
## staged again on its own lane; the caption tells what the signals said. Provisional sparks and the iron sound play at each meeting.
##   flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/blade_clash_demo.tscn 600 <dir> <name> 30 4

const SLOT_TICKS: int = 190
const SPACING: float = 14.0
const GAP: float = 1.6

## [title, attacker blow is heavy, defender swings too, choice of the left fighter, choice of the right fighter, camera angle, stamina the right fighter has left
## when the blades bind (-1: untouched)]. A lone sword parry is no longer shown here: it is the first case of the lot's earlier film.
const CASES: Array[Dictionary] = [
	{"title": "Two blows cross: the blades bind, nobody chooses and they are pushed apart", "heavy": true, "both": true, "a": 0, "b": 0, "angle": 0, "tired": -1.0},
	{"title": "Force beats a hold (the right fighter is tired): the left blade is carried through and the blow that follows lands", "heavy": true, "both": true, "a": 1, "b": 0, "angle": 1, "tired": 30.0},
	{"title": "Disengaging beats a force (Durchwechseln): the left fighter slips the iron and strikes the one who pressed", "heavy": true, "both": true, "a": 2, "b": 1, "angle": 1, "tired": -1.0},
	{"title": "Holding beats a disengagement: the right fighter slips, the left one held and strikes", "heavy": true, "both": true, "a": 0, "b": 2, "angle": 1, "tired": -1.0},
	{"title": "Breaking is safe but gives the initiative, a lead in time: the right fighter steps back and is out of tempo, the left one follows with a step and strikes", "heavy": true, "both": true, "a": 0, "b": 3, "angle": 1, "tired": -1.0, "follow": true},
	{"title": "The same break, but the left fighter does not follow: he returns to guard, nobody is hurt", "heavy": true, "both": true, "a": 0, "b": 3, "angle": 1, "tired": -1.0, "follow": false},
]
const CHOICE_NAMES: Array[String] = ["-", "force", "disengage", "break"]

var _pair: Array = []
var _log: Array[String] = []
var _tired: float = -1.0
var _tired_done: bool = false


func _stage(slot: int) -> void:
	var case: Dictionary = CASES[slot]
	var origin := Vector3(float(slot) * SPACING, 0.0, 0.0)
	var ca := BindTestController.new()
	ca.attack_at = 25
	ca.hold = 40 if case["heavy"] else 1
	var crossing: bool = case["both"]
	ca.choice = case["a"]
	ca.delay = 10
	if case.get("follow", false):
		ca.follow_after = 2 # the initiative of a break: a light blow pressed in its window follows with a step
		ca.aim_after_bind = atan2(0.3, 1.4) # and he faces the one who stepped back
	elif case.has("follow"):
		ca.guard = true
		ca.aim_after_bind = atan2(0.3, 1.4)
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
		DuelGreybox.take_shield_off(unit)
	_log = []
	a.blades_met.connect(func(_o: Unit, _p: Vector3, strength: float, _us: float, _uo: float) -> void: _log.append("blades met %.2f" % strength))
	a.bind_started.connect(func(_o: Unit, _p: Vector3) -> void: _log.append("bound"))
	a.bind_ended.connect(func(result: int) -> void: _log.append("A: " + str(Bind.Result.keys()[result]).to_lower()))
	b.bind_ended.connect(func(result: int) -> void: _log.append("B: " + str(Bind.Result.keys()[result]).to_lower()))
	a.hit_received.connect(func(info: HitInfo) -> void: _log.append("A hurt %.0f" % info.damage_applied))
	b.hit_received.connect(func(info: HitInfo) -> void: _log.append("B hurt %.0f" % info.damage_applied))
	_pair = [a, b]
	_tired = case["tired"]
	_tired_done = false


func _physics_process(delta: float) -> void:
	super(delta)
	var slot := mini(tick() / SLOT_TICKS, CASES.size() - 1)
	var local := tick() - slot * SLOT_TICKS
	if local == 0 or _pair.is_empty() or (_pair[0] as Unit).unit_id != 10 + slot * 2:
		_stage(slot)
	var a: Unit = _pair[0]
	var b: Unit = _pair[1]
	var case: Dictionary = CASES[slot]
	if _tired >= 0.0 and not _tired_done and b.combat_state == Unit.CombatState.BOUND:
		_tired_done = true
		a.stamina.value = a.stamina.max_value # the left one is rested, the right one has no breath left: his blade has less power
		b.stamina.value = _tired
	caption("%d / %d   %s\nleft %s, right %s\n%s" % [slot + 1, CASES.size(), case["title"], CHOICE_NAMES[case["a"]], CHOICE_NAMES[case["b"]], ", ".join(_log)])
	var centre := a.global_position.lerp(b.global_position, 0.5) + Vector3(0.0, 1.35, 0.0)
	centre.z = a.global_position.z - GAP * 0.5
	if case["angle"] == 0:
		look_camera(Vector3(centre.x + 2.6, 1.7, centre.z + 0.6), centre)
	else:
		look_camera(Vector3(centre.x - 2.0, 1.7, centre.z + 2.4), centre)
