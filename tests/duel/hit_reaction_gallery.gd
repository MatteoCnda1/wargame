extends DemoStage
## The reactions of the mannequin to blows that do not kill, one after the other, each filmed from two angles with
## its caption: where the blow comes from, which zone, how hard, and the reaction the table chose. Then the blows
## that are parried (light and heavy: the parrier's arm is pushed, the attacker's blade is thrown back), a real
## swing that lands (the blade stops at the body), a blow from behind on a guard, and two fighters whose shields
## clash. Blows are staged with `receive_hit` so that the direction, the zone and the force are exactly those of the
## caption; the swings and the clash are real.
##   flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/hit_reaction_gallery.tscn 1900 <dir> reactions_galerie 30 6
## Environment: REACTION_ONLY=15,16 (slots to film), REACTION_CLOSE=1 (a close side view of the two fighters, to
## see the blade meet the shield), REACTION_SLOW=0.25 (slow motion: the simulation is the same, filmed slower).

const SLOT_TICKS: int = 105
const BLOW_TICK: int = 40
const SPACING: float = 12.0
const FRONT := Vector2(0.0, -1.2)
const BACK := Vector2(0.0, 1.2)
const LEFT := Vector2(-1.2, 0.0)
const RIGHT := Vector2(1.2, 0.0)

## "kind": staged (receive_hit at BLOW_TICK), swing (a real swing), clash (two shields).
const SCENARIOS: Array[Dictionary] = [
	{"title": "Blow from the front, light", "kind": "staged", "from": FRONT, "heavy": false},
	{"title": "Blow from the front, heavy", "kind": "staged", "from": FRONT, "heavy": true},
	{"title": "Blow from behind, light", "kind": "staged", "from": BACK, "heavy": false},
	{"title": "Blow from behind, heavy", "kind": "staged", "from": BACK, "heavy": true},
	{"title": "Blow from the left, light", "kind": "staged", "from": LEFT, "heavy": false},
	{"title": "Blow from the left, heavy", "kind": "staged", "from": LEFT, "heavy": true},
	{"title": "Blow from the right, light", "kind": "staged", "from": RIGHT, "heavy": false},
	{"title": "Blow from the right, heavy", "kind": "staged", "from": RIGHT, "heavy": true},
	{"title": "Head blow, from the front, light", "kind": "staged", "from": FRONT, "heavy": false, "zone": 0},
	{"title": "Head blow, from the front, heavy", "kind": "staged", "from": FRONT, "heavy": true, "zone": 0},
	{"title": "Head blow, from the left", "kind": "staged", "from": LEFT, "heavy": false, "zone": 0},
	{"title": "Legs blow, from the front", "kind": "staged", "from": FRONT, "heavy": false, "zone": 3},
	{"title": "Real swing that lands, light (the blade stops)", "kind": "swing", "heavy": false},
	{"title": "Real swing that lands, heavy (the blade stops)", "kind": "swing", "heavy": true},
	{"title": "Parry, light (arm pushed, blade thrown back)", "kind": "swing", "heavy": false, "guard": true},
	{"title": "Parry, heavy (arm pushed, step back, blade thrown back)", "kind": "swing", "heavy": true, "guard": true},
	{"title": "Blow from behind on a guard (not parried)", "kind": "staged", "from": BACK, "heavy": false, "guard": true},
	{"title": "Shield clash (two fighters charge)", "kind": "clash"},
]

var _units: Array = [] # per slot: [victim, attacker]
var _reactions: Array = [] # per slot: [last reaction of the victim, last reaction of the attacker]
var _slots: Array[int] = []


func _ready() -> void:
	super()
	var slow := OS.get_environment("REACTION_SLOW")
	if slow != "":
		Engine.time_scale = clampf(slow.to_float(), 0.05, 1.0)
	var only := OS.get_environment("REACTION_ONLY")
	for i: int in SCENARIOS.size():
		if only == "" or only.split(",").has(str(i)):
			_slots.append(i)
	for i: int in _slots.size():
		_units.append(null)
		_reactions.append(["-", "-"])


func _stage(slot: int) -> void:
	var scenario: Dictionary = SCENARIOS[_slots[slot]]
	var origin := Vector3(float(slot) * SPACING, 0.0, 0.0)
	var kind: String = scenario["kind"]
	var victim_script := ScriptedController.new().look(0, 0.0)
	if scenario.get("guard", false):
		victim_script.block(0, true)
	var attacker: Unit
	var victim: Unit
	if kind == "clash":
		victim = spawn(origin, 0.0, 100 + slot, 0, ScriptedController.new().block(0, true).move(15, Vector2(0.0, 1.0)).move(75, Vector2.ZERO), 1000.0)
		attacker = spawn(origin + Vector3(0.0, 0.0, -4.0), PI, 200 + slot, 1, ScriptedController.new().look(0, PI).block(0, true).move(15, Vector2(0.0, 1.0)).sprint(15, true).move(75, Vector2.ZERO), 1000.0)
	elif kind == "swing":
		victim = spawn(origin, 0.0, 100 + slot, 0, victim_script, 1000.0)
		var attacker_at := origin + Vector3(0.0, 0.0, -1.2)
		attacker = spawn(attacker_at, PI, 200 + slot, 1, ScriptedController.new().look(0, PI).attack(BLOW_TICK - 20, 40 if scenario["heavy"] else 1), 1000.0)
	else:
		var from: Vector2 = scenario["from"]
		var attacker_at := origin + Vector3(from.x, 0.0, from.y)
		victim = spawn(origin, 0.0, 100 + slot, 0, victim_script, 1000.0)
		attacker = spawn(attacker_at, yaw_towards(attacker_at, origin), 200 + slot, 1, ScriptedController.new().look(0, yaw_towards(attacker_at, origin)), 1000.0)
	_units[slot] = [victim, attacker]
	for i: int in 2:
		var unit: Unit = _units[slot][i]
		var index := i
		(unit.visual as UnitVisual).flinched.connect(func(reaction: HitReaction, _push: Vector3, _scale: float) -> void: _reactions[slot][index] = reaction.label)


func _physics_process(delta: float) -> void:
	super(delta)
	var slot := mini(tick() / SLOT_TICKS, _slots.size() - 1)
	var local := tick() - slot * SLOT_TICKS
	if _units[slot] == null:
		_stage(slot) # each case starts with fresh units, so the scripts begin at tick 0
	var scenario: Dictionary = SCENARIOS[_slots[slot]]
	var victim: Unit = _units[slot][0]
	var attacker: Unit = _units[slot][1]
	if scenario["kind"] == "staged" and local == BLOW_TICK:
		var from: Vector2 = scenario["from"]
		var direction := Vector3(-from.x, 0.0, -from.y).normalized()
		var zone: int = scenario.get("zone", Unit.Zone.TORSO)
		var height: float = [1.65, 1.2, 1.0, 0.4][zone]
		victim.combat.receive_hit(attacker, zone, victim.global_position + Vector3.UP * height, direction,
				Unit.AttackKind.HEAVY if scenario["heavy"] else Unit.AttackKind.LIGHT, 0, attacker.equipment.weapon)
	var line := "%d / %d   %s" % [slot + 1, _slots.size(), scenario["title"]]
	line += "\nvictim: %s   attacker: %s" % [_reactions[slot][0], _reactions[slot][1]]
	caption(line)
	var centre := victim.global_position + Vector3(0.0, 0.9, 0.0)
	if OS.get_environment("REACTION_CLOSE") != "" and scenario["kind"] == "swing":
		centre = victim.global_position + Vector3(0.0, 1.2, -0.6)
		look_camera(centre + Vector3(3.3, 0.2, 0.0), centre)
	elif scenario["kind"] == "clash":
		centre = victim.global_position + Vector3(0.0, 0.9, -2.0)
		if local < SLOT_TICKS / 2:
			look_camera(centre + Vector3(3.6, 1.0, 1.2), centre)
		else:
			look_camera(centre + Vector3(-3.6, 0.9, -1.2), centre)
	elif local < SLOT_TICKS / 2:
		look_camera(centre + Vector3(2.4, 1.1, 2.8), centre)
	else:
		look_camera(centre + Vector3(-2.8, 0.9, -2.4), centre)
