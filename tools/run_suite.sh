#!/usr/bin/env bash
# Run the full test suite on the commit checked out here (HEAD), on the home PC first, locally if it is out.
#
# Usage:
#   tools/run_suite.sh [--logs DIR] [filter...]
#
# Same filters, summary and exit code as `godot --headless --path . --script res://tests/run_tests.gd`:
# 0 when every check passed, 1 otherwise (a check failed, the import failed, no `TOTAL:` line).
#
# 1. `tools/windows_pc.sh suite HEAD` (WINDOWS_PC defaults to n4 here): its own slot on the PC, in parallel with
#    the other agents, BelowNormal priority; only COMMITTED work is tested there, so commit first.
# 2. Only when the PC does not answer over ssh (exit code 3) or cannot run it (4: commit not sent or prepared,
#    broken slot: infrastructure, not a test result), the local suite on this worktree, behind
#    `flock /tmp/wargame-suite.lock` (one at a time: 7 minutes and a lot of memory), with the working tree as it is.
#    The log goes to <logs>/local-<UTC time>.log.
#
# Environment: WINDOWS_PC (default n4), WIN_SLOTS and WIN_SUITE_LOGS as in tools/windows_pc.sh.
set -euo pipefail

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export WINDOWS_PC="${WINDOWS_PC:-n4}"
LOGS_DIR="${WIN_SUITE_LOGS:-${TMPDIR:-/tmp}/wargame-suite-logs}"
if [[ "${1:-}" == --logs ]]; then
	LOGS_DIR="${2:?--logs needs a folder}"
	shift 2
fi

if [[ -n "$(git -C "$PROJECT_DIR" status --porcelain --untracked-files=no)" ]]; then
	echo "run_suite: warning: uncommitted changes are not sent to $WINDOWS_PC (only HEAD is tested there)" >&2
fi

rc=0
"$PROJECT_DIR/tools/windows_pc.sh" suite --logs "$LOGS_DIR" HEAD "$@" || rc=$?
if (( rc != 3 && rc != 4 )); then
	exit "$rc"
fi

echo "run_suite: $WINDOWS_PC is out (exit $rc), running the suite locally (queued behind /tmp/wargame-suite.lock)"
mkdir -p "$LOGS_DIR"
log="$LOGS_DIR/local-$(date -u +%Y%m%d-%H%M%S).log"
filters=()
if [[ $# -gt 0 ]]; then filters=(-- "$@"); fi
exec 9>/tmp/wargame-suite.lock
flock 9
cd "$PROJECT_DIR"
code=0
# No window, no sound: --headless and the Dummy audio driver. The import first, as the Windows run does.
godot --headless --audio-driver Dummy --path . --import >"$log.import" 2>&1 || code=$?
if (( code != 0 )); then
	echo "run_suite: local import failed (exit $code), see $log.import" >&2
	exit 1
fi
godot --headless --audio-driver Dummy --path . --script res://tests/run_tests.gd "${filters[@]}" 2>&1 | tee "$log" || code=${PIPESTATUS[0]}
# Same rules as the Windows run: no TOTAL line means the suite did not finish, and 0 checks means a filter matched nothing.
if ! grep -q '^TOTAL:' "$log"; then
	echo "run_suite: no TOTAL line (the suite did not finish), see $log" >&2
	exit 1
fi
if grep -q '^TOTAL: 0 passed, 0 failed' "$log"; then
	echo "run_suite: 0 checks ran (does a filter match no suite?)" >&2
	exit 1
fi
if (( code != 0 )) || grep -Eq '^TOTAL: [0-9]+ passed, [1-9][0-9]* failed' "$log"; then
	exit 1
fi
echo "run_suite: local suite done, log in $log"
