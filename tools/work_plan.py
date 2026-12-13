#!/usr/bin/env python3
"""Work plan: reads the lot table of docs/WORK_PLAN.md, checks it and says what can start now.

A lot is ready when its state is "à faire" and every lot it depends on is "fait", whatever phase
they belong to. Ready lots are sorted by priority: the longest chain of work (weighted by size)
that waits on them, so the critical path comes first.

Usage (from the repository root):
    python3 -I tools/work_plan.py                 # checks, ready lots, decisions waited on
    python3 -I tools/work_plan.py --update        # also rewrites the "ready" block of the doc
    python3 -I tools/work_plan.py --png out.png   # draws the dependency graph (Graphviz `dot`)
Exit code 1 when the table is inconsistent (unknown dependency, duplicate id, cycle, bad value).
"""

from __future__ import annotations

import argparse
import pathlib
import re
import shutil
import subprocess
import sys

DOC = pathlib.Path(__file__).resolve().parent.parent / "docs" / "WORK_PLAN.md"
SIZES = {"S": 1, "M": 2, "L": 4, "XL": 8}
PHASE_ORDER = ("0", "1", "1b", "2", "2b", "3", "4", "5", "5b", "6", "7", "8", "8b", "9", "10", "+")
STATES = ("fait", "en cours", "relecture", "à faire", "décision", "reporté")
ROW = re.compile(r"^\|\s*`([a-z0-9-]+)`\s*\|(.*)\|\s*$")
LOOSE_ROW = re.compile(r"^\|\s*`([^`]*)`\s*\|")
READY_START = "<!-- ready:start -->"
READY_END = "<!-- ready:end -->"
COLOURS = {
    "fait": ("#d9d9d9", "#7f7f7f"),
    "en cours": ("#9ecae1", "#08519c"),
    "relecture": ("#c6dbef", "#08519c"),
    "prêt": ("#a1d99b", "#006d2c"),
    "à faire": ("#ffffff", "#404040"),
    "décision": ("#fdd0a2", "#a63603"),
    "reporté": ("#f0f0f0", "#a0a0a0"),
}


class Lot:
    def __init__(self, lot_id: str, cells: list[str], line: int) -> None:
        self.id = lot_id
        self.title, self.phase, deps, self.zone, self.size, self.state = cells
        self.deps = [] if deps in ("", "—", "-") else [d.strip().strip("`") for d in deps.split(",")]
        self.zones = [z.strip() for z in self.zone.split(",") if z.strip()]
        self.line = line


def parse(text: str) -> tuple[list[Lot], list[str]]:
    lots: list[Lot] = []
    errors: list[str] = []
    for number, line in enumerate(text.splitlines(), 1):
        match = ROW.match(line)
        if not match:
            loose = LOOSE_ROW.match(line)
            if loose:
                errors.append(f"line {number}: id {loose.group(1)!r} must be lowercase letters, digits and dashes")
            continue
        cells = [cell.strip() for cell in match.group(2).split("|")]
        if len(cells) != 6:
            errors.append(f"line {number}: {match.group(1)} has {len(cells) + 1} columns, 7 expected")
            continue
        lots.append(Lot(match.group(1), cells, number))
    return lots, errors


def check(lots: list[Lot]) -> list[str]:
    errors: list[str] = []
    by_id: dict[str, Lot] = {}
    for lot in lots:
        if lot.id in by_id:
            errors.append(f"line {lot.line}: duplicate id {lot.id}")
        by_id[lot.id] = lot
        if lot.size not in SIZES:
            errors.append(f"line {lot.line}: {lot.id} size {lot.size!r} not in {list(SIZES)}")
        if lot.state not in STATES:
            errors.append(f"line {lot.line}: {lot.id} state {lot.state!r} not in {list(STATES)}")
    for lot in lots:
        for dep in lot.deps:
            if dep not in by_id:
                errors.append(f"line {lot.line}: {lot.id} depends on unknown lot {dep}")
            elif lot.state == "fait" and by_id[dep].state != "fait":
                errors.append(f"line {lot.line}: {lot.id} is done but its dependency {dep} is not (wrong dependency?)")
    # Cycles: depth-first search with colours.
    colour: dict[str, int] = {}

    def visit(lot_id: str, path: list[str]) -> None:
        colour[lot_id] = 1
        for dep in by_id[lot_id].deps:
            if dep not in by_id:
                continue
            if colour.get(dep) == 1:
                errors.append("cycle: " + " -> ".join(path + [lot_id, dep]))
            elif dep not in colour:
                visit(dep, path + [lot_id])
        colour[lot_id] = 2

    for lot_id in by_id:
        if lot_id not in colour:
            visit(lot_id, [])
    return errors


def display_state(lot: Lot, by_id: dict[str, Lot]) -> str:
    if lot.state == "à faire" and all(by_id[d].state == "fait" for d in lot.deps):
        return "prêt"
    return lot.state


def priorities(lots: list[Lot]) -> dict[str, int]:
    """Longest chain of unfinished work, weighted by size, from each lot to the end of the graph."""
    dependents: dict[str, list[str]] = {lot.id: [] for lot in lots}
    by_id = {lot.id: lot for lot in lots}
    for lot in lots:
        for dep in lot.deps:
            dependents[dep].append(lot.id)
    memo: dict[str, int] = {}

    def chain(lot_id: str) -> int:
        if lot_id not in memo:
            lot = by_id[lot_id]
            own = 0 if lot.state in ("fait", "reporté") else SIZES[lot.size]
            memo[lot_id] = own + max((chain(d) for d in dependents[lot_id]), default=0)
        return memo[lot_id]

    for lot in lots:
        chain(lot.id)
    return memo


def warnings(lots: list[Lot]) -> list[str]:
    """Lots started before their dependencies are done: allowed, but often the sign of a wrong dependency."""
    by_id = {lot.id: lot for lot in lots}
    found: list[str] = []
    for lot in lots:
        if lot.state in ("en cours", "relecture"):
            missing = [d for d in lot.deps if d in by_id and by_id[d].state != "fait"]
            if missing:
                found.append(f"{lot.id} is {lot.state} while {', '.join(missing)} is not done")
    return found


def ready_block(lots: list[Lot]) -> str:
    by_id = {lot.id: lot for lot in lots}
    prio = priorities(lots)
    ready = sorted((lot for lot in lots if display_state(lot, by_id) == "prêt"), key=lambda l: (-prio[l.id], l.id))
    waiting = [lot for lot in lots if lot.state == "décision" and all(by_id[d].state == "fait" for d in lot.deps)]
    running = [lot for lot in lots if lot.state in ("en cours", "relecture")]
    busy = {zone for lot in running for zone in lot.zones if zone != "toi"}
    free = [lot for lot in ready if not busy.intersection(lot.zones)]
    blocked = [lot for lot in ready if busy.intersection(lot.zones)]
    out = [f"**En cours ou en relecture** ({len(running)}) : " + (", ".join(f"`{l.id}` ({l.zone})" for l in running) or "aucun"), ""]
    out.append(f"**Prêts à démarrer, zone libre** ({len(free)}), du plus prioritaire (chemin critique) au moins prioritaire :")
    out.append("")
    out.append("| Lot | Zone | Taille | Priorité |")
    out.append("|---|---|---|---|")
    for lot in free:
        out.append(f"| `{lot.id}` {lot.title} | {lot.zone} | {lot.size} | {prio[lot.id]} |")
    out.append("")
    out.append(f"**Prêts, mais leur zone est occupée** ({len(blocked)}) : " + (", ".join(f"`{l.id}` ({l.zone}, {prio[l.id]})" for l in blocked) or "aucun"))
    out.append("")
    out.append("**Décisions attendues** : " + (", ".join(f"`{l.id}` ({l.title})" for l in waiting) or "aucune"))
    return "\n".join(out)


def dot_source(lots: list[Lot]) -> str:
    by_id = {lot.id: lot for lot in lots}
    lines = [
        "digraph work {",
        '  rankdir=LR; nodesep=0.15; ranksep=0.5; newrank=true;',
        '  node [shape=box, style="rounded,filled", fontname="DejaVu Sans", fontsize=10];',
        '  edge [color="#808080", arrowsize=0.6];',
    ]
    phases: dict[str, list[Lot]] = {}
    for lot in lots:
        phases.setdefault(lot.phase, []).append(lot)
    order = {phase: index for index, phase in enumerate(PHASE_ORDER)}
    legend = " | ".join(f'<font color="{COLOURS[s][1]}">■</font> {s}' for s in COLOURS)
    lines.append(f'  legend [shape=plaintext, style="", label=<<b>Légende</b> : {legend}<br/>Une flèche A → B : B dépend de A>];')
    for phase in sorted(phases, key=lambda name: order.get(name, len(order))):
        members = phases[phase]
        label = "Plus tard" if phase == "+" else f"Phase {phase}"
        lines.append(f'  subgraph "cluster_{phase}" {{ label="{label}"; style="rounded,dashed"; color="#b0b0b0"; fontname="DejaVu Sans";')
        for lot in members:
            state = display_state(lot, by_id)
            fill, border = COLOURS[state]
            title = lot.title if len(lot.title) <= 42 else lot.title[:40].rstrip() + "…"
            title = title.replace('"', "'")
            extra = ', style="rounded,filled,dashed"' if state == "reporté" else ""
            lines.append(f'    "{lot.id}" [label="{title}\\n{lot.id} · {lot.size} · {state}", fillcolor="{fill}", color="{border}"{extra}];')
        lines.append("  }")
    for lot in lots:
        for dep in lot.deps:
            if dep in by_id:
                lines.append(f'  "{dep}" -> "{lot.id}";')
    lines.append("}")
    return "\n".join(lines)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--doc", type=pathlib.Path, default=DOC)
    parser.add_argument("--update", action="store_true", help="rewrite the ready block of the doc")
    parser.add_argument("--png", type=pathlib.Path, help="draw the dependency graph to this PNG")
    parser.add_argument("--dot", type=pathlib.Path, help="write the Graphviz source to this file")
    args = parser.parse_args()

    text = args.doc.read_text(encoding="utf-8")
    lots, errors = parse(text)
    errors += check(lots)
    if errors:
        print("\n".join(errors), file=sys.stderr)
        return 1
    block = ready_block(lots)
    print(f"{len(lots)} lots, table consistent.\n")
    for warning in warnings(lots):
        print(f"warning: {warning}")
    print(block)
    if args.update:
        if READY_START not in text or READY_END not in text:
            print(f"no {READY_START} ... {READY_END} block in {args.doc}", file=sys.stderr)
            return 1
        head, rest = text.split(READY_START, 1)
        _, tail = rest.split(READY_END, 1)
        args.doc.write_text(f"{head}{READY_START}\n{block}\n{READY_END}{tail}", encoding="utf-8")
    source = dot_source(lots)
    if args.dot:
        args.dot.write_text(source, encoding="utf-8")
    if args.png:
        if shutil.which("dot") is None:
            print("Graphviz `dot` not found", file=sys.stderr)
            return 1
        subprocess.run(["dot", "-Tpng", "-Gdpi=110", "-o", str(args.png)], input=source.encode(), check=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
