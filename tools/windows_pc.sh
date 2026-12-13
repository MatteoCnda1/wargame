#!/usr/bin/env bash
# Run project checks on the Windows PC of the local network (see docs/TECH.md §3).
#
# Usage:
#   tools/windows_pc.sh sync [ref=HEAD]     send <ref> (any local branch or commit) and check it out there (detached)
#   tools/windows_pc.sh tests               headless import, then the test suite; prints the summary
#   tools/windows_pc.sh bench [presets...]  GPU map bench (default: low high) in the open Windows session
#   tools/windows_pc.sh ps <script.ps1>     run a PowerShell script there and print its output
#   tools/windows_pc.sh awake [minutes=30]  keep the PC awake for that long (renews the lease)
#   tools/windows_pc.sh release             end the lease now: the PC may sleep again
#   tools/windows_pc.sh status              lease, keeper process, power requests, sleep timeout
#
# Environment: WINDOWS_PC (ssh host, default pc197), WIN_REPO (default D:\wargame),
# WIN_GODOT (default D:\tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe).
#
# Notes:
# - Processes started over SSH have no desktop, so the bench goes through a scheduled task
#   (schtasks /IT) that runs in the logged-on session: a Godot window shows on that PC while it runs.
# - Audio always goes to the Dummy driver.
# - Only one user of the Windows PC at a time: a lock file guards sync, tests and bench.
# - The PC must not fall asleep in the middle of our work, and must sleep normally otherwise:
#   * every remote PowerShell holds a "system required" power request while it runs;
#   * every command also renews a lease (30 min by default, `awake` for more) kept by a small
#     hidden process on the PC, which drops the request when the lease runs out or on `release`.
#   Anything run with plain `ssh` should start with `tools/windows_pc.sh awake`.
# - Hosts where the developer is logged in and working (WIN_DESKTOP_HOSTS, default n4): `bench`,
#   which opens a window in the logged-on session, is refused unless WIN_ALLOW_DESKTOP=1.
set -euo pipefail

HOST="${WINDOWS_PC:-pc197}"
REPO="${WIN_REPO:-D:\\wargame}"
GODOT="${WIN_GODOT:-D:\\tools\\godot-4.7.2\\Godot_v4.7.2-stable_win64_console.exe}"
LOGS='D:\wargame-logs'
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCK=/tmp/wargame-windows-pc.lock
AWAKE_DIR='D:\wargame-tools'
DESKTOP_HOSTS="${WIN_DESKTOP_HOSTS:-n4 desktop-n4qio2m}"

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
	ssh -o BatchMode=yes -o ServerAliveInterval=30 "$HOST" \
		"powershell -NoProfile -NonInteractive -EncodedCommand $enc" | tr -d '\r'
}

# The keeper: holds the power request while the lease file names a time still to come.
KEEPER_PS=$(cat <<'PS'
# Keeps this PC awake while wargame work goes on over SSH (tools/windows_pc.sh in the wargame repo).
# Holds a "system required" power request while D:\wargame-tools\keepawake.lease names a UTC time
# still to come; drops it and exits when the lease runs out or is deleted.
$lease = 'D:\wargame-tools\keepawake.lease'
Add-Type -Namespace WargameAwake -Name Native -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetThreadExecutionState(uint flags);'
[void][WargameAwake.Native]::SetThreadExecutionState([uint32]2147483649)
try {
  while ($true) {
    if (-not (Test-Path $lease)) { break }
    try { $until = [DateTime]::Parse((Get-Content -Raw $lease).Trim(), $null, 'RoundtripKind') } catch { break }
    if ([DateTime]::UtcNow -ge $until) { break }
    Start-Sleep -Seconds 20
  }
} finally {
  [void][WargameAwake.Native]::SetThreadExecutionState([uint32]2147483648)
}
PS
)

keep_awake() {  # renew the lease for $1 minutes (never shortens a longer one) and start the keeper if needed
	local minutes="${1:-30}"
	[[ "$minutes" =~ ^[0-9]+$ ]] || { echo "minutes must be a number" >&2; return 1; }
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
$until = [DateTime]::UtcNow.AddMinutes($minutes)
if (Test-Path $lease) {
  try { $old = [DateTime]::Parse((Get-Content -Raw $lease).Trim(), $null, 'RoundtripKind'); if ($old -gt $until) { $until = $old } } catch {}
}
Set-Content -Path $lease -Value $until.ToString('o') -NoNewline
$running = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" | Where-Object { $_.CommandLine -like '*keepawake.ps1*' }
if (-not $running) {
  # Created through WMI: the keeper outlives this SSH session, in session 0 (no window on the desktop).
  $cmd = 'powershell.exe -NoProfile -NonInteractive -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $path + '"'
  Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $cmd } | Out-Null
}
"awake until " + $until.ToLocalTime().ToString('HH:mm')
PS
	} | run_ps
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
powercfg /requests | Out-String -Stream | Select-String -Pattern 'SYSTEM' -Context 0,3 | ForEach-Object { \$_.Context.PostContext } | Where-Object { \$_ -match 'PROCESS|SERVICE' }
PS
}

refuse_desktop() {  # $1: what would open a window in the logged-on session
	local h
	for h in $DESKTOP_HOSTS; do
		if [[ "${HOST,,}" == "${h,,}" && "${WIN_ALLOW_DESKTOP:-0}" != 1 ]]; then
			echo "$1 opens a window in the logged-on session of $HOST, where the developer works: refused (WIN_ALLOW_DESKTOP=1 to force)" >&2
			exit 1
		fi
	done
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
	run_ps <<EOF
\$ProgressPreference = 'SilentlyContinue'
New-Item -ItemType Directory -Force -Path '$LOGS' | Out-Null
Set-Location '$REPO'
"commit: " + (git log --oneline -1)
\$t0 = Get-Date
& '$GODOT' --headless --path '$REPO' --import *> '$LOGS\import.log'
"import: " + [math]::Round(((Get-Date)-\$t0).TotalSeconds) + " s, errors: " + (Select-String -Path '$LOGS\import.log' -Pattern '^ERROR|SCRIPT ERROR' | Measure-Object).Count
\$t0 = Get-Date
& '$GODOT' --headless --path '$REPO' --script res://tests/run_tests.gd *> '$LOGS\tests.log'
"tests: exit " + \$LASTEXITCODE + ", " + [math]::Round(((Get-Date)-\$t0).TotalSeconds) + " s"
Select-String -Path '$LOGS\tests.log' -Pattern 'TOTAL:|FAIL|SCRIPT ERROR' | Select-Object -First 30 | ForEach-Object { \$_.Line }
EOF
}

cmd_bench() {
	local presets=("$@")
	[[ ${#presets[@]} -gt 0 ]] || presets=(low high)
	local list="${presets[*]}"
	run_ps <<EOF
\$ProgressPreference = 'SilentlyContinue'
\$lines = @('@echo off')
foreach (\$p in '$list'.Split(' ')) {
  \$lines += '"$GODOT" --path $REPO --audio-driver Dummy --resolution 320x180 --disable-vsync --quit-after 100000 res://tests/bench/battle_01_bench.tscn -- --graphics ' + \$p + ' > $LOGS\bench_' + \$p + '.log 2>&1'
}
\$lines += 'echo done > $LOGS\bench_done.txt'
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
}

case "${1:-}" in
	sync) shift; exec 9>"$LOCK"; flock 9; keep_awake 30 >/dev/null; cmd_sync "$@" ;;
	tests) exec 9>"$LOCK"; flock 9; keep_awake 30 >/dev/null; cmd_tests ;;
	bench) shift; refuse_desktop bench; exec 9>"$LOCK"; flock 9; keep_awake 30 >/dev/null; cmd_bench "$@" ;;
	ps) keep_awake 30 >/dev/null; run_ps <"${2:?script.ps1}" ;;
	awake) keep_awake "${2:-30}" ;;
	release) cmd_release ;;
	status) cmd_status ;;
	*) sed -n '2,12p' "$0"; exit 1 ;;
esac
