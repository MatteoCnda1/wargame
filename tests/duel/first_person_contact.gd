extends Node3D
## First person at contact: the player walks into the opponent (1 m apart), swings three light blows, a
## heavy one, raises the shield, while the opponent swings back. Used to film the view as it is and to
## measure how much of the screen the bodies cover (tools/measure_cover.py reads the frames).
##   flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/first_person_contact.tscn 230 <dir> <name> 30
## FP_MEASURE (environment) turns the scene into a measure: everything but the two fighters is hidden and
## the fighters are drawn flat, opponent in blue (red in the "colors" modes), the player's own body in
## green and its sword and shield in green with half blue (yellow in the "colors" modes):
##   before_distance / after_distance  the colour carries the distance to the camera (red channel, 2 m = 1);
##                                     "after" discards what the fade removes (nothing nearer than the
##                                     `min` distance of the production tuning is drawn), "before" keeps all
##   before_colors / after_colors      flat red (opponent) and green (own) with the production materials
##                                     (their fade included in "after"): the real coverage of the screen
## Without FP_MEASURE the scene plays as the game would draw it.

const OPPONENT_Z: float = 3.2
const SHADER_CODE: String = """
shader_type spatial;
render_mode unshaded;
uniform vec3 tint = vec3(0.0, 0.0, 1.0);
uniform float fade_min = 0.0;
void fragment() {
	float d = length(VERTEX);
	if (d <= fade_min) { discard; }
	ALBEDO = vec3(clamp(d / 2.0, 0.0, 1.0), tint.g, tint.b);
}
"""

@onready var duel: DuelGreybox = $Duel

var _tick: int = 0
var _mode: String = ""
var _log: FileAccess


func _ready() -> void:
	_mode = OS.get_environment("FP_MEASURE")
	if OS.get_environment("FP_LOG") != "":
		_log = FileAccess.open(OS.get_environment("FP_LOG"), FileAccess.WRITE) # tick,player state,opponent state
	var player := duel.player
	var opponent := duel.dummy
	player.global_transform = Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 4.9))
	opponent.global_transform = Transform3D(Basis(Vector3.UP, PI), Vector3(0.0, 0.0, OPPONENT_Z))
	opponent.look_yaw = PI
	opponent.health.max_value = 1.0e5
	opponent.health.reset()
	opponent.set_controller(_opponent_script()).free()
	player.set_controller(_player_script())
	duel.rig.set_mode(UnitCameraRig.Mode.FIRST_PERSON)


func _player_script() -> ScriptedController:
	return ScriptedController.new() \
		.look(0, 0.0, 0.0) \
		.stop(0) \
		.move(10, Vector2(0.0, 1.0)) \
		.stop(60) \
		.attack(75).attack(105).attack(135) \
		.attack(185, 30) \
		.block(285, true).block(345, false) \
		.attack(365)


func _opponent_script() -> ScriptedController:
	return ScriptedController.new() \
		.attack(95).attack(155).attack(225).attack(300).attack(330)


func _physics_process(_delta: float) -> void:
	_tick += 1
	if _log != null:
		_log.store_line("%d,%d,%d" % [_tick, duel.player.combat_state, duel.dummy.combat_state])
	if _tick == 2 and _mode != "":
		_measure_setup()


func _measure_setup() -> void:
	for node: Node in find_children("*", "CanvasLayer", true, false):
		(node as CanvasLayer).visible = false
	var environment: Environment = (find_children("*", "WorldEnvironment", true, false)[0] as WorldEnvironment).environment
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_DISABLED
	environment.fog_enabled = false
	environment.glow_enabled = false
	var fighters: Array[Node] = [duel.player, duel.dummy]
	# Everything that is not a fighter disappears (floor, pillars, labels).
	for node: Node in find_children("*", "VisualInstance3D", true, false):
		var inside: bool = false
		for fighter: Node in fighters:
			inside = inside or fighter.is_ancestor_of(node)
		if not inside:
			(node as VisualInstance3D).visible = false
	var no_fade: bool = _mode.begins_with("before")
	for unit: Unit in [duel.player, duel.dummy]:
		var visual := unit.visual as UnitVisual
		if no_fade:
			visual.tuning = visual.tuning.duplicate()
			visual.tuning.fade_max_distance = 0.0
			visual.tuning.own_body_fade_max_distance = 0.0
			visual.tuning.own_gear_fade_max_distance = 0.0
		visual.set_first_person(unit == duel.player) # re-applies the fade with the tuning above
		_paint(unit, visual)


func _paint(unit: Unit, visual: UnitVisual) -> void:
	var own: bool = unit == duel.player
	var skeleton := visual.find_child("GeneralSkeleton", true, false) as Skeleton3D
	var shader := Shader.new()
	shader.code = SHADER_CODE
	for node: Node in unit.find_children("*", "MeshInstance3D", true, false):
		var mesh_instance := node as MeshInstance3D
		var is_body: bool = skeleton.is_ancestor_of(mesh_instance) and not visual.get_socket(&"weapon_r").is_ancestor_of(mesh_instance) and not visual.get_socket(&"shield_l").is_ancestor_of(mesh_instance)
		for surface: int in mesh_instance.mesh.get_surface_count():
			var source: Material = mesh_instance.get_active_material(surface)
			var painted: Material
			if _mode.ends_with("distance"):
				var shader_material := ShaderMaterial.new()
				shader_material.shader = shader
				# Opponent: blue. Own body: green. Own gear (sword, shield): green with half blue.
				shader_material.set_shader_parameter("tint", (Vector3(0.0, 1.0, 0.0) if is_body else Vector3(0.0, 1.0, 0.5)) if own else Vector3(0.0, 0.0, 1.0))
				var fade_min: float = 0.0
				if _mode.begins_with("after"):
					fade_min = visual.tuning.own_body_fade_min_distance if own and is_body else (visual.tuning.own_gear_fade_min_distance if own else visual.tuning.fade_min_distance)
				shader_material.set_shader_parameter("fade_min", fade_min)
				painted = shader_material
			else:
				var flat := (source.duplicate() as StandardMaterial3D) # keeps the fade of the production material
				flat.albedo_color = (Color(0.0, 1.0, 0.0) if is_body else Color(1.0, 1.0, 0.0)) if own else Color(1.0, 0.0, 0.0)
				flat.albedo_texture = null
				flat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
				flat.vertex_color_use_as_albedo = false
				painted = flat
			mesh_instance.set_surface_override_material(surface, painted)
