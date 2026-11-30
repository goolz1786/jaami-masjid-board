[CmdletBinding()]
param([string]$InstallPath, [switch]$LibraryOnly)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Board-Processes.ps1')

function Stop-BoardScheduledTask([string]$Name) {
  Stop-ScheduledTask -TaskName $Name -ErrorAction Stop
  $deadline = (Get-Date).AddSeconds(20)
  do {
    $task = Get-ScheduledTask -TaskName $Name -ErrorAction Stop
    if ($task.State -in @('Ready', 'Disabled')) { return }
    Start-Sleep -Milliseconds 250
  } while ((Get-Date) -lt $deadline)
  throw "Scheduled task '$Name' did not stop. Maintenance stopped before continuing."
}

function Stop-BoardForMaintenance([string]$Root, $ServiceTask, $WatchdogTask) {
  if ($WatchdogTask -and $WatchdogTask.State -eq 'Running') {
    Stop-BoardScheduledTask -Name $WatchdogTask.TaskName
  }
  $serviceRunning = $ServiceTask -and $ServiceTask.State -eq 'Running'
  & (Join-Path $PSScriptRoot 'Stop-UpgradeRunner.ps1') -InstallPath $Root -RequireRunner:$serviceRunning
  # Stopping the task first can detach a worker holding the database.
  Assert-BoardStopped -Root $Root
  if ($serviceRunning) {
    Stop-BoardScheduledTask -Name $ServiceTask.TaskName
    Assert-BoardStopped -Root $Root
  }
}

if ($LibraryOnly) { return }
if (-not $InstallPath) { $InstallPath = Join-Path $PSScriptRoot '..\..' }
$root = (Resolve-Path -LiteralPath $InstallPath).Path
$serviceTask = Get-ScheduledTask -TaskName 'Jaami Masjid Display Service' -ErrorAction SilentlyContinue
$watchdogTask = Get-ScheduledTask -TaskName 'Jaami Masjid Display Watchdog' -ErrorAction SilentlyContinue
if (($serviceTask -and $serviceTask.State -eq 'Running') -or ($watchdogTask -and $watchdogTask.State -eq 'Running')) {
  $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
  $principal = [Security.Principal.WindowsPrincipal]::new($identity)
  if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    $elevated = Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList @(
      '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$PSCommandPath`"", '-InstallPath', "`"$root`""
    ) -Wait -PassThru
    if ($elevated.ExitCode -ne 0) { throw "Board shutdown failed in the administrator session (exit $($elevated.ExitCode))." }
    return
  }
}
Stop-BoardForMaintenance -Root $root -ServiceTask $serviceTask -WatchdogTask $watchdogTask
Write-Host 'Board stopped. Its database and uploads were retained.' -ForegroundColor Green
