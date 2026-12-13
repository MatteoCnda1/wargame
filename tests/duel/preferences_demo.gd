extends DemoStage
## Review video of the player preferences: the shared PlayerPreferences resource is changed WHILE the
## scene runs (field of view, camera distance, shoulder) and the camera follows at once, with the
## values written on screen. No menu: the demo calls the same set_value() the options menu will.
##   flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/preferences_demo.tscn 180 <dir> preferences 15 3

## [tick, preference, value]: applied in order when the tick comes.
const STEPS: Array = [
	[60, &"fov_third_person", 100.0],
	[180, &"camera_distance", 6.0],
	[300, &"shoulder_side", -1],
	[420, &"fov_third_person", 55.0],
	[420, &"camera_distance", 2.0],
	[420, &"shoulder_side", 1],
	[540, &"RESET", 0.0],
]

var _rig: UnitCameraRig
var _prefs: PlayerPreferences
var _last_change: String = "defaults"


func _ready() -> void:
	super()
	_prefs = PlayerPreferences.current()
	_prefs.reset_to_defaults()
	var player := spawn(Vector3(0.0, 0.0, 6.0), 0.0, 1, 0, UnitController.new(), 600.0)
	spawn(Vector3(0.0, 0.0, 0.5), PI, 2, 1, UnitController.new(), 600.0)
	for x: float in [-9.0, -5.0, 5.0, 9.0]:
		add_box(Vector3(x, 1.5, -4.0 + absf(x) * 0.5), Vector3(1.0, 3.0, 1.0))
	_rig = UnitCameraRig.new()
	_rig.target = player
	add_child(_rig)
	_rig.camera.current = true
	camera.current = false


func _physics_process(delta: float) -> void:
	super(delta)
	for step: Array in STEPS:
		if tick() == int(step[0]):
			if step[1] == &"RESET":
				_prefs.reset_to_defaults()
				_last_change = "reset_to_defaults()"
			else:
				_prefs.set_value(step[1], step[2])
				_last_change = "set_value(%s, %s)" % [step[1], str(step[2])]
	caption("fov %.0f   distance %.1f m   shoulder %s      %s" % [
		_rig.camera.fov, _rig.settings.arm_length, "right" if _rig.settings.shoulder_side > 0 else "left", _last_change])
