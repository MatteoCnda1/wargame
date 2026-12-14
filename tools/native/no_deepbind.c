/* LD_PRELOAD shim for the sanitizer test run (tools/test_native_asan.sh).
 * Godot dlopens every GDExtension with RTLD_DEEPBIND, which the AddressSanitizer runtime refuses to
 * intercept (it aborts). Loaded BEFORE libasan, this shim sees the call first, drops the flag and
 * hands over to the next dlopen (the sanitizer's). Nothing else changes. */
#define _GNU_SOURCE
#include <dlfcn.h>

void *dlopen(const char *filename, int flags) {
	static void *(*real_dlopen)(const char *, int) = 0;
	if (!real_dlopen) {
		real_dlopen = (void *(*)(const char *, int))dlsym(RTLD_NEXT, "dlopen");
	}
	return real_dlopen(filename, flags & ~RTLD_DEEPBIND);
}
