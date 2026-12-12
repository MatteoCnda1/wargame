## Rewrites game/data/visual/unit_visual_tuning.tres so that EVERY exported value is written
## explicitly (ResourceSaver omits values equal to the script default, which hides the tuning
## from anyone reading the .tres). Usage:
##   godot --headless --path . --script res://tools/write_tuning_tres.gd
## Hit zones and ragdoll data stay in their own resources; this only touches the tuning file.
extends SceneTree

const PATH := "res://game/data/visual/unit_visual_tuning.tres"
const ZONE_SCRIPT := "res://game/data/visual/hit_zone_data.gd"
const TUNING_SCRIPT := "res://game/data/visual/unit_visual_tuning.gd"


func _init() -> void:
	var tuning: UnitVisualTuning = load(PATH)
	var lines: PackedStringArray = []
	var zones: Array = tuning.hit_zones
	lines.append("[gd_resource type=\"Resource\" script_class=\"UnitVisualTuning\" load_steps=%d format=3]\n" % (zones.size() + 3))
	lines.append("[ext_resource type=\"Script\" path=\"%s\" id=\"1_tuning\"]" % TUNING_SCRIPT)
	lines.append("[ext_resource type=\"Script\" path=\"%s\" id=\"2_zone\"]\n" % ZONE_SCRIPT)
	var zone_props: Array[String] = _storage_props(zones[0] if not zones.is_empty() else null)
	for i in zones.size():
		lines.append("[sub_resource type=\"Resource\" id=\"zone_%d\"]" % i)
		lines.append("script = ExtResource(\"2_zone\")")
		for p in zone_props:
			lines.append("%s = %s" % [p, var_to_str(zones[i].get(p))])
		lines.append("")
	lines.append("[resource]")
	lines.append("script = ExtResource(\"1_tuning\")")
	for p in _storage_props(tuning):
		if p == "hit_zones":
			var refs: PackedStringArray = []
			for i in zones.size():
				refs.append("SubResource(\"zone_%d\")" % i)
			lines.append("hit_zones = Array[ExtResource(\"2_zone\")]([%s])" % ", ".join(refs))
		else:
			lines.append("%s = %s" % [p, var_to_str(tuning.get(p))])
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	f.store_string("\n".join(lines) + "\n")
	f.close()
	print("wrote ", PATH)
	quit()


func _storage_props(obj: Object) -> Array[String]:
	var out: Array[String] = []
	if obj == null:
		return out
	for info: Dictionary in obj.get_property_list():
		if (info["usage"] as int) & PROPERTY_USAGE_STORAGE and (info["usage"] as int) & PROPERTY_USAGE_SCRIPT_VARIABLE:
			out.append(info["name"] as String)
	return out
