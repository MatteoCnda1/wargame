---
name: godot-cpp
description: >
  Writing, building, linting and testing the C++ GDExtension of the wargame project (native/, godot-cpp
  against Godot 4.7.2): determinism rules (GDScript float is double, Vector3 is float, no fast-math, no
  FMA), hot-path performance rules, safety, structure, commands for Linux and Windows. Use before touching
  anything under native/ or porting GDScript to C++ (lot sim-cpp).
---

# C++ (GDExtension) in wargame

The simulation core moves to C++ in phase 3 (docs/TECH.md 2.1). The GDScript tests stay the safety net:
a port is correct when the whole suite and `tools/determinism_trace.gd` give the same results as before.

## Determinism (the point of the whole exercise)
- **Precision per operation.** GDScript `float` = `double`. `Vector2/3` components, `Transform3D`, `Basis`,
  `Quaternion` are `float` (single precision build, `real_t`). Port each operation in the precision GDScript runs
  it in: `Vector3 - Vector3` in float, `.length()` in float (`sqrtf`), the result stored in a GDScript variable
  is a double, `atan2/wrapf/floor` on doubles. Never "simplify" by widening or narrowing a type.
- **Same operation order**, same grouping of sums. Floating point is not associative. No algebraic rewrite,
  no hoisting a division into a multiplication by the inverse.
- **No `-ffast-math`, no contraction.** `native/SConstruct` sets `-ffp-contract=off -fno-fast-math` on our sources and the
  build is baseline x86-64 (no FMA/AVX instruction may appear). Do not add `-march=native`, `-mfma`, `-Ofast`.
  `SimInfo.describe()` reports `fast_math` / `fma_or_avx`; `tests/unit/test_cpp_duel_geometry.gd` asserts them.
- **Math library.** Transcendental functions (`atan2`, `sin`, `cos`, `tan`, `asin`, `acos`, `pow`, `exp`, `log`...) are
  **never** called from the C library (`std::`, `::`, `__builtin_`, `f` variants) **nor from godot-cpp**: `godot::Math::*`
  (except the exact ones) and the trigonometric methods of its types (`Vector2::angle/from_angle/rotated`, `Vector3::angle_to`,
  `Basis(axis, angle)`, `get_euler`, `Quaternion::slerp`...) are compiled into our library and import `sinf/cosf/atan2f` from the DLL's
  UCRT, which differs from the engine's MinGW-w64 libm by one ulp (measured: 93 `atan2` in 100 000, lot `cpp-win-parity`).
  Go through `wargame::EngineMath` (`native/src/engine_math.h`), which calls the engine's own function, the one GDScript runs. Pure
  code is a `template <typename MathFns>`. A missing function, or a `float` version like the engine's `Vector3` methods, is added there
  through the engine's function (utility function pointer, or `variant_get_ptr_builtin_method` for builtin-type methods), with a
  bit-for-bit parity test, when a port needs it; never reimplemented. Exact operations (`+ - * /`, `sqrt`, `floor`, `ceil`, `trunc`,
  `round`, `fmod`, `fabs`) stay plain C++; `std::lerp/fmin/fmax` are not Godot's formulas: forbidden.
  Guards: `tools/lint_native.sh` (text search) and, the real one, `tools/check_native_imports.sh` (run after every build and by the lint):
  allow-list of the math functions each library imports. Linux and Windows still do not match each other (their engines differ):
  docs/TECH.md 2.1 "Règle de calcul" and 2.7. Godot's own helpers (`wrapf`, `is_equal_approx`) are copied in
  `duel_geometry_math.h` and checked against GDScript in the tests; copy and test, never "recall".
- **Fixed iteration order.** Iterate arrays by index, ids in ascending order. Never let the order of an
  `unordered_map/set`, a pointer value or a hash decide a result. Merging results of several threads: sort by id first.
- **Random numbers only from a seeded generator** passed in or owned by the simulation (`RandomNumberGenerator` with
  its seed, or a small PCG in C++ seeded from the game seed). Never `rand()`, time, or addresses.
- **Prove identity**, do not argue it: a GDScript reference kept in `tests/unit/`, thousands of random and boundary
  inputs compared with `var_to_bytes(a) == var_to_bytes(b)` (bits, sign of zero included), then the final SHA-256
  of `tools/determinism_trace.gd` equal before and after.

## Performance
- Cost model (measured, Godot 4.7.2, this laptop): a GDScript -> native method call costs about 15-35 ns, a property read about 70 ns
  (use `get_x()` methods), a `Variant`/`Dictionary`/`Array` return allocates. A small pure function gains little
  (the first port: 345 ns -> 100 ns net of the loop). **Port loops, not leaf functions**: one call per tick for all units.
- **No allocation in code that runs every tick**: no `new`, no `std::vector` growth, no `String`, no `Variant`. Size
  buffers at setup, reuse them (`resize` once, then clear without freeing).
- **Contiguous data**: structure of arrays (`std::vector<float>` per field or `PackedFloat32Array/PackedVector3Array`
  from GDScript, read with `ptr()`), indices not pointers. Take the raw pointer once per call, not per element.
- **No round trip into GDScript per unit** (`Callable.call`, signals, `Object::get/set` by name in a loop). Emit
  results as arrays and let GDScript apply them, or emit one signal per batch.
- **Work in batches**: `simulate(units_state_arrays, count)` once per tick, not `unit.simulate()` 150 times.
- Pass `Vector3` as `const Vector3 &`, scalars by value. Keep hot code in headers/`inline` pure functions
  (`*_math.h`, no Godot types) so the compiler can inline them and a plain C++ test could call them.

## Safety
- At every GDScript boundary validate with `ERR_FAIL_COND_MSG(...)`, `ERR_FAIL_INDEX(...)`, `ERR_FAIL_NULL(...)` (return a
  safe default). Inside a pure hot loop trust the invariants checked at the boundary.
- Warnings are errors for our code: `-Wall -Wextra -Werror` (godot-cpp headers are `-isystem`). `tools/lint_native.sh`
  runs clang-format (Godot style) and clang-tidy (bugprone, performance, clang-analyzer, a few readability), all as errors.
- Run `tools/test_native_asan.sh <filters>` (AddressSanitizer + UBSan) on every suite whose code you ported, before review.
  UB (signed overflow, bad shift, null deref, out-of-range index) is also a determinism bug.
- No exceptions (`-fno-exceptions`), no RTTI tricks, no globals with non-trivial constructors (load order).
- Never keep a `Variant`, `Object *` or `Node *` across ticks without owning it (`Ref<>`, object id + `ObjectDB::get_instance`).

## Structure
- `native/` : `SConstruct`, `.clang-format`, `.clang-tidy`, `godot-cpp/` (git submodule pinned on the tag `10.0.0-stable`,
  built with `api_version=4.7`; identical to Godot 4.7.2's own API, checked with `tools/check_godot_cpp_api.py`).
- `native/src/` : `register_types.cpp` (entry point `wargame_sim_init`, registers the classes at `MODULE_INITIALIZATION_LEVEL_SCENE`),
  one `<thing>.h/.cpp` per exposed class (Godot types, binding), one `<thing>_math.h` per pure algorithm (no Godot types).
- `game/native/wargame_sim.gdextension` and `game/native/bin/` : the libraries, committed through Git LFS
  (`linux|windows` x `debug|release`). The editor, `--script` runs and tests use the **debug** entry.
- Exposing a class: `class X : public RefCounted { GDCLASS(X, RefCounted) static void _bind_methods(); }`,
  `ClassDB::bind_method(D_METHOD("name", "arg"), &X::name)` for instances, `ClassDB::bind_static_method("X", D_METHOD(...), &X::fn)`
  for statics, `GDREGISTER_CLASS(X)` in `initialize_wargame_sim`. GDScript then just uses `X.new()` / `X.fn()` (typed, no `load`).
  A new `.gdextension` or class needs one `godot --headless --path . --import` to refresh `.godot/extension_list.cfg`.
- Keep a GDScript twin of anything ported (`tests/unit/*_reference.gd`) as the test oracle and the bench baseline.

## Commands
```
git submodule update --init native/godot-cpp          # once
pipx install scons clang-format clang-tidy            # once, no sudo (llvm-mingw: ~/.local/opt/llvm-mingw, docs/TECH.md)
tools/build_native.sh [linux|windows|all] [debug|release|all] [--asan]   # default: all all
tools/lint_native.sh [--fix]                          # clang-format + clang-tidy, exit 1 on any finding
godot --headless --path . --import                    # after adding a class / extension
godot --headless --path . --script res://tests/run_tests.gd [-- filter ...]
tools/test_native_asan.sh [--no-build] [filter ...]   # same tests with ASan + UBSan (LD_PRELOAD libasan, overlay project)
godot --headless --path . --script res://tests/bench/duel_geometry_bench.gd   # micro-bench of the first port
python3 -I tools/check_godot_cpp_api.py <dumped extension_api.json>           # bindings vs engine
```
Windows is cross-compiled from Linux with llvm-mingw (`use_mingw=yes use_llvm=yes`); check the export with
`~/.local/opt/llvm-mingw/bin/llvm-objdump -p <dll> | grep wargame_sim_init`. Loading it on Windows is tested on the Windows PC
(`tools/windows_pc.sh`: `tests` and `suite <ref>` return the suite's exit code; `suite` runs in its own slot, in parallel with other agents, on any commit including unpushed ones; `tools/run_suite.sh` adds the local fallback when the PC does not answer). Commit the rebuilt libraries together with the source that produced them.

## Review checklist (for the reviewer)
1. Every operation has the precision GDScript gives it; no float where GDScript has a double (or the other way); order of operations unchanged.
2. No `-ffast-math`, `-march=native`, FMA, `-Ofast`, `#pragma` changing FP behaviour; flags in `native/SConstruct` untouched or justified.
3. Equality is *proved*: the reference GDScript twin exists, tests compare bits (not `is_equal_approx`), including boundary and degenerate inputs
   (zero length, +-PI, signed zero, NaN/inf if reachable); the determinism trace hash is equal before/after.
4. No iteration order that depends on a hash, pointer or thread timing; no unseeded randomness; no static mutable state shared between games.
5. No allocation, `Variant`, `Dictionary`, `String` or GDScript callback in the per-tick path; buffers sized at setup.
6. Boundary checks (`ERR_FAIL_*`) on every argument coming from GDScript; no raw pointer kept after the call returns.
7. Lifetime: `Ref<>` for RefCounted, no `Object *` stored; nothing freed while GDScript still holds it.
8. The call granularity is a batch, not one native call per unit per tick (call cost vs gain was measured).
9. clang-format and clang-tidy clean, `-Werror` build clean on Linux **and** Windows; ASan/UBSan run on the concerned suites reported.
10. Libraries rebuilt from the committed sources (all four): compare the SHA-256 of a rebuilt library with the committed one (the same source must give the same bytes); `.gdextension` paths match the file names; `*.asan.so` never committed.
11. Tests added or kept: the GDScript suites still pass unchanged; new native behaviour has a GDScript test.
12. A build from a **fresh clone** works at the first attempt (`git clone`, `git submodule update --init`, `tools/build_native.sh linux debug`): SCons must see the generated godot-cpp headers as dependencies (keep godot-cpp in `CPPPATH` next to `-isystem`).
13. Float functions: `std::sin(float)` calls `sinf`, while GDScript always computes `sin` in double. Port `sqrt` on the type GDScript really uses (usually `double`), never the overload picked by the argument type; `Vector3::length()` and other Vector methods are the float ones. Transcendental functions come from `EngineMath` only (checklist 14).
14. No libm / `godot::Math` / godot-cpp trigonometric call in `native/src`: `tools/lint_native.sh` clean **and** `tools/check_native_imports.sh` ok on the four libraries (their math imports are only the allow-list); every new `EngineMath` function has a bit-for-bit test that was run **on Windows too** (`WINDOWS_PC=n4 tools/windows_pc.sh suite <ref>`, or `tests`, which exit with the suite's code).
15. Windows DLLs are byte-reproducible (`-Wl,--no-insert-timestamp`): two builds of the same sources give the same SHA-256.
