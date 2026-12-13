extends DemoStage
## An opponent walks straight into a raised shield and keeps pressing (the head, the shoulders and the arms
## against the shield), then swings at it. Two copies of the scene play at once: the first is filmed from the
## eyes of the player (first person), the second from the side and from above (third person), so that
## the same contact is seen both ways. The measure of the contact is in tools/measure_contact.gd.
##   flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/shield_head_contact.tscn 330 <dir> <name> 30 4
## It only uses what the old code also has: it runs on older commits (the "before" film).

const FIRST_PERSON_TICKS: int = 170
const SPACING: float = 12.0

var _players: Array[Unit] = []
var _opponents: Array[Unit] = []


func _ready() -> void:
	super()
	for i: int in 2:
		var origin := Vector3(float(i) * SPACING, 0.0, 0.0)
		var player := spawn(origin, 0.0, 10 + i, 0, ScriptedController.new().look(0, 0.0).block(10, true), 1.0e6)
		var opponent_script := ScriptedController.new().look(0, PI).move(20, Vector2(0.0, 1.0)).attack(210).attack(250)
		var opponent := spawn(origin + Vector3(0.0, 0.0, -3.0), PI, 20 + i, 1, opponent_script, 1.0e6)
		_players.append(player)
		_opponents.append(opponent)
	(_players[0].visual as UnitVisual).set_first_person(true)


func _physics_process(delta: float) -> void:
	super(delta)
	var t := tick()
	if t < FIRST_PERSON_TICKS:
		caption("First person: the opponent walks into the raised shield")
		var eyes := _players[0].get_socket(&"head")
		camera.global_position = eyes.global_position
		camera.global_basis = Basis.from_euler(Vector3(0.0, _players[0].look_yaw, 0.0))
		camera.fov = 85.0
		camera.near = 0.05
	else:
		camera.fov = 55.0
		var centre := _players[1].global_position + Vector3(0.0, 1.2, -0.4)
		if t < FIRST_PERSON_TICKS + 90:
			caption("Third person, from the side: head and shoulders against the shield")
			look_camera(centre + Vector3(3.2, 0.5, 0.0), centre)
		else:
			caption("Third person, from above, then the opponent swings")
			look_camera(centre + Vector3(0.6, 4.2, 1.2), centre)
