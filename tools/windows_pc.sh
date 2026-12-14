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
#   tools/windows_pc.sh ps <script.ps1>     run a PowerShell script there and print its output
#   tools/windows_pc.sh awake [minutes=30]  keep the PC awake for that long (renews the lease)
#   tools/windows_pc.sh release             end the lease now: the PC may sleep again
#   tools/windows_pc.sh status              lease, keeper process, power requests, sleep timeout
#
# Exit codes: `tests` exits with the suite's own code (1 if a check failed or the import failed), `bench`
# with 1 if a Godot run of it failed, `capture` with 1 if Godot failed or wrote no frame, `ps` with the
# script's own code. A failure of ssh itself (PC unreachable) comes back as ssh's code (255).
#
# Environment: WINDOWS_PC (ssh host, default pc197), WIN_REPO (default D:\wargame),
# WIN_GODOT (default D:\tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe).
#
# Notes:
# - Processes started over SSH run in Windows session 0: no desktop anyone can see, yet Vulkan still
#   reaches the GPU (checked on n4, RTX 4070 SUPER, 2026-12-13; D3D12 fails to build its swap chain
#   there, so Vulkan is forced). `capture` always runs there, and so does `bench` on the hosts where
#   the developer works (below): nothing ever shows on their screen. On the other hosts (pc197) the
#   bench still goes through a scheduled task (schtasks /IT) in the logged-on session, where a Godot
#   window shows while it runs.
# - Audio always goes to the Dummy driver.
# - Only one user of the Windows PC at a time: a lock file guards sync, tests and bench.
# - The PC must not fall asleep in the middle of our work, and must sleep normally otherwise:
#   * every remote PowerShell holds a "system required" power request while it runs;
#   * every command also renews a lease (30 min by default, `awake` for more) kept by a small
#     hidden process on the PC, which drops the request when the lease runs out or on `release`.
#   Anything run with plain `ssh` should start with `tools/windows_pc.sh awake`.
# - A window in the logged-on session is only allowed on the hosts listed in WIN_VISIBLE_HOSTS
#   (default: pc197 and its address, lent for that). Every other host, n4 under any name or address,
#   runs the bench in session 0: no window, and bench numbers there are indicative only since the
#   developer may be using the GPU.
# - Extra Godot arguments (capture, WIN_BENCH_ARGS) are passed one by one, quoted, so PowerShell does
#   not split `--only 0,2` into two arguments.
set -euo pipefail

HOST="${WINDOWS_PC:-pc197}"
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
	ssh -o BatchMode=yes -o ServerAliveInterval=30 "$HOST" \
		"powershell -NoProfile -NonInteractive -EncodedCommand $enc" | tr -d '\r'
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
		scp -q -o BatchMode=yes "$bundle" "$HOST:/${LOGS//\\//}/sync.bundle"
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
			scp -q -o BatchMode=yes "$tarball" "$HOST:/${LOGS//\\//}/lfs.tar"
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
		scp -q -o BatchMode=yes "$HOST:/${LOGS//\\//}/capture.tar" "$out/capture.tar"
		tar -xf "$out/capture.tar" -C "$out"
		rm -f "$out/capture.tar"
	fi
	echo "$(find "$out" -maxdepth 1 -name 'frame*.png' | wc -l) frames in $out"
	return "$rc"
}

case "${1:-}" in
	sync) shift; exec 9>"$LOCK"; flock 9; keep_awake 30 >/dev/null; cmd_sync "$@" ;;
	tests) shift; exec 9>"$LOCK"; flock 9; keep_awake 30 >/dev/null; cmd_tests "$@" ;;
	bench) shift; exec 9>"$LOCK"; flock 9; keep_awake 120 >/dev/null; cmd_bench "$@" ;;
	capture) shift; exec 9>"$LOCK"; flock 9; keep_awake 30 >/dev/null; cmd_capture "$@" ;;
	ps) keep_awake 30 >/dev/null; run_ps <"${2:?script.ps1}" ;;
	awake) keep_awake "${2:-30}" ;;
	release) cmd_release ;;
	status) cmd_status ;;
	*) sed -n '2,15p' "$0"; exit 1 ;;
esac
