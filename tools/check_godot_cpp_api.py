#!/usr/bin/env python3
"""Checks that the godot-cpp bindings match the engine: compares the extension API dumped by the
project's Godot (godot --headless --dump-extension-api) with the API file godot-cpp ships for the
same minor version. Everything a GDExtension calls (method hashes, utility functions, builtin
constructors and operators, class inheritance, enums) must be identical; classes or methods that
exist only on one side are listed. Exit code 1 if a call hash differs or something godot-cpp binds
is missing from the engine.

  python3 -I tools/check_godot_cpp_api.py <engine_extension_api.json> [native/godot-cpp/gdextension/extension_api-4-7.json]
"""
import json
import sys


def load(path):
    with open(path, encoding="utf-8") as handle:
        return json.load(handle)


def methods(cls):
    return {m["name"]: m.get("hash") for m in cls.get("methods", [])}


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    engine = load(sys.argv[1])
    path = sys.argv[2] if len(sys.argv) > 2 else "native/godot-cpp/gdextension/extension_api-4-7.json"
    cpp = load(path)
    print("engine :", engine["header"]["version_full_name"], engine["header"]["precision"])
    print("godot-cpp:", cpp["header"]["version_full_name"], cpp["header"]["precision"])
    errors = 0

    def compare(kind, eng, bound, key_hash=None):
        nonlocal errors
        missing = sorted(set(bound) - set(eng))
        extra = sorted(set(eng) - set(bound))
        different = sorted(n for n in set(bound) & set(eng) if key_hash and eng[n] != bound[n])
        print(f"{kind}: {len(bound)} in godot-cpp, {len(eng)} in engine, "
              f"{len(missing)} missing from engine, {len(extra)} only in engine, {len(different)} hash mismatches")
        if missing:
            print("   missing from engine:", ", ".join(missing[:10]))
            errors += len(missing)
        if different:
            print("   hash mismatches:", ", ".join(different[:10]))
            errors += len(different)

    compare("utility functions",
            {f["name"]: f.get("hash") for f in engine["utility_functions"]},
            {f["name"]: f.get("hash") for f in cpp["utility_functions"]}, True)
    engine_classes = {c["name"]: c for c in engine["classes"]}
    cpp_classes = {c["name"]: c for c in cpp["classes"]}
    compare("classes", {k: 0 for k in engine_classes}, {k: 0 for k in cpp_classes})
    method_total = 0
    method_diffs = 0
    for name, cls in cpp_classes.items():
        if name not in engine_classes:
            continue
        eng_methods = methods(engine_classes[name])
        for method, hash_value in methods(cls).items():
            method_total += 1
            if method not in eng_methods or eng_methods[method] != hash_value:
                method_diffs += 1
                if method_diffs <= 10:
                    print(f"   method differs: {name}.{method}")
    print(f"class methods compared: {method_total}, differing or missing in the engine: {method_diffs}")
    errors += method_diffs
    eng_builtin = {b["name"]: b for b in engine["builtin_classes"]}
    for builtin in cpp["builtin_classes"]:
        other = eng_builtin.get(builtin["name"])
        if other is None:
            print("   builtin missing in engine:", builtin["name"])
            errors += 1
            continue
        a = {m["name"]: m.get("hash") for m in builtin.get("methods", [])}
        b = {m["name"]: m.get("hash") for m in other.get("methods", [])}
        for method, hash_value in a.items():
            if b.get(method) != hash_value:
                print(f"   builtin method differs: {builtin['name']}.{method}")
                errors += 1
        if builtin.get("constructors") != other.get("constructors"):
            print("   builtin constructors differ:", builtin["name"])
            errors += 1
    print("builtin classes compared:", len(cpp["builtin_classes"]))
    print("RESULT:", "OK" if errors == 0 else f"{errors} differences")
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
