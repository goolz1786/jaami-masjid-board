[CmdletBinding()]
param(
  [string]$InstallPath = 'C:\JaamiMasjidBoard',
  [string]$SourcePath,
  # Retained for compatibility. Upgrades require the existing prerequisites.
  [switch]$SkipPrerequisiteInstall
)

$ErrorActionPreference = 'Stop'
$serviceTaskName = 'Jaami Masjid Display Service'
$watchdogTaskName = 'Jaami Masjid Display Watchdog'
$firewallRuleName = 'Jaami Masjid Display Board (TCP 3000)'

function Test-Administrator {
  $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
  $principal = [Security.Principal.WindowsPrincipal]::new($identity)
  return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Assert-RollbackDirectoryContent([string]$Root, [string]$Directory, [string[]]$Extensions, [string[]]$ExcludedNames = @()) {
  $path = Join-Path $Root $Directory
  if (Test-Path -LiteralPath $path -PathType Container) {
    $file = Get-ChildItem -LiteralPath $path -File -Recurse -Force |
      Where-Object { $_.Length -gt 0 -and $_.Extension -in $Extensions -and $_.Name -notin $ExcludedNames } |
      Select-Object -First 1
    if ($file) { return }
  }
  throw "Rollback requires a nonempty $($Extensions -join ' or ') file in $path. Upgrade stopped before service shutdown."
}

function Copy-UpgradeTree([string]$From, [string]$To, [string[]]$Options) {
  & robocopy.exe $From $To /E /XJ /COPY:DAT /DCOPY:DAT /R:1 /W:1 /NFL /NDL /NJH /NJS /NP @Options | Out-Null
  if ($LASTEXITCODE -ge 8) { throw "Copy from $From failed (robocopy exit $LASTEXITCODE)." }
}

function Invoke-UpgradeInstaller([string]$Root, [string]$Phase) {
  $powerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  $installer = Join-Path $Root 'scripts\windows\Install-Board.ps1'
  & $powerShell -NoProfile -ExecutionPolicy Bypass -File $installer $Phase -SkipPrerequisiteInstall
  if ($LASTEXITCODE -ne 0) { throw "The installer failed during $Phase (exit $LASTEXITCODE)." }
}

function Restore-UpgradeTask([string]$Name, [string]$Definition) {
  if ($Definition) {
    Register-ScheduledTask -TaskName $Name -Xml $Definition -Force | Out-Null
  } elseif (Get-ScheduledTask -TaskName $Name -ErrorAction SilentlyContinue) {
    Unregister-ScheduledTask -TaskName $Name -Confirm:$false
  }
}

function Assert-StagedBoardData([string]$From, [string]$To) {
  foreach ($folder in @('.board-data', 'uploads', 'media')) {
    $original = Join-Path $From $folder
    if (-not (Test-Path -LiteralPath $original -PathType Container)) { continue }
    foreach ($file in Get-ChildItem -LiteralPath $original -File -Force -Recurse) {
      $relative = $file.FullName.Substring($From.Length + 1)
      $copy = Join-Path $To $relative
      if (-not (Test-Path -LiteralPath $copy -PathType Leaf) -or
          (Get-FileHash -LiteralPath $copy).Hash -ne (Get-FileHash -LiteralPath $file.FullName).Hash) {
        throw "The staged copy of $relative did not match the original. The upgrade has not switched versions."
      }
    }
  }
}

function Wait-ForRestoredBoard {
  $deadline = (Get-Date).AddSeconds(90)
  do {
    try {
      if ((Invoke-WebRequest -UseBasicParsing 'http://127.0.0.1:3000/api/state' -TimeoutSec 10).StatusCode -eq 200) { return }
    } catch { }
    Start-Sleep -Seconds 2
  } until ((Get-Date) -ge $deadline)
  throw 'The previous files were restored, but the board did not answer. Check its task and logs.'
}

if (-not (Test-Administrator)) {
  Write-Host 'Windows will ask for administrator permission once.' -ForegroundColor Yellow
  $arguments = @(
    '-NoProfile',
    '-ExecutionPolicy', 'Bypass',
    '-File', "`"$PSCommandPath`"",
    '-InstallPath', "`"$InstallPath`""
  )
  if ($SourcePath) { $arguments += @('-SourcePath', "`"$SourcePath`"") }
  if ($SkipPrerequisiteInstall) { $arguments += '-SkipPrerequisiteInstall' }
  $elevated = Start-Process -FilePath 'powershell.exe' -Verb RunAs -ArgumentList $arguments -Wait -PassThru
  exit $elevated.ExitCode
}

if (-not $SourcePath) {
  $SourcePath = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
}
$SourcePath = (Resolve-Path -LiteralPath $SourcePath).Path

if (-not (Test-Path -LiteralPath (Join-Path $SourcePath 'package.json'))) {
  throw "The update folder does not look like the board package (no package.json in $SourcePath)."
}
if (-not (Test-Path -LiteralPath (Join-Path $SourcePath 'scripts\windows\Install-Board.ps1'))) {
  throw "The update folder is missing scripts\windows\Install-Board.ps1 ($SourcePath)."
}

if (-not (Test-Path -LiteralPath $InstallPath)) {
  throw "No existing installation was found at $InstallPath. On a new server, run INSTALL-WINDOWS.cmd from the extracted package instead."
}
$install = (Resolve-Path -LiteralPath $InstallPath).Path
. (Join-Path $SourcePath 'scripts\windows\Protect-BoardInstallation.ps1')
Assert-BoardInstallPath -Path $install
if (-not (Test-Path -LiteralPath (Join-Path $install 'package.json'))) {
  throw "$install does not look like a Jaami Masjid board installation."
}

if ($install -eq $SourcePath -or $SourcePath.StartsWith($install.TrimEnd('\') + '\', [StringComparison]::OrdinalIgnoreCase)) {
  throw 'Extract the update to a separate folder outside the installed board, then run UPGRADE-WINDOWS.cmd there. This preserves the previous version for rollback.'
}
foreach ($required in @('.env', 'package-lock.json', 'dist\server\index.js')) {
  $path = Join-Path $install $required
  if (-not (Test-Path -LiteralPath $path -PathType Leaf) -or (Get-Item -LiteralPath $path -Force).Length -eq 0) {
    throw "Rollback requires a nonempty $path. Upgrade stopped before service shutdown."
  }
}
. (Join-Path $SourcePath 'scripts\windows\Test-BoardSessionSecret.ps1')
$envPath = Join-Path $install '.env'
$envHash = (Get-FileHash -LiteralPath $envPath -Algorithm SHA256).Hash
Assert-BoardSessionSecret -ConfigPath (Join-Path $install '.env')
if ((Get-FileHash -LiteralPath $envPath -Algorithm SHA256).Hash -ne $envHash) {
  throw 'Existing configuration changed during validation. Upgrade stopped before service shutdown.'
}
Assert-RollbackDirectoryContent $install 'dist\client' @('.js', '.mjs')
# Miniflare can leave a metadata database even if the actual D1 data is missing.
Assert-RollbackDirectoryContent $install '.board-data\v3\d1' @('.sqlite') -ExcludedNames @('metadata.sqlite')
$lock = [Threading.Mutex]::new($false, 'Global\JaamiMasjidBoardUpgrade')
$locked = $false
$locationPushed = $false
try {
  try { $locked = $lock.WaitOne(0) } catch [Threading.AbandonedMutexException] { $locked = $true }
  if (-not $locked) { throw 'Another board upgrade is already running.' }
  $transaction = Join-Path (Split-Path $install -Parent) ('JaamiMasjidBoard-upgrade-' + [Guid]::NewGuid().ToString('N'))
  # Create outside the live root and protect it before copying code or data.
  [IO.Directory]::CreateDirectory($transaction, (New-BoardDirectoryAcl)) | Out-Null
  $stage = Join-Path $transaction 'candidate'
  $previous = Join-Path $transaction 'previous'
  $stopBoard = Join-Path $SourcePath 'scripts\windows\Stop-Board.ps1'
  . (Join-Path $SourcePath 'scripts\windows\Board-Processes.ps1')
  Write-Host 'Preparing the new version while the current board stays online.' -ForegroundColor Cyan
  $excludedDirectories = @(
    'node_modules', '.next', '.vinext', '.wrangler', '.board-data',
    '.board-runtime', 'dist', 'tmp', 'work', 'output', 'outputs', 'sites', 'backups', '.git', 'uploads', 'media'
  )
  $excludedFiles = @('.env', '.env.*', '.dev.vars*', '*.tsbuildinfo', '*.zip')
  Copy-UpgradeTree $SourcePath $stage (@('/XD') + @($excludedDirectories | ForEach-Object { Join-Path $SourcePath $_ }) + @('/XF') + $excludedFiles)
  Invoke-UpgradeInstaller $stage '-PrepareOnly'
  foreach ($dataName in @('.env', '.board-data', 'uploads', 'media', 'backups', '.board-runtime')) {
    if (Test-Path -LiteralPath (Join-Path $stage $dataName)) { throw "Unexpected $dataName in the staged build. Live upgrade has not started." }
  }
  Get-BoardInstallationItems -Path $stage | Out-Null

  $previousTask = Get-ScheduledTask -TaskName $serviceTaskName -ErrorAction SilentlyContinue
  $previousWatchdog = Get-ScheduledTask -TaskName $watchdogTaskName -ErrorAction SilentlyContinue
  foreach ($task in @($previousTask, $previousWatchdog)) {
    if ($task -and $task.Principal.LogonType -ne 'ServiceAccount') {
      throw "The task $($task.TaskName) needs manual rollback preparation. Upgrade has not stopped the service."
    }
  }
  $serviceXml = if ($previousTask) { Export-ScheduledTask -TaskName $serviceTaskName }
  $watchdogXml = if ($previousWatchdog) { Export-ScheduledTask -TaskName $watchdogTaskName }
  if (($previousTask -and -not $serviceXml) -or ($previousWatchdog -and -not $watchdogXml)) {
    throw 'Could not save the previous Windows task definitions.'
  }
  if ($serviceXml) { Set-Content -LiteralPath (Join-Path $transaction 'previous-service.xml') -Value $serviceXml -Encoding Unicode }
  if ($watchdogXml) { Set-Content -LiteralPath (Join-Path $transaction 'previous-watchdog.xml') -Value $watchdogXml -Encoding Unicode }
  $hadFirewall = [bool](Get-NetFirewallRule -DisplayName $firewallRuleName -ErrorAction SilentlyContinue)
  $watchdogWasRunning = $previousWatchdog -and $previousWatchdog.State -eq 'Running'
  $wasRunning = ($previousTask -and $previousTask.State -eq 'Running') -or [bool](Get-NetTCPConnection -LocalPort 3000 -State Listen -ErrorAction SilentlyContinue)
  $serviceDisabled = $false
  $shutdownComplete = $false
  $oldMoved = $false
  $newMoved = $false

  if ((Get-FileHash -LiteralPath $envPath -Algorithm SHA256).Hash -ne $envHash) {
    throw 'Existing configuration changed during preparation. Upgrade stopped before service shutdown.'
  }
  Assert-BoardSessionSecret -ConfigPath $envPath
  if ((Get-FileHash -LiteralPath $envPath -Algorithm SHA256).Hash -ne $envHash) {
    throw 'Existing configuration changed during validation. Upgrade stopped before service shutdown.'
  }
  try {
    Write-Host 'Stopping the display service and creating a verified backup...' -ForegroundColor Cyan
    if ($watchdogWasRunning) { Stop-ScheduledTask -TaskName $watchdogTaskName }
    if ($previousTask -and $previousTask.State -ne 'Disabled') {
      Disable-ScheduledTask -TaskName $serviceTaskName | Out-Null
      $serviceDisabled = $true
    }
    & $stopBoard -InstallPath $install
    Assert-BoardStopped -Root $install
    $shutdownComplete = $true
    $backup = & (Join-Path $SourcePath 'scripts\windows\Backup-Board.ps1') -InstallPath $install -NoRestart
    if (-not $backup -or -not (Test-Path -LiteralPath $backup)) { throw 'No verified rollback backup was returned.' }

    # Retain all existing files that the new version does not replace, including
    # private data, backups, hidden uploads and legacy paths.
    $oldBuild = @('node_modules', 'dist', '.wrangler', '.git')
    Copy-UpgradeTree $install $stage (@('/XC', '/XN', '/XO', '/XD') + @($oldBuild | ForEach-Object { Join-Path $install $_ }))
    if ((Get-FileHash -LiteralPath (Join-Path $stage '.env') -Algorithm SHA256).Hash -ne $envHash) {
      throw 'The staged credentials do not match the original.'
    }
    Assert-BoardSessionSecret -ConfigPath (Join-Path $stage '.env')
    if ((Get-FileHash -LiteralPath (Join-Path $stage '.env') -Algorithm SHA256).Hash -ne $envHash) {
      throw 'The staged credentials changed during validation.'
    }
    Assert-StagedBoardData $install $stage

    Write-Host "Recovery folder: $transaction"
    Write-Host "Verified backup: $backup"
    Push-Location -LiteralPath $transaction
    $locationPushed = $true
    Move-Item -LiteralPath $install -Destination $previous
    $oldMoved = $true
    Move-Item -LiteralPath $stage -Destination $install
    $newMoved = $true
    Write-Host 'Activating the prepared build and migrating a copy of the board data...' -ForegroundColor Cyan
    Invoke-UpgradeInstaller $install '-UsePreparedBuild'
    if ((Get-FileHash -LiteralPath (Join-Path $install '.env') -Algorithm SHA256).Hash -ne $envHash) {
      throw 'Existing .env changed unexpectedly.'
    }
  } catch {
    $failure = $_
    try {
      if ($newMoved) {
        $failedTask = Get-ScheduledTask -TaskName $serviceTaskName -ErrorAction SilentlyContinue
        if ($failedTask) { Disable-ScheduledTask -TaskName $serviceTaskName | Out-Null }
        & $stopBoard -InstallPath $install
        Assert-BoardStopped -Root $install
        Move-Item -LiteralPath $install -Destination $stage
      }
      if ($oldMoved) {
        Move-Item -LiteralPath $previous -Destination $install
        Restore-UpgradeTask $serviceTaskName $serviceXml
        Restore-UpgradeTask $watchdogTaskName $watchdogXml
        if (-not $hadFirewall) {
          $newFirewall = Get-NetFirewallRule -DisplayName $firewallRuleName -ErrorAction SilentlyContinue
          if ($newFirewall) { $newFirewall | Remove-NetFirewallRule }
        }
        Write-Host 'The previous installation and its Windows task definitions were restored.' -ForegroundColor Yellow
      } elseif ($serviceDisabled) {
        Enable-ScheduledTask -TaskName $serviceTaskName | Out-Null
      }
      if ($shutdownComplete -and $wasRunning) {
        Assert-BoardStopped -Root $install
        if ($previousTask) { Start-ScheduledTask -TaskName $serviceTaskName }
        else { & (Join-Path $install 'scripts\windows\Start-Board.ps1') }
        if ($oldMoved) { Wait-ForRestoredBoard }
      } elseif (-not $shutdownComplete -and $wasRunning) {
        Write-Warning 'Automatic restart was skipped because shutdown could not be verified. Inspect the board processes before restarting.'
      }
      if ($watchdogWasRunning -and $shutdownComplete) { Start-ScheduledTask -TaskName $watchdogTaskName }
      if ($newMoved) { Write-Host "Failed candidate and its data retained at: $stage" }
    } catch {
      Write-Warning "Automatic rollback could not finish: $($_.Exception.Message). Keep $transaction and the backup. See the Windows recovery guide."
    }
    throw $failure
  }

  Write-Host 'Upgrade complete.' -ForegroundColor Green
  Write-Host 'Existing credentials, database, uploads and content were preserved.'
  Write-Host "Rollback backup: $(Join-Path (Join-Path $install 'backups') (Split-Path $backup -Leaf))"
  Write-Host "Previous installation retained at: $previous"
} finally {
  if ($locationPushed) { Pop-Location }
  if ($locked) { $lock.ReleaseMutex() }
  $lock.Dispose()
}
