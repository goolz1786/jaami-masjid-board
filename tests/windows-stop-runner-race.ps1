$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '..\scripts\windows\Stop-UpgradeRunner.ps1') -LibraryOnly

$script:runner = [pscustomobject]@{ ProcessId = 4242; CreationDate = [datetime]'2026-01-01' }
$script:stillRunning = $false
$script:detachedWorker = $false
function Get-ManagedBoardRunner { return $script:runner }
function Test-InstalledBoardProcessesOwnedByRunner { return $true }
function Get-BoardListeners { return @() }
function Get-UpgradeProcessTree { return @($script:runner) }
function taskkill.exe { $global:LASTEXITCODE = 128 }
function Get-CimInstance {
  if ($script:stillRunning) { return $script:runner }
  return $null
}
function Assert-BoardStopped {
  if ($script:stillRunning -or $script:detachedWorker) { throw 'A board process remains.' }
}

# taskkill can return a failure if a child exits during shutdown. Only the
# verified final process and listener state determines whether it succeeded.
Stop-UpgradeRunner -Root 'C:\test-board' -RequireRunner

$script:detachedWorker = $true
$blocked = $false
try { Stop-UpgradeRunner -Root 'C:\test-board' -RequireRunner } catch { $blocked = $true }
if (-not $blocked) { throw 'Shutdown must fail when a detached board worker remains.' }
$script:detachedWorker = $false
$script:stillRunning = $true
function Wait-UpgradeProcessTree { throw 'A board process remains.' }
$blocked = $false
try { Stop-UpgradeRunner -Root 'C:\test-board' -RequireRunner } catch { $blocked = $true }
if (-not $blocked) { throw 'Shutdown must fail when a verified board process remains.' }
Write-Host 'PASS: Shutdown handles an already-exited child while blocking remaining processes.'
