$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$fixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ('jaami-upgrade-test-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $fixtureRoot | Out-Null

# Simulate service operations; never touch the real Windows task or firewall.
function Get-ScheduledTask {
  param($TaskName, $ErrorAction)
  if ($global:jaamiUpgradeScenario -in @('precopy-backup-failure', 'unsafe-orphan')) { return [pscustomobject]@{ TaskName=$TaskName; State='Running' } }
  return $null
}
function Stop-ScheduledTask {
  param($TaskName, $ErrorAction)
  $global:jaamiUpgradeStops.Add($TaskName)
  if ($TaskName -eq 'Jaami Masjid Display Service') { $global:jaamiServiceStopped = $true }
  if ($TaskName -eq 'Jaami Masjid Display Service' -and $global:jaamiUpgradeScenario -eq 'managed-stop-order' -and -not $global:jaamiTreeStopped) {
    throw 'The scheduled task was stopped before its managed process tree.'
  }
}
function Start-ScheduledTask { param($TaskName, $ErrorAction) if ($null -ne $global:jaamiUpgradeStarts) { $global:jaamiUpgradeStarts.Add($TaskName) } }
function Get-NetTCPConnection { param($LocalPort, $State, $ErrorAction) return $null }
function Assert-Equal($actual, $expected, [string]$message) { if ($actual -ne $expected) { throw $message } }

try {
  $databaseEntry = '.board-data/v3/d1/miniflare-D1DatabaseObject/existing.sqlite'
  $clientEntry = 'dist/client/assets/board.js'
  $rollbackCases = [ordered]@{
    'missing-lockfile' = 'package-lock.json'
    'empty-lockfile' = 'package-lock.json'
    'missing-config' = '.env'
    'missing-server-entry' = 'dist/server/index.js'
    'empty-server-entry' = 'dist/server/index.js'
    'missing-client-bundle' = $clientEntry
    'empty-client-bundle' = $clientEntry
    'missing-database' = $databaseEntry
    'empty-database' = $databaseEntry
  }
  foreach ($scenario in (@($rollbackCases.Keys) + @('success', 'installer-failure', 'precopy-backup-failure', 'managed-stop-order', 'unsafe-orphan'))) {
    $global:jaamiUpgradeScenario = $scenario
    $global:jaamiUpgradeStarts = [Collections.Generic.List[string]]::new()
    $global:jaamiUpgradeStops = [Collections.Generic.List[string]]::new()
    $global:jaamiTreeStopped = $false
    $global:jaamiServiceStopped = $false
    $scenarioRoot = Join-Path $fixtureRoot $scenario
    $install = Join-Path $scenarioRoot 'installed'
    $source = Join-Path $scenarioRoot 'update'
    foreach ($folder in @($install, $source)) {
      New-Item -ItemType Directory -Path (Join-Path $folder 'scripts\windows'), (Join-Path $folder '.board-data'), (Join-Path $folder 'uploads') -Force | Out-Null
      [IO.File]::WriteAllText((Join-Path $folder 'package.json'), '{"name":"test-board"}')
    }
    [IO.File]::WriteAllText((Join-Path $install '.env'), 'ADMIN_PASSWORD=existing-test-password')
    foreach ($dir in @('dist/server', 'dist/client/assets', '.board-data/v3/d1/miniflare-D1DatabaseObject', '.board-data/v3/r2')) {
      New-Item -ItemType Directory -Path (Join-Path $install $dir) -Force | Out-Null
    }
    [IO.File]::WriteAllText((Join-Path $install 'package-lock.json'), '{"lockfileVersion":3,"packages":{"":{"name":"test-board"}}}')
    [IO.File]::WriteAllText((Join-Path $install 'dist/server/index.js'), 'export default {};')
    [IO.File]::WriteAllText((Join-Path $install $clientEntry), 'console.log("board");')
    [IO.File]::WriteAllText((Join-Path $install 'dist/client/favicon.svg'), '<svg/>')
    [IO.File]::WriteAllText((Join-Path $install $databaseEntry), 'existing notices, users and schedules')
    [IO.File]::WriteAllText((Join-Path $install '.board-data/v3/d1/miniflare-D1DatabaseObject/metadata.sqlite'), 'D1 runtime metadata without notices')
    [IO.File]::WriteAllText((Join-Path $install '.board-data/v3/r2/media.sqlite'), 'unrelated media database')
    [IO.File]::WriteAllText((Join-Path $install '.board-data\hidden-blob'), 'existing uploaded blob')
    (Get-Item -LiteralPath (Join-Path $install '.board-data\hidden-blob') -Force).Attributes = [IO.FileAttributes]::Hidden
    [IO.File]::WriteAllText((Join-Path $install 'uploads\poster.pdf'), 'existing uploaded poster')
    [IO.File]::WriteAllText((Join-Path $install 'app-marker.txt'), 'previous app')
    [IO.File]::WriteAllText((Join-Path $install 'scripts\windows\Stop-Board.ps1'), 'return')
    [IO.File]::WriteAllText((Join-Path $source '.env'), 'ADMIN_PASSWORD=must-not-replace')
    New-Item -ItemType Directory -Path (Split-Path (Join-Path $source $databaseEntry)) -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $source $databaseEntry), 'must-not-replace')
    [IO.File]::WriteAllText((Join-Path $source 'uploads\poster.pdf'), 'must-not-replace')
    [IO.File]::WriteAllText((Join-Path $source 'app-marker.txt'), 'updated app')
    New-Item -ItemType Directory -Path (Join-Path $source 'app\api\media') -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $source 'app\api\media\route.ts'), 'application media route')
    $installer = if ($scenario -eq 'installer-failure') { 'exit 12' } else { 'exit 0' }
    [IO.File]::WriteAllText((Join-Path $source 'scripts\windows\Install-Board.ps1'), $installer)
    # ACL policy is tested separately; this fixture exercises preservation in TEMP.
    [IO.File]::WriteAllText((Join-Path $source 'scripts\windows\Protect-BoardInstallation.ps1'), 'function Assert-BoardInstallPath { param($Path) }')
    [IO.File]::WriteAllText((Join-Path $source 'scripts\windows\Stop-UpgradeRunner.ps1'), 'param($InstallPath) $global:jaamiTreeStopped = $true')
    if ($scenario -eq 'unsafe-orphan') { [IO.File]::WriteAllText((Join-Path $source 'scripts\windows\Stop-UpgradeRunner.ps1'), 'param($InstallPath) throw "Synthetic unexpected board process"') }
    Copy-Item -LiteralPath (Join-Path $root 'scripts\windows\Backup-Board.ps1'), (Join-Path $root 'scripts\windows\Board-Archive.ps1') -Destination (Join-Path $source 'scripts\windows')
    if ($scenario -eq 'precopy-backup-failure') { [IO.File]::WriteAllText((Join-Path $source 'scripts\windows\Backup-Board.ps1'), 'throw "Synthetic backup failure"') }

    # Change only the elevation check in the test copy. Execute all original
    # validation, backup, copy, installer exit handling and error paths.
    $original = Get-Content -LiteralPath (Join-Path $root 'scripts\windows\Upgrade-Board.ps1') -Raw
    $tokens = $null; $errors = $null
    $ast = [Management.Automation.Language.Parser]::ParseInput($original, [ref]$tokens, [ref]$errors)
    $admin = $ast.Find({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq 'Test-Administrator' }, $true)
    $testScript = $original.Substring(0, $admin.Extent.StartOffset) + 'function Test-Administrator { return $true }' + $original.Substring($admin.Extent.EndOffset)
    $scriptPath = Join-Path $source 'scripts\windows\Upgrade-Board.ps1'
    [IO.File]::WriteAllText($scriptPath, $testScript)
    if ($rollbackCases.Contains($scenario)) {
      $invalidFile = Join-Path $install $rollbackCases[$scenario]
      if ($scenario.StartsWith('empty-')) { [IO.File]::WriteAllText($invalidFile, '') }
      else { Remove-Item -LiteralPath $invalidFile }
    }
    $failed = $false
    try { & $scriptPath -InstallPath $install -SourcePath $source } catch { $failed = $true }
    Assert-Equal $failed ($scenario -notin @('success', 'managed-stop-order')) "$scenario returned the wrong success/failure result."
    if ($rollbackCases.Contains($scenario)) {
      Assert-Equal $global:jaamiUpgradeStops.Count 0 "$scenario stopped a scheduled task."
      Assert-Equal $global:jaamiTreeStopped $false "$scenario stopped the runner."
      Assert-Equal $global:jaamiUpgradeStarts.Count 0 "$scenario restarted a scheduled task."
      Assert-Equal (Test-Path -LiteralPath (Join-Path $install 'backups')) $false "$scenario attempted a backup."
      Assert-Equal ([IO.File]::ReadAllText((Join-Path $install 'app-marker.txt'))) 'previous app' "$scenario changed the installed app."
      Write-Host "PASS: $scenario is rejected before shutdown or backup."
      continue
    }
    if ($scenario -eq 'managed-stop-order' -and -not $global:jaamiTreeStopped) { throw 'The upgrade did not stop the managed process tree before the scheduled task.' }
    Assert-Equal ([IO.File]::ReadAllText((Join-Path $install $databaseEntry))) 'existing notices, users and schedules' "$scenario changed the database."
    Assert-Equal ([IO.File]::ReadAllText((Join-Path $install 'uploads\poster.pdf'))) 'existing uploaded poster' "$scenario changed uploads."
    if ($scenario -in @('precopy-backup-failure', 'unsafe-orphan')) {
      Assert-Equal ([IO.File]::ReadAllText((Join-Path $install 'app-marker.txt'))) 'previous app' 'Missing credentials must stop before copying.'
      if ($scenario -eq 'precopy-backup-failure') {
        Assert-Equal ($global:jaamiUpgradeStarts -join '|') 'Jaami Masjid Display Service|Jaami Masjid Display Watchdog' 'A pre-copy failure must restart both previously running tasks.'
        Write-Host 'PASS: a pre-copy failure restores the prior board and watchdog tasks.'
      }
      if ($scenario -eq 'unsafe-orphan') {
        if ($global:jaamiServiceStopped) { throw 'An unexpected process must not stop the running board task.' }
        Write-Host 'PASS: unexpected board processes abort before stopping the service or replacing files.'
      }
      continue
    }
    Assert-Equal ([IO.File]::ReadAllText((Join-Path $install '.env'))) 'ADMIN_PASSWORD=existing-test-password' "$scenario replaced credentials."
    Assert-Equal ([IO.File]::ReadAllText((Join-Path $install 'app-marker.txt'))) 'updated app' 'Application update was not copied.'
    Assert-Equal ([IO.File]::ReadAllText((Join-Path $install 'app\api\media\route.ts'))) 'application media route' 'Root upload exclusions must not omit application media routes.'
    $backup = @(Get-ChildItem -LiteralPath (Join-Path $install 'backups') -Filter '*.zip')
    Assert-Equal $backup.Count 1 'Expected exactly one rollback backup.'
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $zip = [IO.Compression.ZipFile]::OpenRead($backup[0].FullName)
    try {
      foreach ($entry in @('.env', 'package-lock.json', 'dist/server/index.js', $clientEntry, $databaseEntry, '.board-data/hidden-blob', 'uploads/poster.pdf', 'app-marker.txt')) {
        if (-not $zip.GetEntry($entry)) { throw "Backup missing $entry" }
      }
      $reader = [IO.StreamReader]::new($zip.GetEntry('app-marker.txt').Open())
      try { Assert-Equal $reader.ReadToEnd() 'previous app' 'Backup did not preserve the previous application.' } finally { $reader.Dispose() }
    } finally { $zip.Dispose() }
    Write-Host "PASS: $scenario retains credentials, database, hidden blobs, uploads and a rollback snapshot."
  }
} finally {
  $resolved = (Resolve-Path -LiteralPath $fixtureRoot).Path
  $temporaryRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\'
  if (-not $resolved.StartsWith($temporaryRoot, [StringComparison]::OrdinalIgnoreCase) -or (Split-Path $resolved -Leaf) -notlike 'jaami-upgrade-test-*') { throw 'Unsafe test cleanup path.' }
  Remove-Item -LiteralPath $resolved -Recurse -Force
}
