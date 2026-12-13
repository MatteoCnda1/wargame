extends DemoStage
## The deaths of the mannequin, one after the other, each filmed from two angles with its caption: where
## the blow came from, which zone, how hard, and (once it is dead) the variant that was chosen. Every
## variant of the death profile is shown, plus a runner, a fighter killed in the middle of its own
## swing, a parry after a broken guard, and a death without a blow. The sword leaves the hand and falls;
## the shield stays on the forearm.
##   flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/death_gallery.tscn 2500 <dir> morts_galerie 30 6
## DEATH_SERIES=1 plays only the series used for the before/after comparison (DEATH_TAG prefixes the
## caption). The scene only uses what the old visual also has: it runs on older commits.

const SLOT_TICKS: int = 170
const SERIES_SLOT_TICKS: int = 150
const BLOW_TICK: int = 45
const SPACING: float = 12.0
const FRONT := Vector2(0.0, -1.2)
const BACK := Vector2(0.0, 1.2)
const LEFT := Vector2(-1.2, 0.0)
const RIGHT := Vector2(1.2, 0.0)
const SIDE_NAMES := {"front": FRONT, "back": BACK, "left": LEFT, "right": RIGHT}

## [title, where the attacker stands (x, z), heavy blow, zone (Unit.Zone), victim script kind]
const SCENARIOS: Array[Dictionary] = [
	{"title": "Blow from the front, light", "from": FRONT, "heavy": false},
	{"title": "Blow from the front, heavy", "from": FRONT, "heavy": true},
	{"title": "Blow from behind, light", "from": BACK, "heavy": false},
	{"title": "Blow from behind, heavy", "from": BACK, "heavy": true},
	{"title": "Blow from the left, light", "from": LEFT, "heavy": false},
	{"title": "Blow from the left, heavy", "from": LEFT, "heavy": true},
	{"title": "Blow from the right, light", "from": RIGHT, "heavy": false},
	{"title": "Blow from the right, heavy", "from": RIGHT, "heavy": true},
	{"title": "Head blow, from the front", "from": FRONT, "heavy": false, "zone": 0},
	{"title": "Head blow, from the left", "from": LEFT, "heavy": false, "zone": 0},
	{"title": "Legs blow, from the front", "from": FRONT, "heavy": false, "zone": 3},
	{"title": "Legs blow, from the right", "from": RIGHT, "heavy": false, "zone": 3},
	{"title": "Running when the blow lands (from the front)", "from": Vector2(0.0, -9.0), "heavy": false, "victim": "running"},
	{"title": "Running when the blow lands (from behind)", "from": BACK, "heavy": false, "victim": "running"},
	{"title": "Killed in the middle of its own swing", "from": FRONT, "heavy": true, "victim": "swinging"},
	{"title": "Parry, guard broken, then the killing blow", "from": FRONT, "heavy": true, "victim": "guard"},
	{"title": "No blow at all (kill)", "from": FRONT, "heavy": false, "victim": "kill"},
]

## The same eight blows for the before/after comparison.
const SERIES: Array[int] = [0, 1, 2, 4, 6, 8, 10, 12]

var _victims: Array[Unit] = []
var _attackers: Array[Unit] = []
var _slots: Array[int] = []
var _tag: String = ""
var _slot_ticks: int = SLOT_TICKS


func _ready() -> void:
	super()
	_tag = OS.get_environment("DEATH_TAG")
	if OS.get_environment("DEATH_SERIES") != "":
		_slots = SERIES.duplicate()
		_slot_ticks = SERIES_SLOT_TICKS
	else:
		for i: int in SCENARIOS.size():
			_slots.append(i)
	for i: int in _slots.size():
		_victims.append(null)
		_attackers.append(null)


func _stage(slot: int) -> void:
	var scenario: Dictionary = SCENARIOS[_slots[slot]]
	var origin := Vector3(float(slot) * SPACING, 0.0, 0.0)
	var from: Vector2 = scenario["from"]
	var attacker_at := origin + Vector3(from.x, 0.0, from.y)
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
	var victim := spawn(origin, 0.0, 100 + slot, 0, victim_script, health)
	var attack_script := ScriptedController.new().look(0, yaw_towards(attacker_at, origin))
	if kind == "guard" or kind == "swinging":
		attack_script.attack(BLOW_TICK - 22, 40 if scenario["heavy"] else 1) # a real swing: it is what is parried / what the victim is hit during
	var attacker := spawn(attacker_at, yaw_towards(attacker_at, origin), 200 + slot, 1, attack_script, 1000.0)
	if kind == "guard":
		victim.stamina.value = 3.0
	_victims[slot] = victim
	_attackers[slot] = attacker


func _describe(scenario: Dictionary) -> String:
	var from: Vector2 = scenario["from"]
	var side := "front" if from.y < 0.0 else "back"
	if absf(from.x) > absf(from.y):
		side = "left" if from.x < 0.0 else "right"
	var zones := ["head", "torso", "arms", "legs"]
	return "blow from the %s, %s, %s" % [side, zones[scenario.get("zone", 1)], "heavy" if scenario["heavy"] else "light"]


## What the visual itself recorded about the blow (the real direction, zone and force), when it records it.
func _described_by_the_visual(victim: Unit) -> String:
	if victim.visual == null or not victim.visual.has_method("death_facts"):
		return ""
	var facts: Variant = victim.visual.call("death_facts")
	if facts == null:
		return ""
	if not facts.has_blow:
		return "no blow"
	var sides := {1: "front", 2: "back", 3: "left", 4: "right"} # DeathRule.Sector
	var zones := ["head", "torso", "arms", "legs"]
	return "blow from the %s, %s, %s%s" % [sides.get(facts.sector, "?"), zones[facts.zone], "heavy" if facts.heavy else "light", ", running" if facts.moving else ""]


func _physics_process(delta: float) -> void:
	super(delta)
	var slot := mini(tick() / _slot_ticks, _slots.size() - 1)
	var local := tick() - slot * _slot_ticks
	if _victims[slot] == null:
		_stage(slot) # each death starts with fresh units, so the scripts begin at tick 0
	var scenario: Dictionary = SCENARIOS[_slots[slot]]
	var victim := _victims[slot]
	var line := "%d / %d   %s" % [slot + 1, _slots.size(), scenario["title"]]
	if _tag != "":
		line = "%s   %s" % [_tag, scenario["title"]]
	var described := _described_by_the_visual(victim) if victim.is_dead else ""
	if described == "" and scenario.get("victim", "") != "kill":
		described = _describe(scenario)
	if described != "":
		line += "\n" + described
	if victim.is_dead and victim.visual != null and victim.visual.has_method("death_variant"):
		var variant: Variant = victim.visual.call("death_variant")
		if variant != null:
			line += "  ->  " + String(variant.label)
	caption(line)
	# The staged blow: if the swing has not killed the victim by now, the killing blow lands.
	if local == BLOW_TICK + 22 and not victim.is_dead:
		if scenario.get("victim", "") == "kill":
			victim.combat.kill()
		else:
			var direction := Vector3(-scenario["from"].x, 0.0, -scenario["from"].y).normalized()
			var zone: int = scenario.get("zone", Unit.Zone.TORSO)
			var height: float = [1.65, 1.2, 1.0, 0.4][zone]
			victim.combat.receive_hit(_attackers[slot], zone, victim.global_position + Vector3.UP * height, direction,
					Unit.AttackKind.HEAVY if scenario["heavy"] else Unit.AttackKind.LIGHT, 0, _attackers[slot].equipment.weapon)
	# Camera: two angles per death.
	var centre := victim.global_position + Vector3(0.0, 0.9, 0.0)
	if local < _slot_ticks / 2:
		look_camera(centre + Vector3(3.4, 1.3, 4.2), centre)
	else:
		look_camera(centre + Vector3(-3.8, 1.0, -3.2), centre)
