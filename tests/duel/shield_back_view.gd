extends DemoStage
## The player's shield seen from behind, in first person: raised against an opponent at contact, then the
## player turns on the spot (the sun and the shadow of the body fall differently on the back of the shield at
## every heading), then a close third person view of the back of the shield. Used to check the planks, the
## straps, the grip and that the lighting stays stable.
##   flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/shield_back_view.tscn 300 <dir> <name> 30 4

var _player: Unit
var _opponent: Unit


func _ready() -> void:
	super()
	var script := ScriptedController.new().look(0, 0.0).block(20, true)
	for t: int in range(150, 331, 6):
		script.look(t, _yaw_at(t))
	_player = spawn(Vector3.ZERO, 0.0, 1, 0, script, 1000.0)
	_opponent = spawn(Vector3(0.0, 0.0, -1.1), PI, 2, 1, ScriptedController.new().look(0, PI), 1000.0)
	(_player.visual as UnitVisual).set_first_person(true)


static func _yaw_at(t: int) -> float:
	return clampf(float(t) - 150.0, 0.0, 180.0) / 180.0 * TAU # a full turn: the light changes on the shield


func _physics_process(delta: float) -> void:
	super(delta)
	var t := tick()
	var yaw := _player.look_yaw
	if t < 330:
		caption("First person, shield raised at contact" if t < 150 else "The player turns: the same shield, every heading")
		var eyes := _player.get_socket(&"head")
		camera.global_position = eyes.global_position
		camera.global_basis = Basis.from_euler(Vector3(0.0, yaw, 0.0))
		camera.fov = 85.0
		camera.near = 0.05
	else:
		caption("Third person, from behind the shield")
		(_player.visual as UnitVisual).set_first_person(false)
		var node := _player.visual.get("_shield_node") as Node3D
		var centre := node.global_position
		var back := node.global_basis * Vector3(0.0, 0.0, -1.0)
		look_camera(centre + back * 1.1 + Vector3(0.0, 0.1, 0.0), centre)
		camera.fov = 55.0
