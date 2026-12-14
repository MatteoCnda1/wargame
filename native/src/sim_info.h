#pragma once

#include <godot_cpp/classes/object.hpp>
#include <godot_cpp/variant/dictionary.hpp>

namespace godot {

// What the loaded library was built with, so that a test (and the log) can prove it has the flags the
// determinism rules require: SimInfo.describe() from GDScript.
class SimInfo : public Object {
	GDCLASS(SimInfo, Object)

protected:
	static void _bind_methods();

public:
	static Dictionary describe();
};

} // namespace godot
