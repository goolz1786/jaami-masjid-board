$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$fixture = Join-Path ([IO.Path]::GetTempPath()) ('jaami-backup-watch-test-' + [Guid]::NewGuid().ToString('N'))
$global:jaamiTestStarts = [Collections.Generic.List[string]]::new()
$global:jaamiPortBusy = $false
$global:jaamiServiceStartFails = $false
$global:jaamiTasksRunning = $true
$global:jaamiBackupWorker = $null
function Get-ScheduledTask {
  param($TaskName, $ErrorAction)
  return [pscustomobject]@{ TaskName=$TaskName; State=$(if ($global:jaamiTasksRunning) { 'Running' } else { 'Ready' }) }
}
function Start-ScheduledTask {
  param($TaskName, $ErrorAction)
  $global:jaamiTestStarts.Add($TaskName)
  if ($global:jaamiServiceStartFails -and $TaskName -eq 'Jaami Masjid Display Service') { throw 'Synthetic service start failure' }
}
function Get-NetTCPConnection { param($LocalPort, $State, $ErrorAction) if ($global:jaamiPortBusy) { return [pscustomobject]@{ LocalPort=3000 } } }
function Get-CimInstance { param($ClassName, $Filter, $ErrorAction) if ($global:jaamiBackupWorker) { $global:jaamiBackupWorker } }
try {
  New-Item -ItemType Directory -Path (Join-Path $fixture 'scripts\windows'), (Join-Path $fixture '.board-data') -Force | Out-Null
  [IO.File]::WriteAllText((Join-Path $fixture '.env'), 'SYNTHETIC=1')
  [IO.File]::WriteAllText((Join-Path $fixture '.board-data\example.sqlite'), 'SYNTHETIC BOARD DATA')
  [IO.File]::WriteAllText((Join-Path $fixture 'scripts\windows\Stop-Board.ps1'), 'param($InstallPath) Write-Host "Synthetic stop"')
  Copy-Item -LiteralPath (Join-Path $root 'scripts\windows\Backup-Board.ps1'), (Join-Path $root 'scripts\windows\Board-Archive.ps1') -Destination (Join-Path $fixture 'scripts\windows')
  $backup = Join-Path $fixture 'scripts\windows\Backup-Board.ps1'
  $mutexName = 'Local\JaamiBackupTest-' + [Guid]::NewGuid().ToString('N')
  [IO.File]::WriteAllText($backup, [IO.File]::ReadAllText($backup).Replace('Global\JaamiMasjidBoardUpgrade', $mutexName))
  $common = Join-Path $root 'scripts\windows\Board-Processes.ps1'
  Copy-Item -LiteralPath $common -Destination (Join-Path $fixture 'scripts\windows')
  $global:jaamiTasksRunning = $false
  $global:jaamiBackupWorker = [pscustomobject]@{ Name='workerd.exe'; ProcessId=4567; ExecutablePath=(Join-Path $fixture 'node_modules\workerd\bin\workerd.exe') }
  $failed = $false
  try { & $backup -InstallPath $fixture | Out-Null } catch { $failed = $true }
  if (-not $failed -or @(Get-ChildItem (Join-Path $fixture 'backups') -Filter '*.zip').Count -or $global:jaamiTestStarts.Count) { throw 'A worker with no runner, listener or running task must block backup and restart.' }
  & {
    . (Join-Path $root 'scripts\windows\Stop-Board.ps1') -LibraryOnly
    $global:jaamiMaintenanceStops = [Collections.Generic.List[string]]::new()
    function Stop-ScheduledTask { param($TaskName, $ErrorAction) $global:jaamiMaintenanceStops.Add($TaskName) }
    function taskkill.exe { throw 'Unexpected process termination' }
    $failedReason = $null
    try {
      Stop-BoardForMaintenance -Root $fixture -ServiceTask ([pscustomobject]@{ TaskName='service'; State='Ready' }) -WatchdogTask ([pscustomobject]@{ TaskName='watchdog'; State='Running' })
    } catch { $failedReason = $_.Exception.Message }
    if ($failedReason -notlike '*unexpected board process*' -or ($global:jaamiMaintenanceStops -join ',') -ne 'watchdog') { throw "Unsafe shutdown sequence on a detached worker: $failedReason" }
  }
  $global:jaamiTasksRunning = $true; $global:jaamiBackupWorker = $null
  $outer = [Threading.Mutex]::new($true, $mutexName)
  $other = [PowerShell]::Create()
  try {
    # The updater calls backup on the same thread while it owns the maintenance mutex.
    & $backup -InstallPath $fixture -NoRestart | Out-Null
    $null = $other.AddScript({
      param($BackupScript, $Fixture)
      function Get-ScheduledTask { throw 'Concurrent backup reached task inspection.' }
      try { & $BackupScript -InstallPath $Fixture -NoRestart | Out-Null } catch { $_.Exception.Message }
    }).AddArgument($backup).AddArgument($fixture)
    $result = @($other.Invoke())
    if ($result.Count -ne 1 -or $result[0] -notlike '*another board upgrade or backup*') { throw "Concurrent backup was not excluded: $result" }
  } finally { $other.Dispose(); $outer.ReleaseMutex(); $outer.Dispose() }
  & $backup -InstallPath $fixture | Out-Null
  if (($global:jaamiTestStarts -join '|') -ne 'Jaami Masjid Display Service|Jaami Masjid Display Watchdog') { throw 'Backup must restart both previously running tasks in order.' }
  if ([IO.File]::ReadAllText((Join-Path $fixture '.board-data\example.sqlite')) -ne 'SYNTHETIC BOARD DATA') { throw 'Backup changed board data.' }
  $global:jaamiTestStarts.Clear()
  & $backup -InstallPath $fixture -NoRestart | Out-Null
  if ($global:jaamiTestStarts.Count) { throw 'NoRestart must not restart either task.' }
  $global:jaamiTestStarts.Clear(); $global:jaamiServiceStartFails = $true; $failed = $false
  try { & $backup -InstallPath $fixture | Out-Null } catch { $failed = $true }
  if (-not $failed -or ($global:jaamiTestStarts -join '|') -ne 'Jaami Masjid Display Service|Jaami Masjid Display Watchdog') { throw 'If board startup fails, watchdog startup must still be attempted.' }
  $global:jaamiServiceStartFails = $false
  $global:jaamiTestStarts.Clear(); $global:jaamiPortBusy = $true; $failed = $false
  try { & $backup -InstallPath $fixture | Out-Null } catch { $failed = $true }
  if (-not $failed) { throw 'An occupied port must stop the backup.' }
  if ($global:jaamiTestStarts.Count) { throw 'An occupied port must prevent restarting either task over an unknown listener.' }
  Write-Host 'PASS: backups restore the prior service and watchdog state, honor NoRestart and preserve data.'
} finally {
  if (Test-Path -LiteralPath $fixture) {
    $resolved = (Resolve-Path -LiteralPath $fixture).Path
    $temporaryRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\'
    if (-not $resolved.StartsWith($temporaryRoot, [StringComparison]::OrdinalIgnoreCase) -or (Split-Path $resolved -Leaf) -notlike 'jaami-backup-watch-test-*') { throw 'Unsafe fixture cleanup path.' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
  }
}
