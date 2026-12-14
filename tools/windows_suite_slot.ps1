# Remote half of `tools/windows_pc.sh suite` (docs/TECH.md section3). Not meant to be run by hand.
# windows_pc.sh copies this file to D:\wargame-tools\suite_slot_<hash>.ps1 (once per version) and runs it
# through [scriptblock]::Create(...) with one phase at a time, so the command line stays far below the
# 8191 characters cmd.exe allows.
#
# Phases (each prints lines the shell side reads, and exits 0, or 1 on failure):
#   fetch   (shell side holds its main-repo lock) bring the commit into D:\wargame, create the slot worktree
#   prep    check out the commit in the slot, clean untracked files, git lfs pull, list missing LFS objects
#   lfsfix  unpack LFS objects sent from the laptop into the shared store, then check them out in the slot
#   run     import, run the suite at BelowNormal priority, print the summary; exit code as `tests`
#   kill    stop the Godot processes started for this slot (matched by their command line), nothing else
param(
	[Parameter(Mandatory = $true)][ValidateSet('fetch', 'prep', 'lfsfix', 'run', 'kill')][string]$Phase,
	[Parameter(Mandatory = $true)][int]$Slot,
	[string]$Sha = '',
	[string]$Bundle = '',
	[string]$BundleRef = '',
	[string]$Filters = '',
	[string]$Godot = 'D:\tools\godot-4.7.2\Godot_v4.7.2-stable_win64_console.exe',
	[string]$Repo = 'D:\wargame',
	[string]$SlotsRoot = 'D:\wargame-slots',
	[string]$LogsRoot = 'D:\wargame-logs'
)
$ProgressPreference = 'SilentlyContinue'
$ErrorActionPreference = 'Continue'
$slotDir = "$SlotsRoot\s$Slot"
$logDir = "$LogsRoot\s$Slot"
New-Item -ItemType Directory -Force -Path $logDir | Out-Null

function Get-SlotProcesses {
	# Godot processes (and the cmd.exe that started them) whose command line names this slot as --path.
	# The trailing space keeps s1 from matching s10.
	$pattern = "*--path $slotDir *"
	Get-CimInstance Win32_Process | Where-Object {
		$_.CommandLine -and $_.CommandLine -like $pattern -and ($_.Name -like 'Godot*' -or $_.Name -eq 'cmd.exe')
	}
}

function Stop-SlotProcesses {
	$found = @(Get-SlotProcesses)
	foreach ($p in $found) {
		"killed leftover pid " + $p.ProcessId + " (" + $p.Name + ")"
		Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
	}
}

function Get-LfsMissing {
	# Object ids of LFS files whose content is still only a pointer in the working tree of $slotDir.
	git lfs ls-files -l | Where-Object { $_ -match ' - ' } | ForEach-Object { $_.Split(' ')[0] }
}

function Test-Head {
	# Returns only a boolean (anything else printed here would join the return value); the caller says why.
	return ((git rev-parse HEAD) -eq $Sha)
}
function Write-WrongHead { "slot s$Slot is at " + (git rev-parse HEAD) + ", not at $Sha (checkout failed)" }

if ($Phase -eq 'kill') {
	Stop-SlotProcesses
	exit 0
}

if ($Phase -eq 'fetch') {
	Set-Location $Repo
	git fetch -q origin
	if ($Bundle) { git fetch -q $Bundle $BundleRef }
	git cat-file -e "$Sha^{commit}" 2>$null
	if ($LASTEXITCODE -ne 0) { "fetch failed: commit $Sha is not in $Repo" ; exit 1 }
	if (-not (Test-Path "$slotDir\.git")) {
		New-Item -ItemType Directory -Force -Path $SlotsRoot | Out-Null
		git worktree prune
		# No LFS smudge: objects of unpushed commits are not on GitHub and would abort the checkout.
		$env:GIT_LFS_SKIP_SMUDGE = '1'
		git worktree add -q -f --detach $slotDir $Sha 2>&1 | ForEach-Object { "$_" }
		Remove-Item Env:GIT_LFS_SKIP_SMUDGE
		if (-not (Test-Path "$slotDir\.git")) { "fetch failed: could not create the worktree $slotDir"; exit 1 }
		"slot s$Slot created"
	}
	"fetched: $Sha"
	exit 0
}

Set-Location $slotDir

if ($Phase -eq 'prep') {
	(Get-Process -Id $PID).PriorityClass = 'BelowNormal'
	Stop-SlotProcesses
	$env:GIT_LFS_SKIP_SMUDGE = '1'
	git checkout -q -f --detach $Sha 2>&1 | ForEach-Object { "$_" }
	Remove-Item Env:GIT_LFS_SKIP_SMUDGE
	# Untracked files left by an earlier commit's tests must not reach this one. Ignored files (.godot) stay.
	git clean -fdq
	if (-not (Test-Head)) { Write-WrongHead; exit 1 }
	cmd /c "git lfs pull >nul 2>&1"
	$missing = @(Get-LfsMissing)
	"prepared: " + (git log --oneline -1)
	foreach ($oid in $missing) { "LFSMISSING $oid" }
	exit 0
}

if ($Phase -eq 'lfsfix') {
	$store = Join-Path (Resolve-Path (git rev-parse --git-common-dir)).Path 'lfs\objects'
	New-Item -ItemType Directory -Force -Path $store | Out-Null
	tar -xf "$logDir\lfs.tar" -C $store
	if ($LASTEXITCODE -ne 0) { "lfsfix failed: could not unpack lfs.tar"; exit 1 }
	cmd /c "git lfs checkout >nul 2>&1"
	$left = @(Get-LfsMissing).Count
	"lfs still missing: $left"
	if ($left -gt 0) { exit 1 }
	exit 0
}

# Phase run: everything below runs at BelowNormal so the person using this PC keeps their frames.
(Get-Process -Id $PID).PriorityClass = 'BelowNormal'
if (-not (Test-Path $Godot)) { "suite: Godot not found: $Godot"; exit 1 }
if (-not (Test-Head)) { Write-WrongHead; exit 1 }
"slot: s$Slot, commit: " + (git log --oneline -1)
# A library left as an LFS pointer would make the suite stop at its first line: say so clearly instead.
$stillMissing = @(Get-LfsMissing).Count
if ($stillMissing -gt 0) { "suite: $stillMissing LFS file(s) are still pointers (C++ libraries not downloaded)"; exit 1 }

function Invoke-GodotLow {
	# Runs Godot with stdout and stderr merged into $log, in the order they were written (cmd does the merge),
	# and returns its exit code. cmd.exe and everything it starts inherit BelowNormal from this process; the
	# priority of the Godot processes is read back once and corrected if needed.
	param([string]$GodotArgs, [string]$log, [string]$label)
	$cmdLine = '/c ""' + $Godot + '" ' + $GodotArgs + ' > "' + $log + '" 2>&1"'
	$proc = Start-Process -FilePath $env:ComSpec -ArgumentList $cmdLine -NoNewWindow -PassThru
	$null = $proc.Handle
	$reported = $false
	while (-not $proc.HasExited) {
		if (-not $reported) {
			Start-Sleep -Seconds 4
			$kids = @(Get-SlotProcesses | Where-Object { $_.Name -like 'Godot*' })
			if ($kids.Count -gt 0) {
				$parts = foreach ($k in $kids) {
					$gp = Get-Process -Id $k.ProcessId -ErrorAction SilentlyContinue
					if ($gp) {
						if ($gp.PriorityClass -ne 'BelowNormal') { $gp.PriorityClass = 'BelowNormal' }
						"pid " + $k.ProcessId + " " + $gp.PriorityClass
					}
				}
				# Straight to stdout: anything written to the pipeline here would join the function's return value.
				[Console]::Out.WriteLine("priority ($label): " + ($parts -join ', '))
				$reported = $true
			}
		}
		else { Start-Sleep -Seconds 2 }
	}
	$proc.WaitForExit()
	return $proc.ExitCode
}

$t0 = Get-Date
Remove-Item "$logDir\import.log", "$logDir\tests.log" -ErrorAction SilentlyContinue
$importCode = Invoke-GodotLow "--headless --path $slotDir --import" "$logDir\import.log" 'import'
$importSeconds = [math]::Round(((Get-Date) - $t0).TotalSeconds)
$importErrors = (Select-String -Path "$logDir\import.log" -Pattern '^ERROR|SCRIPT ERROR' | Measure-Object).Count
"import: exit $importCode, $importSeconds s, errors: $importErrors"

$t0 = Get-Date
$filterArgs = ''
if ($Filters) { $filterArgs = ' -- ' + $Filters }
$testsCode = Invoke-GodotLow "--headless --path $slotDir --script res://tests/run_tests.gd$filterArgs" "$logDir\tests.log" 'tests'
"tests: exit $testsCode, " + [math]::Round(((Get-Date) - $t0).TotalSeconds) + ' s'
# Case-sensitive: "0 failed" on every suite line must not count as a failure line.
Select-String -CaseSensitive -Path "$logDir\tests.log" -Pattern 'FAIL|SCRIPT ERROR|, [1-9][0-9]* failed' | Where-Object { $_.Line -notmatch '^TOTAL:' } | Select-Object -First 30 | ForEach-Object { $_.Line }
Select-String -CaseSensitive -Path "$logDir\tests.log" -Pattern '^TOTAL:' | ForEach-Object { $_.Line }
# Same exit rules as `tests`: 1 when the import failed, when no TOTAL line exists, or when a check failed.
if ($importCode -ne 0) { "suite: import failed"; exit 1 }
if (-not (Select-String -CaseSensitive -Path "$logDir\tests.log" -Pattern '^TOTAL:' -Quiet)) { "suite: no TOTAL line in tests.log (the suite did not finish)"; exit 1 }
if ($testsCode -ne 0) { exit 1 }
exit 0
