extends DemoStage
## Ten deaths of the mannequin, one after the other, each filmed from two angles: hit from the front,
## the back, the left and the right, light and heavy blows, a fighter killed in the middle of its own
## swing, a parry after a broken guard, on a slope and against a wall. The sword leaves the hand and
## falls; the shield stays on the forearm.
##   flock /tmp/wargame-gpu.lock tools/render_offscreen.sh capture res://tests/duel/death_gallery.tscn <dir> 900 30

const SLOT_TICKS: int = 190
const BLOW_TICK: int = 45
const SPACING: float = 12.0

## [title, direction the attacker comes from (x, z), heavy blow, victim script kind, setting]
const SCENARIOS: Array[Dictionary] = [
	{"title": "From the front, light blow", "from": Vector2(0.0, -1.2), "heavy": false},
	{"title": "From the front, heavy blow", "from": Vector2(0.0, -1.2), "heavy": true},
	{"title": "From behind, light blow", "from": Vector2(0.0, 1.2), "heavy": false},
	{"title": "From the left, heavy blow", "from": Vector2(-1.2, 0.0), "heavy": true},
	{"title": "From the right, light blow", "from": Vector2(1.2, 0.0), "heavy": false},
	{"title": "Killed in the middle of its own swing", "from": Vector2(0.0, -1.2), "heavy": true, "victim": "swinging"},
	{"title": "Parry, guard broken, then the killing blow", "from": Vector2(0.0, -1.2), "heavy": true, "victim": "guard"},
	{"title": "On a slope", "from": Vector2(0.0, -1.2), "heavy": true, "setting": "slope"},
	{"title": "Against a wall", "from": Vector2(0.0, -1.2), "heavy": true, "setting": "wall"},
	{"title": "Running when the blow lands", "from": Vector2(0.0, -1.2), "heavy": false, "victim": "running"},
]

var _victims: Array[Unit] = []
var _attackers: Array[Unit] = []


func _ready() -> void:
	super()
	for i: int in SCENARIOS.size():
		_victims.append(null)
		_attackers.append(null)


func _stage(i: int) -> void:
	var scenario: Dictionary = SCENARIOS[i]
	var origin := Vector3(float(i) * SPACING, 0.0, 0.0)
	var from: Vector2 = scenario["from"]
	var attacker_at := origin + Vector3(from.x, 0.0, from.y)
	if scenario.get("setting", "") == "slope":
		# A ramp whose middle crosses the ground where the victim stands.
		var angle := 18.0
		var normal := Vector3.UP.rotated(Vector3.RIGHT, deg_to_rad(angle))
		add_box(origin - normal * 0.25, Vector3(10.0, 0.5, 14.0), Vector3(angle, 0.0, 0.0), Color(0.6, 0.55, 0.45))
		attacker_at.y = -tan(deg_to_rad(angle)) * from.y * -1.0 # on the slope too
	if scenario.get("setting", "") == "wall":
		add_box(origin + Vector3(0.0, 1.5, 0.7), Vector3(6.0, 3.0, 0.4))
	var victim_script := ScriptedController.new().look(0, 0.0)
	var kind: String = scenario.get("victim", "")
	match kind:
		"swinging":
			victim_script.attack(20, 1)
		"guard":
			victim_script.block(0, true)
		"running":
			victim_script.move(0, Vector2(0.0, 1.0)).run(0, true)
	var health := 10.0
	if kind == "guard":
		health = 30.0
	var victim := spawn(origin, 0.0, 100 + i, 0, victim_script, health)
	var attack_script := ScriptedController.new().look(0, yaw_towards(attacker_at, origin)).attack(BLOW_TICK - 22, 40 if scenario["heavy"] else 1)
	var attacker := spawn(attacker_at, yaw_towards(attacker_at, origin), 200 + i, 1, attack_script, 1000.0)
	if kind == "guard":
		victim.stamina.value = 3.0
	victim.died.connect(func(_info: HitInfo) -> void: print("death %d (%s) at tick %d, local %d" % [i + 1, scenario["title"], tick(), tick() - i * SLOT_TICKS]))
	_victims[i] = victim
	_attackers[i] = attacker


func _physics_process(delta: float) -> void:
	super(delta)
	var slot := mini(tick() / SLOT_TICKS, SCENARIOS.size() - 1)
	var local := tick() - slot * SLOT_TICKS
	if _victims[slot] == null:
		_stage(slot) # each death starts with fresh units, so the scripts begin at tick 0
	var scenario: Dictionary = SCENARIOS[slot]
	caption("%d / %d   %s" % [slot + 1, SCENARIOS.size(), scenario["title"]])
	# The staged blow: if the swing has not killed the victim by now, the killing blow lands.
	if local == BLOW_TICK + 22 and not _victims[slot].is_dead:
		var victim := _victims[slot]
		var direction := Vector3(-scenario["from"].x, 0.0, -scenario["from"].y).normalized()
		victim.combat.receive_hit(_attackers[slot], Unit.Zone.TORSO, victim.global_position + Vector3.UP * 1.2, direction,
				Unit.AttackKind.HEAVY if scenario["heavy"] else Unit.AttackKind.LIGHT, 0, _attackers[slot].equipment.weapon)
	# Camera: two angles per death.
	var centre := _victims[slot].global_position + Vector3(0.0, 0.9, 0.0)
	if local < SLOT_TICKS / 2:
		look_camera(centre + Vector3(3.4, 1.3, 4.2), centre)
	else:
		look_camera(centre + Vector3(-3.8, 1.0, -3.2), centre)
