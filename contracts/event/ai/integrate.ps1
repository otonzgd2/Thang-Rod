# P1 integration run: merge a teammate branch into main locally, start the API with .env, run the checks.
# Usage (from the repo root):
#   powershell -ExecutionPolicy Bypass -File contracts/event/ai/integrate.ps1 -Branch p3-backend
#   powershell -ExecutionPolicy Bypass -File contracts/event/ai/integrate.ps1 -NoMerge     (checks only)
# It never pushes and never force-merges. On a merge conflict it aborts the merge and stops.
# The report goes to contracts/event/ai/evidence/integrate-<branch>.txt; the API key is never printed.
param(
  [string]$Branch = 'p3-backend',
  [switch]$NoMerge,
  [int]$Port = 8080
)
$ErrorActionPreference = 'Continue'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..\..\..')).Path
Set-Location $root
$env:GIT_TERMINAL_PROMPT = '0'
# Check before writing the report: the report itself is tracked, so writing it first would block the run.
# Tracked changes only; untracked files do not block a merge.
$dirty = git status --porcelain --untracked-files=no
$name = if ($NoMerge) { 'checks' } else { $Branch }
$report = Join-Path $root "contracts\event\ai\evidence\integrate-$name.txt"
New-Item -ItemType Directory -Force (Split-Path $report) | Out-Null
"P1 integration $(Get-Date -Format s)" | Set-Content $report -Encoding utf8
if ($dirty) { "STOP: working tree has uncommitted changes. Commit or stash first.`n$($dirty -join "`n")" | Add-Content $report -Encoding utf8; exit 1 }
function Log($text) { $text | Add-Content $report -Encoding utf8 }
function Run($label, [scriptblock]$block) {
  Log "`n== $label"
  $out = & $block 2>&1 | Out-String
  Log $out.TrimEnd()
  Log "exit=$LASTEXITCODE"
  return $LASTEXITCODE
}

if (-not $NoMerge) {
  Run 'fetch' { git fetch origin } | Out-Null
  Run 'checkout main' { git checkout -q main; git merge --ff-only origin/main } | Out-Null
  $code = Run "merge origin/$Branch" { git merge --no-ff --no-edit "origin/$Branch" }
  if ($code -ne 0) { git merge --abort 2>$null; Log 'STOP: merge conflict. Merge aborted; main is unchanged.'; exit 1 }
}
Log "`nHEAD $(git rev-parse --short HEAD) on $(git branch --show-current)"

Run 'preflight' { node preflight-event.cjs } | Out-Null
Run 'AI unit tests' { node --test --test-reporter=tap contracts/event/ai/chat.test.cjs | Select-String '^# (tests|pass|fail)|^not ok' } | Out-Null
if (Test-Path 'app\pubspec.yaml') {
  if (git diff --name-only HEAD~1 HEAD -- app 2>$null) {
    Run 'flutter analyze' { Push-Location app; flutter analyze --no-pub; Pop-Location } | Out-Null
  }
}

# Start the API with the provider settings from .env (Node --env-file); stop anything already on the port.
Get-NetTCPConnection -LocalPort $Port -State Listen -ErrorAction SilentlyContinue | ForEach-Object {
  $p = Get-Process -Id $_.OwningProcess -ErrorAction SilentlyContinue
  if ($p.ProcessName -eq 'node') { Stop-Process -Id $p.Id }
}
[string[]]$nodeArgs = @()
if (Test-Path '.env') { $nodeArgs += '--env-file=.env' }
$nodeArgs += 'contracts/starter-server.cjs'
$env:PORT = "$Port"
$server = Start-Process node -ArgumentList $nodeArgs -PassThru -WindowStyle Hidden `
  -RedirectStandardOutput "$env:TEMP\p1-api.out" -RedirectStandardError "$env:TEMP\p1-api.err"
$origin = "http://127.0.0.1:$Port"
$up = $false
for ($i = 0; $i -lt 30 -and -not $up; $i++) {
  Start-Sleep -Milliseconds 500
  try { $up = (Invoke-RestMethod "$origin/v1/health" -TimeoutSec 2).status -eq 'ok' } catch {}
}
Log "`nAPI $origin up=$up pid=$($server.Id)"
if ($up) {
  Run 'checker --starter' { node docs/competition/skillwar/check-event-api.cjs $origin --starter } | Out-Null
  Run 'checker post-build' { node docs/competition/skillwar/check-event-api.cjs $origin } | Out-Null
  Run 'checker --require-live' { node docs/competition/skillwar/check-event-api.cjs $origin --require-live } | Out-Null
} else {
  Log (Get-Content "$env:TEMP\p1-api.err" -ErrorAction SilentlyContinue | Select-Object -Last 20 | Out-String)
}
Stop-Process -Id $server.Id -ErrorAction SilentlyContinue
Log "`nNot pushed. Review the report, then push main yourself or ask P1's Kiro to push."
Write-Output "report: $report"
