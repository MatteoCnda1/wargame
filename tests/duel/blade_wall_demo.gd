extends DemoStage
## A fighter swings at an opponent standing behind a 0.2 m wall. With the scenery ray (default) the blade
## stops at the wall: no blow lands. With the environment variable WALL_BEFORE=1 the ray is switched off
## (DamageRules.scenery_mask = 0, what the game did before) and the blows go through the wall.
##   flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/blade_wall_demo.tscn 300 <dir> blade_wall_after 30 3
##   WALL_BEFORE=1 flock /tmp/wargame-gpu.lock tools/render_video.sh ... blade_wall_before

var _fighter: Unit
var _victim: Unit
var _landed: int = 0
var _before: bool = false


func _ready() -> void:
	super()
	_before = OS.get_environment("WALL_BEFORE") == "1"
	var rules := load("res://game/data/combat/damage_rules.tres") as DamageRules
	if _before:
		rules = rules.duplicate() as DamageRules
		rules.scenery_mask = 0
	var script := ScriptedController.new()
	for swing: int in 6:
		script.attack(20 + swing * 45)
	_fighter = spawn(Vector3(0.0, 0.0, 1.3), 0.0, 1, 0, script, 1000.0)
	_victim = spawn(Vector3(0.0, 0.0, 0.0), PI, 2, 1, null, 1000.0)
	_fighter.combat.rules = rules
	add_box(Vector3(0.0, 1.1, 0.65), Vector3(2.4, 2.2, 0.2), Vector3.ZERO, Color(0.62, 0.55, 0.45))
	_fighter.hit_landed.connect(func(_info: HitInfo) -> void: _landed += 1)
	look_camera(Vector3(2.6, 1.7, 3.0), Vector3(0.0, 1.0, 0.6))


func _physics_process(delta: float) -> void:
	super(delta)
	caption("%s   blows that landed: %d   victim health %d" % ["WITHOUT the scenery ray" if _before else "with the scenery ray", _landed, int(_victim.health_value)])
