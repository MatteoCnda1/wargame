extends DemoStage
## Sheet of the lot's phase B (docs/TECH.md 5.13): the sword-alone ward against a blow, and a bind of two blades, seen from the side, to check that the sword drawn in the hand
## is the blade the simulation tests (the caption gives where on the defender's blade the iron met: 0 strong, 1 tip).
##   flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/blade_ward_demo.tscn 200 <dir> <name> 30 4

const SLOT_TICKS: int = 200
const SPACING: float = 14.0
const DISTANCE: float = 1.3

var _pair: Array = []
var _log: Array[String] = []


func _stage(slot: int) -> void:
	var origin := Vector3(float(slot) * SPACING, 0.0, 0.0)
	var ca := BindTestController.new()
	var cb := BindTestController.new()
	ca.attack_at = 25
	ca.hold = 40
	var a: Unit
	var b: Unit
	if slot == 0:
		# A heavy blow on a guard of the sword alone: the ward meets it.
		cb.guard = true
		cb.look_yaw = PI
		a = spawn(origin, 0.0, 10, 0, ca, 1000.0)
		b = spawn(origin + Vector3(0.0, 0.0, -DISTANCE), PI, 11, 1, cb, 1000.0)
	else:
		# Two heavy blows that cross: the blades bind, nobody chooses.
		cb.look_yaw = PI + 0.6
		cb.attack_at = 25
		cb.hold = 40
		ca.delay = 10
		cb.delay = 10
		a = spawn(origin, 0.0, 12, 0, ca, 1000.0)
		b = spawn(origin + Vector3(-0.3, 0.0, -1.4), PI + 0.6, 13, 1, cb, 1000.0)
	for unit: Unit in [a, b]:
		DuelGreybox.take_shield_off(unit)
	_log = []
	a.blades_met.connect(func(_o: Unit, _p: Vector3, strength: float, us: float, uo: float) -> void: _log.append("iron met (strength %.2f; on his blade %.2f, on mine %.2f)" % [strength, uo, us]))
	b.blades_met.connect(func(_o: Unit, _p: Vector3, _strength: float, us: float, uo: float) -> void: _log.append("[defender: his blade %.2f, mine %.2f]" % [uo, us]))
	a.bind_started.connect(func(_o: Unit, _p: Vector3) -> void: _log.append("bound"))
	a.hit_received.connect(func(info: HitInfo) -> void: _log.append("left hurt %.0f" % info.damage_applied))
	b.hit_received.connect(func(info: HitInfo) -> void: _log.append("right hurt %.0f" % info.damage_applied))
	_pair = [a, b]


func _physics_process(delta: float) -> void:
	super(delta)
	var slot := mini(tick() / SLOT_TICKS, 1)
	var local := tick() - slot * SLOT_TICKS
	if local == 0 or _pair.is_empty() or (_pair[0] as Unit).unit_id != 10 + slot * 2:
		_stage(slot)
	var a: Unit = _pair[0]
	var b: Unit = _pair[1]
	caption("%s\n%s" % ["Sword alone: a heavy blow on the ward" if slot == 0 else "Two blows cross: the blades bind", ", ".join(_log)])
	var centre := a.global_position.lerp(b.global_position, 0.5) + Vector3(0.0, 0.9, -0.1)
	look_camera(Vector3(centre.x + 3.4, 1.5, centre.z + 0.2), centre)
