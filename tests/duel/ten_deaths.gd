extends DemoStage
## Ten units killed one after the other in a row: the corpses pile up, settle and stay down. The
## camera keeps looking at the field for ten seconds after the last one has frozen.
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tests/duel/ten_deaths.tscn <dir> 960 30

const COUNT: int = 10
const FIRST_BLOW_TICK: int = 60
const BLOW_INTERVAL: int = 55
const AFTER_FREEZE_TICKS: int = 600

var _victims: Array[Unit] = []
var _slayer: Unit
var _next: int = 0
var _last_frozen_tick: int = -1


func _ready() -> void:
	super()
	_slayer = spawn(Vector3(0.0, 0.0, 4.5), 0.0, 900, 1, ScriptedController.new().look(0, 0.0), 1000.0)
	for i: int in COUNT:
		var column := float(i % 5) - 2.0
		var row := float(i / 5)
		var at := Vector3(column * 1.7, 0.0, -row * 2.1)
		_victims.append(spawn(at, PI * 0.05 * float(i % 3), 100 + i, 0, ScriptedController.new().look(0, 0.0), 10.0))


func _physics_process(delta: float) -> void:
	super(delta)
	if _next < COUNT and tick() >= FIRST_BLOW_TICK + _next * BLOW_INTERVAL:
		var victim := _victims[_next]
		var direction := Vector3(0.1 * float(_next % 3 - 1), 0.0, -1.0).normalized()
		victim.combat.receive_hit(_slayer, Unit.Zone.TORSO, victim.global_position + Vector3.UP * 1.2, direction,
				Unit.AttackKind.HEAVY if _next % 2 == 0 else Unit.AttackKind.LIGHT, 0, _slayer.equipment.weapon)
		_next += 1
	var settled := 0
	for victim: Unit in _victims:
		if victim.is_dead and (victim.visual as UnitVisual).is_corpse_settled():
			settled += 1
	if settled == COUNT and _last_frozen_tick < 0:
		_last_frozen_tick = tick()
		print("every corpse frozen at tick %d" % tick())
	var dead := 0
	for victim: Unit in _victims:
		dead += 1 if victim.is_dead else 0
	caption("%d / %d down%s" % [dead, COUNT, "   (all frozen)" if _last_frozen_tick >= 0 else ""])
	look_camera(Vector3(5.5, 3.4, 8.5), Vector3(0.0, 0.4, -1.0))
