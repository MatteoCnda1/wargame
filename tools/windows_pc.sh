#!/usr/bin/env bash
# Run project checks on the Windows PC of the local network (see docs/TECH.md §3).
#
# Usage:
#   tools/windows_pc.sh sync [ref=HEAD]     send <ref> (any local branch or commit) and check it out there (detached)
#   tools/windows_pc.sh tests               headless import, then the test suite; prints the summary
#   tools/windows_pc.sh bench [presets...]  GPU map bench (default: low high) in the open Windows session
#   tools/windows_pc.sh ps <script.ps1>     run a PowerShell script there and print its output
#
# Environment: WINDOWS_PC (ssh host, default pc197), WIN_REPO (default D:\wargame),
# WIN_GODOT (default D:\tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe).
#
# Notes:
# - Processes started over SSH have no desktop, so the bench goes through a scheduled task
#   (schtasks /IT) that runs in the logged-on session: a Godot window shows on that PC while it runs.
# - Audio always goes to the Dummy driver.
# - Only one user of the Windows PC at a time: a lock file guards sync, tests and bench.
set -euo pipefail

HOST="${WINDOWS_PC:-pc197}"
REPO="${WIN_REPO:-D:\\wargame}"
GODOT="${WIN_GODOT:-D:\\tools\\godot-4.7.2\\Godot_v4.7.2-stable_win64_console.exe}"
LOGS='D:\wargame-logs'
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCK=/tmp/wargame-windows-pc.lock

run_ps() {  # run PowerShell text from stdin on the Windows PC
	local enc
	# Progress records would come back as CLIXML noise on stderr.
	enc=$( { echo "\$ProgressPreference = 'SilentlyContinue'"; cat; } | iconv -f UTF-8 -t UTF-16LE | base64 -w0)
	ssh -o BatchMode=yes -o ServerAliveInterval=30 "$HOST" \
		"powershell -NoProfile -NonInteractive -EncodedCommand $enc" | tr -d '\r'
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
	sync) shift; exec 9>"$LOCK"; flock 9; cmd_sync "$@" ;;
	tests) exec 9>"$LOCK"; flock 9; cmd_tests ;;
	bench) shift; exec 9>"$LOCK"; flock 9; cmd_bench "$@" ;;
	ps) run_ps <"${2:?script.ps1}" ;;
	*) sed -n '2,9p' "$0"; exit 1 ;;
esac
