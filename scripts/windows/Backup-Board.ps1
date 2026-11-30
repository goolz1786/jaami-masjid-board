[CmdletBinding()]
param([string]$Destination, [string]$InstallPath, [switch]$NoRestart)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Board-Archive.ps1')
. (Join-Path $PSScriptRoot 'Board-Processes.ps1')
# The updater calls this script on its owning PowerShell thread, so this mutex is reentrant.
$mutex = [Threading.Mutex]::new($false, 'Global\JaamiMasjidBoardUpgrade')
$locked = $false
try {
  try { $locked = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
  if (-not $locked) { throw 'Another board upgrade or backup is already running.' }
  if (-not $InstallPath) { $InstallPath = Join-Path $PSScriptRoot '..\..' }
  $projectRoot = (Resolve-Path -LiteralPath $InstallPath).Path
  $dataPath = Join-Path $projectRoot '.board-data'
  if (-not (Test-Path -LiteralPath $dataPath -PathType Container)) { throw 'No Windows board data exists yet.' }
  if (-not (Test-Path -LiteralPath (Join-Path $projectRoot '.env') -PathType Leaf)) { throw 'The existing .env configuration is missing. Backup stopped.' }
  if (-not $Destination) { $Destination = Join-Path $projectRoot 'backups' }
  $backupDirectory = [IO.Path]::GetFullPath($Destination)
  New-Item -ItemType Directory -Path $backupDirectory -Force | Out-Null
  $archive = Join-Path $backupDirectory ("jaami-masjid-board-$(Get-Date -Format 'yyyyMMdd-HHmmss')-$([Guid]::NewGuid().ToString('N').Substring(0,8)).zip")

  $task = Get-ScheduledTask -TaskName 'Jaami Masjid Display Service' -ErrorAction SilentlyContinue
  $watchdog = Get-ScheduledTask -TaskName 'Jaami Masjid Display Watchdog' -ErrorAction SilentlyContinue
  $watchdogWasRunning = $watchdog -and $watchdog.State -eq 'Running'
  $wasRunning = $task -and $task.State -eq 'Running'
  $listener = @(Get-BoardListeners)
  if ($listener) { $wasRunning = $true }
  $stopped = $false
  try {
    & (Join-Path $PSScriptRoot 'Stop-Board.ps1') -InstallPath $projectRoot
    Assert-BoardStopped -Root $projectRoot
    $stopped = $true
    $snapshot = New-VerifiedBoardArchive -SourcePath $projectRoot -ArchivePath $archive -ExcludedDirectories @(
      'node_modules', '.git', '.wrangler', '.board-runtime', 'outputs', 'backups', 'tmp', 'work', '.next', '.vinext'
    )
  } finally {
    if (-not $NoRestart -and $stopped -and ($wasRunning -or $watchdogWasRunning)) {
      Assert-BoardStopped -Root $projectRoot
      try {
        if ($wasRunning) {
          if ($task) { Start-ScheduledTask -TaskName $task.TaskName }
          else { & (Join-Path $projectRoot 'scripts\windows\Start-Board.ps1') }
        }
      } finally {
        if ($watchdogWasRunning) { Start-ScheduledTask -TaskName $watchdog.TaskName }
      }
    }
  }
  Write-Host 'Backup contains .env, .board-data, uploaded files and the previous application/build. Keep it private.' -ForegroundColor Yellow
  Write-Output $snapshot
} finally {
  if ($locked) { $mutex.ReleaseMutex() }
  $mutex.Dispose()
}
