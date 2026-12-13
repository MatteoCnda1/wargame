extends Node
## Review video of the gamepad controls: the real duel (tests/duel/duel_greybox.tscn, player =
## PlayerController, opponent = duel AI) played by a simulated gamepad (GamepadPilot), with a small
## drawing of the pad and a caption on top. Nothing here reads a real device.
##   flock /tmp/wargame-gpu.lock tools/render_video.sh res://tests/duel/gamepad_demo.tscn 900 <dir> gamepad_duel 30

const DUEL_SCENE: PackedScene = preload("res://tests/duel/duel_greybox.tscn")

var duel: DuelGreybox
var pilot: GamepadPilot


func _ready() -> void:
	duel = DUEL_SCENE.instantiate() as DuelGreybox
	duel.ai_difficulty = 0
	add_child(duel)
	# A long fight for the video: the pilot is a stand-in for a player, not a good one.
	for pair: Array in [[duel.player, 600.0], [duel.dummy, 400.0]]:
		var unit := pair[0] as Unit
		unit.health.max_value = pair[1]
		unit.health.value = pair[1]
		unit.health_changed.emit(unit.health.value, unit.health.max_value)
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var overlay := GamepadOverlay.new()
	overlay.position = Vector2(1280.0 - GamepadOverlay.PANEL_SIZE.x - 16.0, 720.0 - GamepadOverlay.PANEL_SIZE.y - 16.0)
	layer.add_child(overlay)
	var caption := Label.new()
	caption.position = Vector2(0.0, 150.0)
	caption.size = Vector2(1280.0, 50.0)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.add_theme_font_size_override("font_size", 34)
	caption.add_theme_color_override("font_outline_color", Color.BLACK)
	caption.add_theme_constant_override("outline_size", 8)
	layer.add_child(caption)
	pilot = GamepadPilot.new()
	pilot.duel = duel
	pilot.overlay = overlay
	pilot.caption_label = caption
	add_child(pilot)
