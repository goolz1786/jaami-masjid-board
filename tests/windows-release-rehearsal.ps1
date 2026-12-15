$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'windows-stop-runner-race.ps1')
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($env:GITHUB_ACTIONS -ne 'true' -or $env:RUNNER_ENVIRONMENT -ne 'github-hosted' -or
    -not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
  throw 'Run this rehearsal only on an elevated, disposable GitHub-hosted Windows runner.'
}

$source = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
$board = Join-Path ($env:SystemDrive + '\') 'JaamiMasjidBoard'
$service = 'Jaami Masjid Display Service'
$watchdog = 'Jaami Masjid Display Watchdog'
$firewall = 'Jaami Masjid Display Board (TCP 3000)'
$env:WRANGLER_SEND_METRICS = 'false'
$env:CI = 'true'
$baselineCommit = '81869b7a47887cf5dc8e6bf19fa02d5e3323a897'
$fixtures = Join-Path $env:RUNNER_TEMP ('jaami-rehearsal-' + [Guid]::NewGuid().ToString('N'))
$releaseDir = Join-Path $env:RUNNER_TEMP 'jaami-release-candidate'
$ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$runtimeHelper = Join-Path $PSScriptRoot 'windows-release-rehearsal.mjs'
$testFailure = $env:JAAMI_REHEARSAL_SCENARIO -eq 'activation-failure'

if ((Test-Path -LiteralPath $board) -or (Test-Path -LiteralPath $releaseDir) -or
    (Get-ScheduledTask -TaskName $service,$watchdog -ErrorAction SilentlyContinue) -or
    (Get-NetFirewallRule -DisplayName $firewall -ErrorAction SilentlyContinue) -or
    (Get-NetTCPConnection -LocalPort 3000 -State Listen -ErrorAction SilentlyContinue)) {
  throw 'The rehearsal requires a clean runner with no existing installation, board task, rule or listener.'
}

function Run-Native {
  param([string]$Command, [string[]]$Arguments)
  & $Command @Arguments
  if ($LASTEXITCODE -ne 0) { throw "$Command exited with code $LASTEXITCODE." }
}

function Wait-ForBoard {
  $deadline = (Get-Date).AddSeconds(120)
  do {
    try {
      if ((Invoke-WebRequest -UseBasicParsing 'http://127.0.0.1:3000/api/state' -TimeoutSec 5).StatusCode -eq 200) { return }
    } catch { }
    Start-Sleep -Seconds 2
  } until ((Get-Date) -ge $deadline)
  throw 'The Windows task did not start a healthy board.'
}

function Get-FirewallSettings {
  $rule = Get-NetFirewallRule -DisplayName $firewall
  [ordered]@{
    Enabled = [string]$rule.Enabled
    Direction = [string]$rule.Direction
    Action = [string]$rule.Action
    Profile = [string]$rule.Profile
    LocalPort = @($rule | Get-NetFirewallPortFilter | Select-Object -ExpandProperty LocalPort)
    RemoteAddress = @($rule | Get-NetFirewallAddressFilter | Select-Object -ExpandProperty RemoteAddress)
  } | ConvertTo-Json -Compress
}

New-Item -ItemType Directory -Path $fixtures | Out-Null
try {
  Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,OSArchitecture | Format-List
  Run-Native node.exe @('--version')
  Run-Native npm.cmd @('--version')
  $candidate = (git -C $source rev-parse --short=10 HEAD)
  if ($LASTEXITCODE -ne 0) { throw 'Could not identify the candidate commit.' }
  $name = "JaamiMasjidBoard-Windows-$candidate-rehearsal"
  & (Join-Path $source 'scripts\windows\Package-Board.ps1') -Destination $fixtures -Name $name
  $zip = Join-Path $fixtures "$name.zip"
  Expand-Archive -LiteralPath $zip -DestinationPath $fixtures
  $update = Join-Path $fixtures $name

  # Build the exact extracted candidate before exercising the service cutover.
  Push-Location -LiteralPath $update
  try {
    Run-Native npm.cmd @('ci', '--include=dev', '--no-fund')
    Run-Native npm.cmd @('test')
    Run-Native npm.cmd @('run', 'build')
  } finally { Pop-Location }

  Write-Host 'Installing the previous published version as a real Windows task.'
  $oldSource = Join-Path $fixtures 'previous.zip'
  Run-Native git.exe @('-C', $source, 'archive', '--format=zip', "--output=$oldSource", $baselineCommit)
  Expand-Archive -LiteralPath $oldSource -DestinationPath $board
  @(
    'ADMIN_USERNAME=rehearsal-admin',
    'ADMIN_PASSWORD=Rehearsal-Only-Password-2026!',
    ('SESSION_SECRET=' + [Guid]::NewGuid().ToString('N') + [Guid]::NewGuid().ToString('N'))
  ) | Set-Content -LiteralPath (Join-Path $board '.env') -Encoding ascii
  Run-Native $ps @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $board 'scripts\windows\Install-Board.ps1'), '-SkipPrerequisiteInstall')
  Wait-ForBoard
  Run-Native node.exe @($runtimeHelper, 'seed', $fixtures, (Join-Path $board 'public\assets\hifz-programme.webp'))

  $previousTask = Export-ScheduledTask -TaskName $service
  $previousFirewall = Get-FirewallSettings
  $checkedFiles = @('.env', 'package-lock.json', 'dist\server\index.js')
  $previousHashes = @{}
  foreach ($path in $checkedFiles) {
    $previousHashes[$path] = (Get-FileHash -LiteralPath (Join-Path $board $path)).Hash
  }
  if ($testFailure) {
    # Mutate only this job's disposable extracted copy. The release ZIP is untouched.
    $installer = Join-Path $update 'scripts\windows\Install-Board.ps1'
    Add-Content -LiteralPath $installer -Value @'

if ($UsePreparedBuild) {
  Set-Content -LiteralPath (Join-Path $projectRoot '.board-data\synthetic-failed-activation') -Value 'keep the failed copy'
  throw 'Synthetic failure after registering and starting the board and watchdog'
}
'@
    & $ps -NoProfile -ExecutionPolicy Bypass -File (Join-Path $update 'scripts\windows\Upgrade-Board.ps1')
    if ($LASTEXITCODE -eq 0) { throw 'The synthetic activation failure was not reported.' }
    Wait-ForBoard
    Run-Native node.exe @($runtimeHelper, 'verify', $fixtures)
    foreach ($path in $checkedFiles) {
      if ((Get-FileHash -LiteralPath (Join-Path $board $path)).Hash -ne $previousHashes[$path]) {
        throw "Automatic rollback did not restore $path."
      }
    }
    if ((Export-ScheduledTask -TaskName $service) -ne $previousTask) { throw 'Automatic rollback did not restore the prior service definition.' }
    if (Get-ScheduledTask -TaskName $watchdog -ErrorAction SilentlyContinue) { throw 'Automatic rollback left a newly created watchdog task.' }
    if ((Get-FirewallSettings) -ne $previousFirewall) { throw 'Automatic rollback changed the previous firewall rule.' }
    if (Test-Path -LiteralPath (Join-Path $board '.board-data\synthetic-failed-activation')) { throw 'Failed candidate data entered the restored board.' }
    $retained = @(Get-ChildItem -LiteralPath (Split-Path $board -Parent) -Filter 'JaamiMasjidBoard-upgrade-*' -Directory)
    if ($retained.Count -ne 1 -or -not (Test-Path -LiteralPath (Join-Path $retained[0].FullName 'candidate\.board-data\synthetic-failed-activation'))) {
      throw 'Automatic rollback did not retain the failed candidate data.'
    }
    Write-Host 'PASS: Native activation failure restored the old Windows task, offline build and original data, and retained the failed candidate.'
    return
  }
  $offlineModules = Join-Path $fixtures 'previous-node-modules'
  & robocopy.exe (Join-Path $board 'node_modules') $offlineModules /E /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { throw 'Could not retain the old dependencies for offline rollback.' }

  Write-Host 'Running the actual upgrade from the extracted candidate.'
  Run-Native $ps @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $update 'scripts\windows\Upgrade-Board.ps1'), '-SkipPrerequisiteInstall')
  Wait-ForBoard
  if ((Get-ScheduledTask -TaskName $watchdog).State -ne 'Running') { throw 'Upgraded watchdog did not start.' }
  if ((Get-FileHash -LiteralPath (Join-Path $board '.env')).Hash -ne $previousHashes['.env']) {
    throw 'Upgrade changed the credential file.'
  }
  Run-Native node.exe @($runtimeHelper, 'verify', $fixtures)
  $backups = @(Get-ChildItem -LiteralPath (Join-Path $board 'backups') -Filter '*.zip')
  if ($backups.Count -ne 1) { throw 'Expected one verified rollback archive.' }
  $restore = Join-Path $fixtures 'restored-files'
  Expand-Archive -LiteralPath $backups[0].FullName -DestinationPath $restore
  foreach ($path in $checkedFiles) {
    if ((Get-FileHash -LiteralPath (Join-Path $restore $path)).Hash -ne $previousHashes[$path]) {
      throw "The rollback archive does not contain the original $path."
    }
  }

  Write-Host 'Rehearsing rollback without downloading or rebuilding the old app.'
  Stop-ScheduledTask -TaskName $watchdog
  & (Join-Path $update 'scripts\windows\Stop-UpgradeRunner.ps1') -InstallPath $board -RequireRunner
  Stop-ScheduledTask -TaskName $service
  if (Get-NetTCPConnection -LocalPort 3000 -State Listen -ErrorAction SilentlyContinue) {
    throw 'The board is still running. Rollback stopped before moving files.'
  }
  Unregister-ScheduledTask -TaskName $watchdog -Confirm:$false
  Set-Location -LiteralPath $fixtures
  $retainedCandidate = Join-Path (Split-Path $board -Parent) ('JaamiMasjidBoard-candidate-' + [Guid]::NewGuid().ToString('N'))
  Move-Item -LiteralPath $board -Destination $retainedCandidate
  New-Item -ItemType Directory -Path $board | Out-Null
  & robocopy.exe $restore $board /E /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { throw 'Could not restore the old application and data.' }
  & robocopy.exe $offlineModules (Join-Path $board 'node_modules') /E /XJ /R:1 /W:1 /NFL /NDL /NJH /NJS /NP | Out-Null
  if ($LASTEXITCODE -ge 8) { throw 'Could not restore the retained dependencies.' }
  . (Join-Path $board 'scripts\windows\Protect-BoardInstallation.ps1')
  Protect-BoardInstallation -Path $board
  Register-ScheduledTask -TaskName $service -Xml $previousTask -Force | Out-Null
  if ((Get-FirewallSettings) -ne $previousFirewall) { throw 'Rollback needs to restore changed firewall settings.' }
  Start-ScheduledTask -TaskName $service
  Wait-ForBoard
  Run-Native node.exe @($runtimeHelper, 'verify', $fixtures)
  foreach ($path in $checkedFiles) {
    if ((Get-FileHash -LiteralPath (Join-Path $board $path)).Hash -ne $previousHashes[$path]) {
      throw "Rollback failed the original-file check for $path."
    }
  }

  New-Item -ItemType Directory -Path $releaseDir | Out-Null
  Copy-Item -LiteralPath $zip -Destination $releaseDir
  $hash = (Get-FileHash -LiteralPath $zip).Hash.ToLowerInvariant()
  "$hash  $name.zip" | Set-Content -LiteralPath (Join-Path $releaseDir "$name.zip.sha256") -Encoding ascii
  Write-Host "PASS: Native Windows upgrade and rollback preserved synthetic data. Candidate SHA-256: $hash"
} catch {
  Get-ScheduledTask -TaskName $service,$watchdog -ErrorAction SilentlyContinue | Select-Object TaskName,State | Format-Table
  $logs = Join-Path $board '.board-runtime'
  if (Test-Path -LiteralPath $logs) {
    Get-ChildItem -LiteralPath $logs -Filter 'board*.log' | Sort-Object LastWriteTime -Descending |
      Select-Object -First 3 | ForEach-Object { Write-Host $_.Name; Get-Content -LiteralPath $_.FullName -Tail 25 }
  }
  throw
}
