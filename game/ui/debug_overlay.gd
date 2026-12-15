class_name DebugOverlay
extends CanvasLayer
## On-screen performance readout (FPS, frame time, draw calls, VRAM, Effekseer instances).
## Toggle with F12. Used to measure every phase against the budget in docs/TECH.md §3.

## F12: F3 is the fourth squad (GDD 11).
@export var toggle_key: Key = KEY_F12
@export var refresh_interval: float = 0.25
@export var show_controls_hint: bool = true
## Size of the text (0 = the theme's default).
@export var font_size: int = 0
## How many of the latest Favor gains and losses the overlay lists (the journal of the fighter keeps more).
@export var favor_journal_lines: int = 6

var _label: Label
var _elapsed: float = 0.0
var _favor_unit: Unit


func _ready() -> void:
	layer = 100
	_label = Label.new()
	_label.position = Vector2(12.0, 12.0)
	_label.add_theme_color_override("font_color", Color.WHITE)
	_label.add_theme_color_override("font_outline_color", Color.BLACK)
	_label.add_theme_constant_override("outline_size", 4)
	if font_size > 0:
		_label.add_theme_font_size_override("font_size", font_size)
	add_child(_label)
	_label.text = _build_text()


## Shows the Favor, the tier, the dishonour and the latest gains and losses of `unit` (null to stop). Provisional:
## the real interface comes with phase 9; this is for tuning the scale (docs/TECH.md 5.7).
func watch_favor(unit: Unit) -> void:
	_favor_unit = unit
	if _label != null:
		_label.text = _build_text()


func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.physical_keycode == toggle_key:
		visible = not visible


func _process(delta: float) -> void:
	_elapsed += delta
	if not visible or _elapsed < refresh_interval:
		return
	_elapsed = 0.0
	_label.text = _build_text()


func _build_text() -> String:
	var lines := PackedStringArray()
	var fps := Engine.get_frames_per_second()
	lines.append("FPS %d  (%.2f ms)" % [fps, 1000.0 / maxf(fps, 1.0)])
	lines.append("Draw calls %d   Primitives %d" % [
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	lines.append("VRAM %.0f MB" % (RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0))
	if Engine.has_singleton("EffekseerSystem"):
		var effekseer := Engine.get_singleton("EffekseerSystem")
		lines.append("Effekseer instances %d" % int(effekseer.call("get_total_instance_count")))
	lines.append_array(favor_lines())
	var version: Dictionary = Engine.get_version_info()
	lines.append("%s | Godot %s" % [RenderingServer.get_video_adapter_name(), version.get("string", "?")])
	if show_controls_hint:
		lines.append("F12 overlay | RMB look | WASD/ZQSD move | E/Q(A) up/down | Shift fast | Ctrl slow | wheel speed")
	return "\n".join(lines)


## The Favor block of the overlay: total, tier reached out of all, next threshold, dishonour, then the latest
## journal entries (newest last). Empty when no unit is watched.
func favor_lines() -> PackedStringArray:
	var lines := PackedStringArray()
	if _favor_unit == null or not is_instance_valid(_favor_unit):
		return lines
	var favor := _favor_unit.favor
	var next := favor.next_threshold()
	lines.append("Favor %.1f   tier %d/%d (next %s)   dishonour %.1f   [unit %d, army %d]" % [
		favor.value, favor.tier, favor.rules.tier_thresholds.size(), "%.0f" % next if next >= 0.0 else "-",
		favor.dishonor, _favor_unit.unit_id, _favor_unit.army_id])
	var first := maxi(0, favor.journal.size() - favor_journal_lines)
	for i: int in range(first, favor.journal.size()):
		lines.append("  " + UnitFavor.describe(favor.journal[i]))
	return lines
