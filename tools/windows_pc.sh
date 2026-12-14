#!/usr/bin/env bash
# Run project checks on the Windows PC of the local network (see docs/TECH.md §3).
#
# Usage:
#   tools/windows_pc.sh sync [ref=HEAD]     send <ref> (any local branch or commit) and check it out there (detached)
#   tools/windows_pc.sh tests [filter...]   headless import, then the test suite (only the suites whose file name
#                                           contains a filter word, as run_tests.gd does); prints the summary
#   tools/windows_pc.sh bench [presets...]  GPU map bench (default: low high), see the notes for where it runs
#   tools/windows_pc.sh capture <res://scene.tscn> <out_dir> [frames=60] [fps=30] [godot args...]
#                                           render frames there with the GPU (Movie Maker, fixed timestep)
#                                           and copy them to <out_dir>/frameNNNNNNNN.png here
#   tools/windows_pc.sh suite [--logs DIR] <ref> [filter...]
#                                           the full suite on <ref> (any commit, pushed or not) in its own slot,
#                                           several at once (see below); same summary and exit code as `tests`
#   tools/windows_pc.sh ps <script.ps1>     run a PowerShell script there and print its output
#   tools/windows_pc.sh awake [minutes=30]  keep the PC awake for that long (renews the lease)
#   tools/windows_pc.sh release             end the lease now: the PC may sleep again
#   tools/windows_pc.sh status              lease, keeper process, power requests, sleep timeout, busy slots
#
# Exit codes: `tests` exits with the suite's own code (1 if a check failed or the import failed), `bench`
# with 1 if a Godot run of it failed, `capture` with 1 if Godot failed or wrote no frame, `ps` with the
# script's own code. A failure of ssh itself (PC unreachable) comes back as ssh's code (255), except for
# `suite`, which gives 3 (see below) so that a caller can fall back to a local run (tools/run_suite.sh).
# `suite` exits 0 when every check passed; 1 when a check failed, the import failed, no `TOTAL:` line was
# written or 0 checks ran; 2 on a usage error; 3 when the PC does not answer over ssh (before or during the
# run: nothing is known about the result then); 4 when the PC answers but the run could not start
# (commit not sent or not prepared, fetch down, broken worktree, library still an LFS pointer): not a test result.
#
# Environment: WINDOWS_PC (ssh host, default pc197), WIN_REPO (default D:\wargame),
# WIN_GODOT (default D:\tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe), WIN_SLOTS (number of
# slots, default 4), WIN_SUITE_LOGS (default folder of the suite logs here, else /tmp/wargame-suite-logs),
# WIN_SSH_TIMEOUT (ssh connection timeout in seconds, default 15).
#
# Suite slots (`suite`): D:\wargame-slots\s1 .. sN are git worktrees of D:\wargame (shared objects), each with
# its own .godot (the import is incremental after the first one) and its own log folder D:\wargame-logs\sN.
# `suite` takes the first slot whose local lock (/tmp/wargame-windows-slot-N.lock, flock -n) is free, or waits
# for one. The short part that writes into D:\wargame (git fetch, bundle, LFS objects) runs under
# /tmp/wargame-windows-main.lock. The commit is checked out detached in the slot, then `git lfs pull`
# (objects of unpushed commits travel from here), an import, and the suite run with the Godot processes at
# BelowNormal priority (the developer may be using the PC). HEAD is compared with the requested commit
# before the run. Logs (import.log, tests.log, summary.txt) are copied to <logs>/<UTC time>-sN-<commit>/.
# Fallback when the PC is out: tools/run_suite.sh runs `suite`, then the local suite under flock on exit 3 or 4.
#
# Notes:
# - Processes started over SSH run in Windows session 0: no desktop anyone can see, yet Vulkan still
#   reaches the GPU (checked on n4, RTX 4070 SUPER, 2026-12-13; D3D12 fails to build its swap chain
#   there, so Vulkan is forced). `capture` always runs there, and so does `bench` on the hosts where
#   the developer works (below): nothing ever shows on their screen. On the other hosts (pc197) the
#   bench still goes through a scheduled task (schtasks /IT) in the logged-on session, where a Godot
#   window shows while it runs.
# - Audio always goes to the Dummy driver.
# - Only one user of the Windows PC at a time: a lock file guards sync, tests, bench and capture. `suite` does
#   not take it (it is the way to share the PC): it only writes into the main clone's git objects, under its
#   own short lock, and into its slot.
# - The PC must not fall asleep in the middle of our work, and must sleep normally otherwise:
#   * every remote PowerShell holds a "system required" power request while it runs;
#   * every command also renews a lease (30 min by default, `awake` for more) kept by a small
#     hidden process on the PC, which drops the request when the lease runs out or on `release`;
#     `suite` renews it every 10 minutes for as long as it runs.
#   Anything run with plain `ssh` should start with `tools/windows_pc.sh awake`.
# - A window in the logged-on session is only allowed on the hosts listed in WIN_VISIBLE_HOSTS
#   (default: pc197 and its address, lent for that). Every other host, n4 under any name or address,
#   runs the bench in session 0: no window, and bench numbers there are indicative only since the
#   developer may be using the GPU.
# - Extra Godot arguments (capture, WIN_BENCH_ARGS) are passed one by one, quoted, so PowerShell does
#   not split `--only 0,2` into two arguments.
set -euo pipefail

HOST="${WINDOWS_PC:-pc197}"
# Connection timeout so that an unreachable PC is reported in seconds, not after the TCP timeout.
SSH_TIMEOUT="${WIN_SSH_TIMEOUT:-15}"
SCP_OPTS=(-o BatchMode=yes -o "ConnectTimeout=$SSH_TIMEOUT")
REPO="${WIN_REPO:-D:\\wargame}"
GODOT="${WIN_GODOT:-D:\\tools\\godot-4.7.2\\Godot_v4.7.2-stable_win64_console.exe}"
LOGS='D:\wargame-logs'
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCK=/tmp/wargame-windows-pc.lock
AWAKE_DIR='D:\wargame-tools'
VISIBLE_HOSTS="${WIN_VISIBLE_HOSTS:-pc197 192.168.1.197}"
LEASE_LOCK=/tmp/wargame-windows-lease.lock
# Longest lease `awake` may take: a forgotten `release` must not keep the PC up for days.
MAX_AWAKE_MINUTES=720
# Bench scene and extra user arguments, e.g. WIN_BENCH_SCENE=res://tests/bench/battle_01_fight_bench.tscn WIN_BENCH_ARGS="--lods".
BENCH_SCENE="${WIN_BENCH_SCENE:-res://tests/bench/battle_01_bench.tscn}"
BENCH_ARGS="${WIN_BENCH_ARGS:-}"

ps_quote_args() {  # each argument single-quoted for a PowerShell command line
	local a out=""
	for a in "$@"; do
		# PowerShell also reads U+2018 to U+201B as single quotes: double them too.
		a=${a//\'/\'\'}
		a=${a//‘/‘‘}; a=${a//’/’’}; a=${a//‚/‚‚}; a=${a//‛/‛‛}
		out+=" '$a'"
	done
	printf '%s' "$out"
}

# Preamble of every remote PowerShell: no progress noise, and a "system required" power request held
# for the life of the process (ES_CONTINUOUS | ES_SYSTEM_REQUIRED), so the PC cannot sleep mid-command.
PS_PREAMBLE=$(cat <<'PS'
$ProgressPreference = 'SilentlyContinue'
Add-Type -Namespace WargameAwake -Name Native -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags);'
[void][WargameAwake.Native]::SetThreadExecutionState([uint32]2147483649)
PS
)

run_ps() {  # run PowerShell text from stdin on the Windows PC
	local enc
	# Progress records would come back as CLIXML noise on stderr.
	enc=$( { echo "$PS_PREAMBLE"; cat; } | iconv -f UTF-8 -t UTF-16LE | base64 -w0)
	# cmd.exe, the SSH shell on Windows, refuses command lines over 8191 characters.
	if (( ${#enc} > 8000 )); then
		echo "windows_pc.sh: PowerShell command too long for cmd.exe (${#enc} characters encoded); shorten it" >&2
		return 1
	fi
	# stdbuf -oL: lines reach a log file as the PC prints them (tr would hold them back in blocks).
	ssh "${SCP_OPTS[@]}" -o ServerAliveInterval=30 "$HOST" \
		"powershell -NoProfile -NonInteractive -EncodedCommand $enc" | stdbuf -oL tr -d '\r'
}

# The keeper: holds the power request while the lease file names a time still to come, and exits
# when the lease runs out or is deleted. An expired, missing or unreadable lease is read twice more,
# 2 s apart, before it leaves, so a renewal written meanwhile is not missed.
# Its text travels inside every keep_awake command, and cmd.exe caps a command line at 8191
# characters (about 2.7 encoded characters per character of PowerShell): keep comments out of it.
KEEPER_PS=$(cat <<'PS'
# wargame keep-awake keeper (tools/windows_pc.sh): holds a power request until keepawake.lease expires.
$lease = 'D:\wargame-tools\keepawake.lease'
Add-Type -Namespace WargameAwake -Name Native -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags);'
[void][WargameAwake.Native]::SetThreadExecutionState([uint32]2147483649)
try {
  $misses = 0
  while ($misses -lt 3) {
    $until = $null
    try { $until = [DateTime]::Parse((Get-Content -Raw $lease -ErrorAction Stop).Trim(), $null, 'RoundtripKind') } catch {}
    if ($until -and [DateTime]::UtcNow -lt $until) { $misses = 0; Start-Sleep -Seconds 20; continue }
    $misses += 1
    Start-Sleep -Seconds 2
  }
} finally {
  [void][WargameAwake.Native]::SetThreadExecutionState([uint32]2147483648)
}
PS
)

keep_awake() {  # renew the lease for $1 minutes (never shortens a longer one) and start the keeper if needed
	local minutes="${1:-30}"
	[[ "$minutes" =~ ^[0-9]+$ ]] || { echo "minutes must be a number" >&2; return 1; }
	if (( minutes > MAX_AWAKE_MINUTES )); then
		echo "awake: capped at $MAX_AWAKE_MINUTES minutes" >&2
		minutes=$MAX_AWAKE_MINUTES
	fi
	# One lease writer at a time on this side (awake, ps and the locked commands may run together).
	exec 8>"$LEASE_LOCK"
	flock 8
	# On the PC: write the keeper if it changed; renew the lease (written aside then moved, so the
	# keeper never reads half a file); start a keeper if none runs, or if the old lease was already
	# over, since a keeper seen then may be on its way out (two keepers at once are harmless). The
	# keeper is created through WMI so it outlives the SSH session, in session 0 (no window).
	{
		echo "\$minutes = $minutes"
		echo "\$dir = '$AWAKE_DIR'"
		echo "\$keeper = @'"
		echo "$KEEPER_PS"
		echo "'@"
		cat <<'PS'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$path = Join-Path $dir 'keepawake.ps1'
$lease = Join-Path $dir 'keepawake.lease'
if (-not (Test-Path $path) -or (Get-Content -Raw $path) -ne $keeper) { Set-Content -Path $path -Value $keeper -Encoding UTF8 -NoNewline }
$now = [DateTime]::UtcNow
$until = $now.AddMinutes($minutes)
$valid = $false
try { $old = [DateTime]::Parse((Get-Content -Raw $lease -ErrorAction Stop).Trim(), $null, 'RoundtripKind'); $valid = $old -gt $now; if ($old -gt $until) { $until = $old } } catch {}
Set-Content -Path "$lease.tmp" -Value $until.ToString('o') -NoNewline
Move-Item -Force "$lease.tmp" $lease
$running = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*keepawake.ps1*' }
if (-not $running -or -not $valid) {
  $cmd = 'powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $path + '"'
  Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $cmd } | Out-Null
}
"awake until " + $until.ToLocalTime().ToString('HH:mm')
PS
	} | run_ps
	flock -u 8
}

cmd_release() {
	run_ps <<PS
Remove-Item '$AWAKE_DIR\\keepawake.lease' -ErrorAction SilentlyContinue
"lease released: the keeper stops within 20 s, then the PC follows its own sleep settings"
PS
}

cmd_status() {
	run_ps <<PS
\$lease = '$AWAKE_DIR\\keepawake.lease'
if (Test-Path \$lease) { "lease until: " + ([DateTime]::Parse((Get-Content -Raw \$lease).Trim(), \$null, 'RoundtripKind')).ToLocalTime().ToString('yyyy-MM-dd HH:mm') } else { "lease: none" }
"keeper running: " + [bool](Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { \$_.CommandLine -like '*keepawake.ps1*' })
"sleep after (AC, s): " + [Convert]::ToInt32(((powercfg /query SCHEME_CURRENT SUB_SLEEP STANDBYIDLE | Select-String '0x[0-9a-fA-F]+' | Select-Object -Last 2 | Select-Object -First 1).Matches[0].Value), 16)
"system power requests:"
powercfg /requests | Out-String -Stream | Select-String -Pattern '^SYST' -Context 0,3 | ForEach-Object { \$_.Context.PostContext } | Where-Object { \$_ -match 'PROCESS|SERVICE' }
PS
}

cmd_status_slots() {  # what runs in the slots on the PC: last commit of each slot, Godot processes with their priority
	run_ps <<PS
\$root = '$SLOTS_ROOT'
if (Test-Path \$root) {
  "slot worktrees on the PC:"
  Get-ChildItem \$root -Directory | ForEach-Object { "  " + \$_.Name + ": " + (git -C \$_.FullName log --oneline -1) }
}
\$procs = @(Get-CimInstance Win32_Process -Filter "Name like 'Godot%'" | Where-Object { \$_.CommandLine -like '*wargame-slots*' })
"Godot processes in slots: " + \$procs.Count
foreach (\$p in \$procs) {
  \$gp = Get-Process -Id \$p.ProcessId -ErrorAction SilentlyContinue
  if (\$gp) { "  pid " + \$p.ProcessId + " " + \$gp.PriorityClass + ", cpu " + [math]::Round(\$gp.CPU) + " s, " + (\$p.CommandLine -replace '^.*--path ', '--path ') }
}
PS
}

allows_visible_window() {  # a window in the logged-on session is allowed on HOST (WIN_VISIBLE_HOSTS)
	local h
	for h in $VISIBLE_HOSTS; do
		[[ "${HOST,,}" == "${h,,}" ]] && return 0
	done
	return 1
}

cmd_sync() {
	local ref="${1:-HEAD}" sha bundle fetch_bundle=""
	sha=$(git -C "$PROJECT_DIR" rev-parse --verify "$ref^{commit}")
	git -C "$PROJECT_DIR" fetch -q origin
	# The Windows clone tracks GitHub: only commits missing there travel, as a git bundle.
	local -a known=()
	mapfile -t known < <(git -C "$PROJECT_DIR" for-each-ref --format='%(refname)' refs/remotes/origin)
	if [[ -n "$(git -C "$PROJECT_DIR" rev-list -n1 "$sha" --not "${known[@]}")" ]]; then
		bundle=$(mktemp --suffix=.bundle)
		git -C "$PROJECT_DIR" update-ref refs/tmp/windows-sync "$sha"
		git -C "$PROJECT_DIR" bundle create -q "$bundle" refs/tmp/windows-sync --not "${known[@]}"
		git -C "$PROJECT_DIR" update-ref -d refs/tmp/windows-sync
		run_ps <<<"New-Item -ItemType Directory -Force -Path '$LOGS' | Out-Null"
		scp -q "${SCP_OPTS[@]}" "$bundle" "$HOST:/${LOGS//\\//}/sync.bundle"
		rm -f "$bundle"
		fetch_bundle="git fetch -q '$LOGS\\sync.bundle' refs/tmp/windows-sync"
	fi
	run_ps <<EOF
Set-Location '$REPO'
git fetch -q origin
$fetch_bundle
# Skip the LFS smudge on checkout: objects of unpushed commits are not on GitHub and would abort it.
\$env:GIT_LFS_SKIP_SMUDGE = '1'
git checkout -q -f --detach '$sha'
Remove-Item Env:GIT_LFS_SKIP_SMUDGE
\$head = (git rev-parse HEAD)
if (\$head -ne '$sha') { "sync failed: the PC is at " + \$head + ", not at $sha (fetch or checkout failed)"; exit 1 }
cmd /c "git lfs pull >nul 2>&1"
"synced: " + (git log --oneline -1)
"lfs missing: " + (git lfs ls-files | Where-Object { \$_ -match ' - ' } | Measure-Object).Count
EOF
	# Push LFS objects GitHub does not have (unpushed delegate branches) straight into the Windows store.
	local missing
	missing=$(run_ps <<<"Set-Location '$REPO'; git lfs ls-files -l | Where-Object { \$_ -match ' - ' } | ForEach-Object { \$_.Split(' ')[0] }")
	if [[ -n "$missing" ]]; then
		# One tar for all missing objects: one scp instead of one per file.
		local oid tarball n=0 lfs_store
		local -a rel=()
		# In a git worktree `.git` is a file: the LFS objects live in the common git directory.
		lfs_store="$(cd "$PROJECT_DIR" && realpath "$(git rev-parse --git-common-dir)")/lfs/objects"
		for oid in $missing; do
			if [[ -f "$lfs_store/${oid:0:2}/${oid:2:2}/$oid" ]]; then
				rel+=("${oid:0:2}/${oid:2:2}/$oid")
				n=$((n + 1))
			else
				echo "LFS object $oid missing locally" >&2
			fi
		done
		if [[ $n -gt 0 ]]; then
			tarball=$(mktemp --suffix=.tar)
			tar -cf "$tarball" -C "$lfs_store" "${rel[@]}"
			scp -q "${SCP_OPTS[@]}" "$tarball" "$HOST:/${LOGS//\\//}/lfs.tar"
			rm -f "$tarball"
		fi
		run_ps <<PS
Set-Location '$REPO'
New-Item -ItemType Directory -Force -Path '.git\lfs\objects' | Out-Null
if ($n -gt 0) { tar -xf '$LOGS\lfs.tar' -C '.git\lfs\objects' }
cmd /c "git lfs checkout >nul 2>&1"
"lfs copied: $n, still missing: " + (git lfs ls-files | Where-Object { \$_ -match ' - ' } | Measure-Object).Count
PS
	fi
}

cmd_tests() {
	local filters=""
	if [[ $# -gt 0 ]]; then filters=" '--'$(ps_quote_args "$@")"; fi
	run_ps <<EOF
\$ProgressPreference = 'SilentlyContinue'
New-Item -ItemType Directory -Force -Path '$LOGS' | Out-Null
Set-Location '$REPO'
"commit: " + (git log --oneline -1)
\$t0 = Get-Date
if (-not (Test-Path '$GODOT')) { "tests: Godot not found: $GODOT"; exit 1 }
Remove-Item '$LOGS\tests.log' -ErrorAction SilentlyContinue
& '$GODOT' --headless --path '$REPO' --import *> '$LOGS\import.log'
\$import_code = \$LASTEXITCODE
"import: exit " + \$import_code + ", " + [math]::Round(((Get-Date)-\$t0).TotalSeconds) + " s, errors: " + (Select-String -Path '$LOGS\import.log' -Pattern '^ERROR|SCRIPT ERROR' | Measure-Object).Count
\$t0 = Get-Date
& '$GODOT' --headless --path '$REPO' --script res://tests/run_tests.gd$filters *> '$LOGS\tests.log'
\$tests_code = \$LASTEXITCODE
"tests: exit " + \$tests_code + ", " + [math]::Round(((Get-Date)-\$t0).TotalSeconds) + " s"
# Case-sensitive: "0 failed" on every suite line must not count as a failure line (the 30 lines ended before TOTAL).
Select-String -CaseSensitive -Path '$LOGS\tests.log' -Pattern 'TOTAL:|FAIL|SCRIPT ERROR|, [1-9][0-9]* failed' | Select-Object -First 30 | ForEach-Object { \$_.Line }
# This command's exit code is the suite's: powershell -EncodedCommand ends with 0 whatever Godot returned.
# exit N is cut to its low byte by ssh: only 0 and 1 are used. A run that left no TOTAL line (Godot did not start, or died) fails too.
if (\$import_code -ne 0) { "tests: import failed"; exit 1 }
if (-not (Select-String -CaseSensitive -Path '$LOGS\tests.log' -Pattern '^TOTAL:' -Quiet)) { "tests: no TOTAL line in tests.log (the suite did not finish)"; exit 1 }
if (\$tests_code -ne 0) { exit 1 }
exit 0
EOF
}

cmd_bench() {
	local presets=("$@")
	[[ ${#presets[@]} -gt 0 ]] || presets=(low high)
	local list="${presets[*]}"
	local args
	# shellcheck disable=SC2086 # WIN_BENCH_ARGS is a space-separated list of arguments
	args=$(ps_quote_args $BENCH_ARGS)
	if ! allows_visible_window; then
		# Session 0: no window anywhere, and the command simply waits for the bench.
		run_ps <<EOF
\$failed = 0
foreach (\$p in '$list'.Split(' ')) {
  & '$GODOT' --path '$REPO' --audio-driver Dummy --rendering-driver vulkan --resolution 320x180 --disable-vsync --quit-after 100000 $BENCH_SCENE -- --graphics \$p$args *> "$LOGS\bench_\$p.log"
  \$code = \$LASTEXITCODE
  if (\$code -ne 0) { \$failed = 1 }
  "== \$p (session 0; the developer may be using this PC: indicative numbers), exit " + \$code
  Select-String -Path "$LOGS\bench_\$p.log" -Pattern 'Using Device|BENCH|^ERROR' | ForEach-Object { \$_.Line }
}
exit \$failed
EOF
		return
	fi
	run_ps <<EOF
\$ProgressPreference = 'SilentlyContinue'
\$lines = @('@echo off', 'set rc=0')
foreach (\$p in '$list'.Split(' ')) {
  \$lines += '"$GODOT" --path $REPO --audio-driver Dummy --resolution 320x180 --disable-vsync --quit-after 100000 $BENCH_SCENE -- --graphics ' + \$p + ' $BENCH_ARGS > $LOGS\bench_' + \$p + '.log 2>&1'
  \$lines += 'if not %errorlevel%==0 set rc=1'
}
\$lines += '>$LOGS\bench_done.txt echo %rc%'
Set-Content -Path '$LOGS\bench.cmd' -Value \$lines -Encoding ascii
Remove-Item '$LOGS\bench_done.txt' -ErrorAction SilentlyContinue
schtasks /Create /TN WargameBench /TR '$LOGS\bench.cmd' /SC ONCE /ST 23:59 /IT /F | Out-Null
schtasks /Run /TN WargameBench | Out-Null
"bench started"
EOF
	until run_ps <<<"Test-Path '$LOGS\bench_done.txt'" | grep -q True; do sleep 15; done
	for p in "${presets[@]}"; do
		echo "== $p"
		run_ps <<<"Select-String -Path '$LOGS\bench_$p.log' -Pattern 'BENCH|^ERROR' | ForEach-Object { \$_.Line }"
	done
	# bench.cmd wrote 0 if every run returned 0, else 1.
	[[ "$(run_ps <<<"(Get-Content '$LOGS\bench_done.txt').Trim()")" == 0 ]]
}

cmd_capture() {
	local scene="${1:?usage: capture <res://scene.tscn> <out_dir> [frames] [fps] [godot args...]}"
	local out="${2:?usage: capture <res://scene.tscn> <out_dir> [frames] [fps] [godot args...]}"
	local frames="${3:-60}" fps="${4:-30}"
	[[ "$frames" =~ ^[0-9]+$ && "$fps" =~ ^[0-9]+$ ]] || {
		echo "capture: frames and fps must be numbers (give both before any Godot argument)" >&2
		return 1
	}
	shift $(( $# < 4 ? $# : 4 ))
	local extra
	extra=$(ps_quote_args "$@")
	mkdir -p "$out"
	# Frames of an earlier, longer capture would be counted and filmed with these.
	find "$out" -maxdepth 1 -name 'frame*.png' -delete
	local rc=0
	run_ps <<EOF || rc=$?
\$dir = '$LOGS\capture'
Remove-Item -Recurse -Force \$dir, '$LOGS\capture.tar' -ErrorAction SilentlyContinue
New-Item -ItemType Directory -Force \$dir | Out-Null
& '$GODOT' --path '$REPO' --audio-driver Dummy --rendering-driver vulkan --write-movie "\$dir\frame.png" --fixed-fps $fps --quit-after $frames '$scene'$extra *> '$LOGS\capture.log'
\$code = \$LASTEXITCODE
\$count = (Get-ChildItem \$dir -Filter 'frame*.png' | Measure-Object).Count
"capture: exit " + \$code + ", " + \$count + " frames"
Select-String -Path '$LOGS\capture.log' -Pattern 'Using Device|SCRIPT ERROR|^ERROR' | Select-Object -First 20 | ForEach-Object { \$_.Line }
if (\$count -gt 0) {
  Set-Location \$dir
  tar.exe -cf '$LOGS\capture.tar' frame*.png
}
# Failed when Godot returned an error or wrote nothing.
if (\$code -ne 0 -or \$count -eq 0) { exit 1 }
EOF
	# Frames are brought back even when Godot failed, to look at what it did write.
	if run_ps <<<"Test-Path '$LOGS\capture.tar'" | grep -q True; then
		scp -q "${SCP_OPTS[@]}" "$HOST:/${LOGS//\\//}/capture.tar" "$out/capture.tar"
		tar -xf "$out/capture.tar" -C "$out"
		rm -f "$out/capture.tar"
	fi
	echo "$(find "$out" -maxdepth 1 -name 'frame*.png' | wc -l) frames in $out"
	return "$rc"
}

# ---- suite: the full test suite in its own slot, several at once (see the header) ----

SLOTS="${WIN_SLOTS:-4}"
SLOTS_ROOT='D:\wargame-slots'
SLOT_LOCK_PREFIX=/tmp/wargame-windows-slot-
MAIN_LOCK=/tmp/wargame-windows-main.lock
SUITE_HELPER="$PROJECT_DIR/tools/windows_suite_slot.ps1"
EXIT_UNREACHABLE=3
EXIT_INFRA=4

slot_info_file() { printf '%s%s.info' "$SLOT_LOCK_PREFIX" "$1"; }

slot_info() {  # slot_info <phase>: what `status` shows about the slot this run holds
	printf 'sha=%s\nref=%s\npid=%s\nsince=%s\nphase=%s\nworktree=%s\n' \
		"$SUITE_SHA" "$SUITE_REF" "$$" "$SUITE_SINCE" "$1" "$PROJECT_DIR" >"$(slot_info_file "$SLOT")"
}

slots_status() {  # one line per slot: free, or busy with commit and start time (from the local lock and info file)
	local i fd info
	echo "suite slots on $HOST (local locks, WIN_SLOTS=$SLOTS):"
	for ((i = 1; i <= SLOTS; i++)); do
		exec {fd}>"$SLOT_LOCK_PREFIX$i.lock"
		if flock -n "$fd"; then
			echo "  s$i: free"
		else
			info=$(slot_info_file "$i")
			if [[ -r "$info" ]]; then
				local sha ref since phase
				sha=$(sed -n 's/^sha=//p' "$info"); ref=$(sed -n 's/^ref=//p' "$info")
				since=$(sed -n 's/^since=//p' "$info"); phase=$(sed -n 's/^phase=//p' "$info")
				echo "  s$i: busy, commit ${sha:0:7} (${ref}), since $(date -d "@$since" +%H:%M:%S) ($(( ($(date +%s) - since) / 60 )) min), $phase"
			else
				echo "  s$i: busy (no details)"
			fi
		fi
		exec {fd}>&-
	done
}

suite_unreachable() {
	echo "suite: $HOST does not answer over ssh: nothing was run there (exit $EXIT_UNREACHABLE; tools/run_suite.sh falls back to the local suite)" >&2
	exit "$EXIT_UNREACHABLE"
}

suite_ssh_rc() {  # suite_ssh_rc <status>: an ssh failure (255) means the PC is gone, whatever the phase
	if (( $1 == 255 )); then suite_unreachable; fi
}

slot_ps() {  # slot_ps <phase> [helper parameters...]: run one phase of the helper script on the PC for this slot
	local phase="$1"; shift
	run_ps <<EOF
& ([scriptblock]::Create((Get-Content -Raw '$REMOTE_HELPER'))) -Phase '$phase' -Slot $SLOT -Sha '$SUITE_SHA' -Godot '$GODOT' -Repo '$REPO' -SlotsRoot '$SLOTS_ROOT' -LogsRoot '$LOGS' $*
EOF
}

suite_cleanup() {
	local rc=$?
	trap - EXIT INT TERM
	# Every step below is best effort: under `set -e` a failing kill must not cut the cleanup short or change the code.
	set +e
	[[ -n "${SUITE_LEASE_PID:-}" ]] && kill "$SUITE_LEASE_PID" 2>/dev/null
	# A run cut short here (Ctrl-C, kill) must not leave Godot running on the PC: stop the ones of this slot.
	if [[ "${SUITE_REMOTE_RUNNING:-0}" == 1 ]]; then
		echo "suite: interrupted, stopping the Godot processes of slot s$SLOT on $HOST" >&2
		slot_ps kill >/dev/null 2>&1 || true
		# The background run (its own process group, leader pid = group id) ends with the Godot it was waiting for.
		[[ -n "${SUITE_RUN_PID:-}" ]] && kill -TERM -- "-$(ps -o pgid= -p "$SUITE_RUN_PID" 2>/dev/null | tr -d ' ')" 2>/dev/null
	fi
	[[ -n "${SUITE_BUNDLE_REF:-}" ]] && git -C "$PROJECT_DIR" update-ref -d "$SUITE_BUNDLE_REF" 2>/dev/null
	[[ -n "${SUITE_TMP:-}" ]] && rm -rf "$SUITE_TMP"
	[[ -n "${SLOT:-}" ]] && rm -f "$(slot_info_file "$SLOT")"
	exit "$rc"
}

suite_acquire_slot() {  # take the first free slot (fd 7 holds its lock until this process ends), else wait
	local i announced=0 t_wait=$SECONDS
	while true; do
		for ((i = 1; i <= SLOTS; i++)); do
			exec 7>"$SLOT_LOCK_PREFIX$i.lock"
			if flock -n 7; then
				SLOT=$i
				SUITE_WAITED=$((SECONDS - t_wait))
				return 0
			fi
			exec 7>&-
		done
		if (( announced == 0 || SECONDS - announced >= 300 )); then
			echo "suite: all $SLOTS slots are busy, waiting for the first one to free up"
			slots_status
			announced=$SECONDS
		fi
		sleep 3
	done
}

cmd_suite() {
	local logs_dir="${WIN_SUITE_LOGS:-${TMPDIR:-/tmp}/wargame-suite-logs}"
	while [[ "${1:-}" == -* ]]; do
		case "$1" in
			--logs) logs_dir="${2:?--logs needs a folder}"; shift 2 ;;
			--) shift; break ;;
			*) echo "suite: unknown option $1 (usage: suite [--logs DIR] <ref> [filter...])" >&2; return 2 ;;
		esac
	done
	[[ $# -ge 1 ]] || { echo "usage: suite [--logs DIR] <ref> [filter...]" >&2; return 2; }
	[[ "$SLOTS" =~ ^[1-9][0-9]*$ ]] || { echo "suite: WIN_SLOTS must be a positive number" >&2; return 2; }
	SUITE_REF="$1"; shift
	# Filter words are file-name parts; keeping to these characters means no quoting layer can alter them.
	local f
	for f in "$@"; do
		[[ "$f" =~ ^[A-Za-z0-9_.,+-]+$ ]] || { echo "suite: filter '$f' has characters outside A-Za-z0-9_.,+-" >&2; return 2; }
	done
	SUITE_SHA=$(git -C "$PROJECT_DIR" rev-parse --verify "$SUITE_REF^{commit}") || { echo "suite: unknown ref $SUITE_REF" >&2; return 2; }
	SUITE_SINCE=$(date +%s)
	SLOT="" SUITE_TMP=$(mktemp -d) SUITE_BUNDLE_REF="" SUITE_REMOTE_RUNNING=0 SUITE_LEASE_PID="" SUITE_RUN_PID=""
	trap suite_cleanup EXIT
	trap 'exit 130' INT
	trap 'exit 143' TERM

	local err
	if ! err=$(ssh "${SCP_OPTS[@]}" "$HOST" 'exit 0' 2>&1); then
		echo "suite: ssh $HOST: $err" >&2
		suite_unreachable
	fi
	suite_acquire_slot
	slot_info prepare
	echo "suite: slot s$SLOT on $HOST, commit ${SUITE_SHA:0:7} ($SUITE_REF), waited ${SUITE_WAITED} s"

	# Awake lease: renewed here now and every 10 minutes while this run lives (the 30 min lease would
	# otherwise end in the middle of a long run on a busy PC). The loop leaves with its parent.
	local rc=0
	keep_awake 30 >/dev/null || rc=$?
	suite_ssh_rc "$rc"
	local parent=$$
	( exec 6>&- 7>&-
	  while kill -0 "$parent" 2>/dev/null; do
		  for _ in $(seq 10); do sleep 60; kill -0 "$parent" 2>/dev/null || exit 0; done
		  keep_awake 30 >/dev/null 2>&1 || true
	  done ) </dev/null >/dev/null 2>&1 &
	SUITE_LEASE_PID=$!

	# The helper script travels once per version (its name carries a hash): no overwrite while another run reads it.
	local hash out
	hash=$(sha256sum "$SUITE_HELPER" | cut -c1-12)
	REMOTE_HELPER="$AWAKE_DIR\\suite_slot_$hash.ps1"
	rc=0
	out=$(run_ps <<EOF
New-Item -ItemType Directory -Force -Path '$AWAKE_DIR', '$LOGS\\s$SLOT' | Out-Null
Get-ChildItem '$AWAKE_DIR' -Filter 'suite_slot_*.ps1' | Where-Object { \$_.Name -ne 'suite_slot_$hash.ps1' -and \$_.LastWriteTime -lt (Get-Date).AddDays(-7) } | Remove-Item -ErrorAction SilentlyContinue
Test-Path '$REMOTE_HELPER'
EOF
	) || rc=$?
	suite_ssh_rc "$rc"
	if [[ "$out" != *True* ]]; then
		scp -q "${SCP_OPTS[@]}" "$SUITE_HELPER" "$HOST:/${AWAKE_DIR//\\//}/suite_slot_$hash.ps1.$$.tmp" || suite_unreachable
		rc=0
		run_ps <<<"Move-Item -Force '$AWAKE_DIR\\suite_slot_$hash.ps1.$$.tmp' '$REMOTE_HELPER'" >/dev/null || rc=$?
		suite_ssh_rc "$rc"
		if (( rc != 0 )); then echo "suite: could not install the helper script on $HOST" >&2; return "$EXIT_INFRA"; fi
	fi

	# Send the commit. Local fetch, bundle and the writes into the main clone of the PC run under the main lock.
	exec 6>"$MAIN_LOCK"
	flock 6
	slot_info send
	local t_send=$SECONDS bundle_args=""
	git -C "$PROJECT_DIR" fetch -q origin || echo "suite: warning: git fetch origin failed here, sending a larger bundle" >&2
	local -a known=()
	mapfile -t known < <(git -C "$PROJECT_DIR" for-each-ref --format='%(refname)' refs/remotes/origin)
	if [[ -n "$(git -C "$PROJECT_DIR" rev-list -n1 "$SUITE_SHA" --not "${known[@]}")" ]]; then
		SUITE_BUNDLE_REF="refs/tmp/windows-suite-$$"
		git -C "$PROJECT_DIR" update-ref "$SUITE_BUNDLE_REF" "$SUITE_SHA" || return "$EXIT_INFRA"
		git -C "$PROJECT_DIR" bundle create -q "$SUITE_TMP/commit.bundle" "$SUITE_BUNDLE_REF" --not "${known[@]}" || return "$EXIT_INFRA"
		scp -q "${SCP_OPTS[@]}" "$SUITE_TMP/commit.bundle" "$HOST:/${LOGS//\\//}/s$SLOT/sync.bundle" || suite_unreachable
		bundle_args="-Bundle '$LOGS\\s$SLOT\\sync.bundle' -BundleRef '$SUITE_BUNDLE_REF'"
	fi
	rc=0
	slot_ps fetch "$bundle_args" || rc=$?
	flock -u 6
	suite_ssh_rc "$rc"
	if (( rc != 0 )); then echo "suite: sending $SUITE_REF to $HOST failed" >&2; return "$EXIT_INFRA"; fi

	# Check out in the slot, download LFS objects; the ones GitHub does not have (unpushed commits) come from here.
	slot_info prepare
	local prep missing
	rc=0
	prep=$(slot_ps prep) || rc=$?
	suite_ssh_rc "$rc"
	grep -v '^LFSMISSING ' <<<"$prep" || true
	if (( rc != 0 )); then echo "suite: preparing the slot failed" >&2; return "$EXIT_INFRA"; fi
	missing=$(sed -n 's/^LFSMISSING //p' <<<"$prep")
	if [[ -n "$missing" ]]; then
		local oid n=0 lfs_store
		local -a rel=()
		lfs_store="$(cd "$PROJECT_DIR" && realpath "$(git rev-parse --git-common-dir)")/lfs/objects"
		for oid in $missing; do
			if [[ -f "$lfs_store/${oid:0:2}/${oid:2:2}/$oid" ]]; then
				rel+=("${oid:0:2}/${oid:2:2}/$oid")
				n=$((n + 1))
			else
				echo "suite: LFS object $oid is not on GitHub and not in this repository: cannot send it" >&2
			fi
		done
		if (( n != $(wc -w <<<"$missing") )); then return "$EXIT_INFRA"; fi
		echo "suite: sending $n LFS object(s) GitHub does not have"
		tar -cf "$SUITE_TMP/lfs.tar" -C "$lfs_store" "${rel[@]}"
		scp -q "${SCP_OPTS[@]}" "$SUITE_TMP/lfs.tar" "$HOST:/${LOGS//\\//}/s$SLOT/lfs.tar" || suite_unreachable
		flock 6
		rc=0
		slot_ps lfsfix || rc=$?
		flock -u 6
		suite_ssh_rc "$rc"
		if (( rc != 0 )); then echo "suite: LFS objects could not be put in place" >&2; return "$EXIT_INFRA"; fi
	fi
	echo "suite: commit sent and prepared in $((SECONDS - t_send)) s"

	# Run: import, then the suite. Only the helper's exit code (0 or 1) tells how it went.
	slot_info "import and tests"
	local filter_args=""
	if [[ $# -gt 0 ]]; then filter_args="-Filters '$*'"; fi
	SUITE_REMOTE_RUNNING=1
	local t_run=$SECONDS
	rc=0
	# The run goes to the background, in its own process group, and this shell waits for it: a bash trap only
	# runs once a foreground command ends, so a kill or Ctrl-C here would otherwise wait for the whole suite.
	set -m
	( slot_ps run "$filter_args" || echo $? >"$SUITE_TMP/rc"; true ) | tee "$SUITE_TMP/summary.txt" &
	SUITE_RUN_PID=$!
	set +m
	wait "$SUITE_RUN_PID" || true
	SUITE_REMOTE_RUNNING=0
	SUITE_RUN_PID=""
	# No rc file: the run returned 0. A run that was cut (ssh killed) leaves 255 or a signal code in it.
	[[ -f "$SUITE_TMP/rc" ]] && rc=$(<"$SUITE_TMP/rc")
	suite_ssh_rc "$rc"
	# 0 and 1 are the helper's verdict, 4 a run that could not start (wrong commit, Godot or libraries missing).
	if (( rc != 0 && rc != EXIT_INFRA )); then rc=1; fi
	local run_seconds=$((SECONDS - t_run))

	# Bring the full logs back, whatever the outcome.
	local dest
	dest="$logs_dir/$(date -u +%Y%m%d-%H%M%S)-s$SLOT-${SUITE_SHA:0:7}"
	mkdir -p "$dest"
	for f in import.log tests.log; do
		scp -q "${SCP_OPTS[@]}" "$HOST:/${LOGS//\\//}/s$SLOT/$f" "$dest/$f" 2>/dev/null || echo "suite: $f not copied (not written on the PC)" >&2
	done
	cp "$SUITE_TMP/summary.txt" "$dest/summary.txt"
	# A 0 needs the proof in the summary: the expected slot and commit, and a TOTAL line with at least one check.
	if (( rc == 0 )); then
		if ! grep -q "^slot: s$SLOT, commit: ${SUITE_SHA:0:7}" "$SUITE_TMP/summary.txt"; then
			echo "suite: no 'slot: s$SLOT, commit: ${SUITE_SHA:0:7}' line in the summary: not trusting the result" >&2; rc=1
		elif ! grep -q '^TOTAL:' "$SUITE_TMP/summary.txt"; then
			echo "suite: no TOTAL line in the summary: not trusting the result" >&2; rc=1
		elif grep -q '^TOTAL: 0 passed, 0 failed' "$SUITE_TMP/summary.txt"; then
			echo "suite: 0 checks ran (does a filter match no suite?)" >&2; rc=1
		fi
	fi
	echo "suite: slot s$SLOT, commit ${SUITE_SHA:0:7}, exit $rc, ${run_seconds} s for import and tests, logs in $dest"
	return "$rc"
}

case "${1:-}" in
	sync) shift; exec 9>"$LOCK"; flock 9; keep_awake 30 >/dev/null; exec 6>"$MAIN_LOCK"; flock 6; cmd_sync "$@" ;;
	tests) shift; exec 9>"$LOCK"; flock 9; keep_awake 30 >/dev/null; cmd_tests "$@" ;;
	bench) shift; exec 9>"$LOCK"; flock 9; keep_awake 120 >/dev/null; cmd_bench "$@" ;;
	capture) shift; exec 9>"$LOCK"; flock 9; keep_awake 30 >/dev/null; cmd_capture "$@" ;;
	suite) shift; cmd_suite "$@" ;;
	ps) keep_awake 30 >/dev/null; run_ps <"${2:?script.ps1}" ;;
	awake) keep_awake "${2:-30}" ;;
	release) cmd_release ;;
	status) cmd_status; slots_status; cmd_status_slots ;;
	*) sed -n '2,19p' "$0"; exit 1 ;;
esac
