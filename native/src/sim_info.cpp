#include "sim_info.h"

#include <godot_cpp/core/class_db.hpp>

using namespace godot;

Dictionary SimInfo::describe() {
	Dictionary info;
#if defined(__clang__)
	info["compiler"] = String("clang ") + String::num_int64(__clang_major__);
#elif defined(__GNUC__)
	info["compiler"] = String("gcc ") + String::num_int64(__GNUC__);
#else
	info["compiler"] = String("unknown");
#endif
	info["real_t_bits"] = static_cast<int64_t>(sizeof(real_t) * 8);
#if defined(__FAST_MATH__)
	info["fast_math"] = true;
#else
	info["fast_math"] = false;
#endif
#if defined(__FMA__) || defined(__AVX2__) || defined(__AVX__)
	info["fma_or_avx"] = true;
#else
	info["fma_or_avx"] = false;
#endif
#if defined(__SANITIZE_ADDRESS__) || (defined(__has_feature) && __has_feature(address_sanitizer))
	info["asan"] = true;
#else
	info["asan"] = false;
#endif
#if defined(DEBUG_ENABLED)
	info["debug"] = true;
#else
	info["debug"] = false;
#endif
	return info;
}

void SimInfo::_bind_methods() {
	ClassDB::bind_static_method("SimInfo", D_METHOD("describe"), &SimInfo::describe);
}
