class_name ReverbPreset
extends Resource
## The settings of an AudioEffectReverb for one kind of place (open field, forest, river bank, cave).
## AmbiencePlaces blends the presets by how much the listener is in each place.

@export_range(0.0, 1.0) var room_size: float = 0.2
@export_range(0.0, 1.0) var damping: float = 0.5
@export_range(0.0, 1.0) var spread: float = 1.0
@export_range(0.0, 1.0) var wet: float = 0.1
@export_range(0.0, 1.0) var dry: float = 1.0
@export_range(0.0, 1.0) var hipass: float = 0.0
## Early reflection delay (ms).
@export_range(20.0, 500.0) var predelay_ms: float = 150.0
@export_range(0.0, 1.0) var predelay_feedback: float = 0.4


## The preset between `a` and `b` (`t` 0 = a, 1 = b).
static func blend(a: ReverbPreset, b: ReverbPreset, t: float) -> ReverbPreset:
	var out := ReverbPreset.new()
	out.room_size = lerpf(a.room_size, b.room_size, t)
	out.damping = lerpf(a.damping, b.damping, t)
	out.spread = lerpf(a.spread, b.spread, t)
	out.wet = lerpf(a.wet, b.wet, t)
	out.dry = lerpf(a.dry, b.dry, t)
	out.hipass = lerpf(a.hipass, b.hipass, t)
	out.predelay_ms = lerpf(a.predelay_ms, b.predelay_ms, t)
	out.predelay_feedback = lerpf(a.predelay_feedback, b.predelay_feedback, t)
	return out


func copy_from(other: ReverbPreset) -> void:
	room_size = other.room_size
	damping = other.damping
	spread = other.spread
	wet = other.wet
	dry = other.dry
	hipass = other.hipass
	predelay_ms = other.predelay_ms
	predelay_feedback = other.predelay_feedback
