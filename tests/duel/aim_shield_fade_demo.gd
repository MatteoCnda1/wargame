extends DemoStage
## Review films of aim-shield-fade (phase 2b): the shield slung on the back of the player who aims over the shoulder.
##   aim   the player aims a bow (button held) at 0, +40 and -30 degrees, then lets go: the shield goes see-through on the way in and
##         opaque on the way out. `shield_opacity` >= 0 overrides the tuned opacity: 1.0 films the "before" (the shield hides the
##         lower left quarter of the screen), the tuned value the "after". Same script, same camera.
##   real  the realistic shields (rondache and écu, game/weapons/) beside a mannequin: their opacity goes down and up (instance
##         uniform of weapon_fade.gdshaderinc), then the camera runs into the écu to show the fade near the camera.
## Film with:
##   flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/aim_shield_fade_aim.tscn 240 <dir> <name> 30 4

@export_enum("aim", "real") var scenario: String = "aim"
## -1 keeps the tuned opacity (game/data/visual/unit_visual_tuning.tres).
@export var shield_opacity: float = -1.0

const AIM_TICKS: int = 480
var _player: Unit
var _rig: UnitCameraRig
var _shields: Array[WeaponModel] = []


func _ready() -> void:
	super()
	ProjectileSystem.reset()
	if scenario == "aim":
		_setup_aim()
	else:
		_setup_real()


func _setup_aim() -> void:
	var script := ScriptedController.new()
	script.block(20, true)
	script.attack(20, 5000)
	script.look(20, 0.0, 0.0)
	script.look(130, deg_to_rad(40.0), 0.0)
	script.look(250, deg_to_rad(-30.0), 0.0)
	script.look(370, 0.0, 0.0)
	script.attack(400, 1)
	script.block(400, false)
	var stats := UnitStats.new()
	stats.max_health = 2000.0
	_player = UnitSpawner.spawn(self, Vector3.ZERO, 0.0, 1, 0, script, 0, true, stats)
	_player.equipment.slot = Unit.WeaponSlot.BOW
	_player.ranged.reset()
	_player.ranged.set_nocked(true)
	_player.solid.reset()
	for i: int in 3:
		var dummy := DummyController.new()
		var target := UnitSpawner.spawn(self, Vector3(-4.0 + 4.0 * float(i), 0.0, -26.0), PI, 100 + i, 1, dummy, 0, true, stats)
		target.look_yaw = PI
	if shield_opacity >= 0.0:
		var visual := _player.visual as UnitVisual
		var tuning := visual.tuning.duplicate() as UnitVisualTuning
		tuning.aimed_slung_shield_opacity = shield_opacity
		visual.tuning = tuning
	_rig = UnitCameraRig.new()
	_rig.target = _player
	add_child(_rig)
	_rig.camera.current = true
	_rig.settings.shake_enabled = false
	var hud := RangedHud.new()
	add_child(hud)
	hud.bind(_player)


func _setup_real() -> void:
	var mannequin := spawn(Vector3.ZERO, 0.0, 1, 0, ScriptedController.new().look(0, 0.0), 1000.0)
	mannequin.look_yaw = 0.0
	var places: Array = [["shield_round", Vector3(-0.95, 1.15, 0.2)], ["shield_heater", Vector3(0.95, 1.15, 0.2)]]
	for place: Array in places:
		var scene := load("res://assets/models/weapons/%s/%s.tscn" % [place[0], place[0]]) as PackedScene
		var model := scene.instantiate() as WeaponModel
		add_child(model)
		model.position = place[1]
		model.set_army(Color(0.78, 0.18, 0.16), Color(0.92, 0.9, 0.82), 2 if place[0] == "shield_round" else 5)
		ProximityFade.apply(model, 0.25, 0.6)
		_shields.append(model)
		# Something to see through the shield: a bright post behind it.
		add_box(model.position + Vector3(0.0, -0.3, -0.5), Vector3(0.12, 1.6, 0.12), Vector3.ZERO, Color(0.95, 0.85, 0.2))
	look_camera(Vector3(0.0, 1.35, 3.2), Vector3(0.0, 1.1, 0.0))


func _physics_process(delta: float) -> void:
	super(delta)
	if scenario == "aim":
		var visual := _player.visual as UnitVisual
		var opacity: float = visual.get("_slung_opacity")
		caption("%s   shield opacity %d %%" % ["AIMING" if _player.ranged.is_aiming else "not aiming", roundi(opacity * 100.0)])
	else:
		_follow_real()


func _follow_real() -> void:
	var t := tick()
	var tuned: float = (load("res://game/data/visual/unit_visual_tuning.tres") as UnitVisualTuning).aimed_slung_shield_opacity
	var opacity: float = 1.0
	if t >= 20 and t < 80:
		opacity = lerpf(1.0, tuned, float(t - 20) / 60.0)
	elif t >= 80 and t < 220:
		opacity = tuned
	elif t >= 220 and t < 280:
		opacity = lerpf(tuned, 1.0, float(t - 220) / 60.0)
	for model: WeaponModel in _shields:
		DitherFade.apply(model, opacity, {})
	if t < 300:
		caption("real shields (rondache, écu): opacity %d %%" % roundi(opacity * 100.0))
		look_camera(Vector3(0.0, 1.35, 3.2), Vector3(0.0, 1.1, 0.0))
	else:
		# The camera runs into the écu and comes back: it dissolves near the lens instead of cutting the picture.
		var u: float = clampf(float(t - 300) / 150.0, 0.0, 1.0)
		var back: float = 1.0 - absf(2.0 * u - 1.0) # 0 -> 1 -> 0
		var eye := Vector3(0.95, 1.2, lerpf(3.0, 0.32, back))
		look_camera(eye, Vector3(0.95, 1.15, 0.2))
		var distance: float = eye.distance_to(_shields[1].position)
		caption("fade near the camera: %.2f m from the écu" % distance)
