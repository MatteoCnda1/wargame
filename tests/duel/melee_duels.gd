extends DemoStage
## Eight AI-against-AI duels at once on the same field, filmed from a slowly circling camera, with the
## sound of the fights (real units: they carry their audio). When a duel ends (one of the two is dead) both
## get up again after a pause with new seeds, so the scene can run as long as needed.
##   flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/melee_duels.tscn 900 <dir> melee 30 6

const PAIRS: int = 8
const COLUMNS: int = 4
const SPACING: Vector2 = Vector2(5.2, 6.4)
const GAP: float = 1.7
const RESET_PAUSE_TICKS: int = 150
const SEED: int = 31

var _pairs: Array = [] # [{units: [Unit, Unit], controllers: [DuelAIController, DuelAIController], at: Vector3, dead_ticks: int, round: int}]
var _angle: float = 0.35


func _ready() -> void:
	super()
	for i: int in PAIRS:
		var column := i % COLUMNS
		var row := i / COLUMNS
		var centre := Vector3((float(column) - float(COLUMNS - 1) * 0.5) * SPACING.x, 0.0, (float(row) - 0.5) * SPACING.y)
		var pair := {"units": [], "controllers": [], "at": centre, "dead_ticks": 0, "round": 0}
		for side: int in 2:
			var controller := DuelAIController.new()
			var level: String = ["hard", "normal"][(side + i) % 2]
			controller.difficulty = load("res://game/data/ai/duel_ai_%s.tres" % level) as DuelAIDifficulty
			controller.rng_seed = SEED * 100 + i * 2 + side
			var at := centre + Vector3(0.0, 0.0, GAP if side == 0 else -GAP)
			var unit := spawn(at, 0.0 if side == 0 else PI, 10 + i * 2 + side, side, controller, 100.0)
			pair["units"].append(unit)
			pair["controllers"].append(controller)
		for side: int in 2:
			(pair["controllers"][side] as DuelAIController).set_target(pair["units"][1 - side])
		_pairs.append(pair)
	look_camera(Vector3(sin(_angle) * 12.5, 5.5, cos(_angle) * 12.5), Vector3(0.0, 0.8, 0.0))


func _physics_process(delta: float) -> void:
	super(delta)
	var alive_pairs := 0
	for i: int in PAIRS:
		var pair: Dictionary = _pairs[i]
		var units: Array = pair["units"]
		if (units[0] as Unit).is_dead or (units[1] as Unit).is_dead:
			pair["dead_ticks"] += 1
			if pair["dead_ticks"] >= RESET_PAUSE_TICKS:
				pair["dead_ticks"] = 0
				pair["round"] += 1
				var centre: Vector3 = pair["at"]
				(units[0] as Unit).respawn(Transform3D(Basis.IDENTITY, centre + Vector3(0.0, 0.0, GAP)))
				(units[1] as Unit).respawn(Transform3D(Basis(Vector3.UP, PI), centre + Vector3(0.0, 0.0, -GAP)))
				for side: int in 2:
					(pair["controllers"][side] as DuelAIController).reseed(SEED * 100 + i * 2 + side + int(pair["round"]) * 17)
		else:
			alive_pairs += 1
	caption("%d duels   %d still fighting" % [PAIRS, alive_pairs])


func _process(delta: float) -> void:
	_angle += 0.045 * delta
	var radius := 12.5
	var height := 5.5
	look_camera(Vector3(sin(_angle) * radius, height, cos(_angle) * radius), Vector3(0.0, 0.8, 0.0))
