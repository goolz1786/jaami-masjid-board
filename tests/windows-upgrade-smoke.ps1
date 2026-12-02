$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$fixtureRoot = Join-Path ([IO.Path]::GetTempPath()) ('jaami-upgrade-test-' + [Guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $fixtureRoot | Out-Null

# Simulate service operations; never touch the real Windows task or firewall.
function Get-ScheduledTask {
  param($TaskName, $ErrorAction)
  if ($global:jaamiUpgradeScenario -in @('precopy-backup-failure', 'unsafe-orphan', 'build-failure', 'installer-failure')) { return [pscustomobject]@{ TaskName=$TaskName; State='Running'; Principal=[pscustomobject]@{ LogonType='ServiceAccount' } } }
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
function Disable-ScheduledTask { param($TaskName) }
function Enable-ScheduledTask { param($TaskName) }
function Export-ScheduledTask { param($TaskName) return "<Task>$TaskName</Task>" }
function Register-ScheduledTask { param($TaskName, $Xml, [switch]$Force) $global:jaamiRestoredTasks.Add($TaskName) }
function Get-NetFirewallRule { param($DisplayName, $ErrorAction) return $null }
function Invoke-WebRequest { param([switch]$UseBasicParsing, $Uri, $TimeoutSec) return [pscustomobject]@{ StatusCode=200 } }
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
  $invalidSecrets = [ordered]@{
    'missing-session-secret' = 'ADMIN_PASSWORD=existing-test-password'
    'short-session-secret' = "ADMIN_PASSWORD=existing-test-password`nSESSION_SECRET=short"
    'placeholder-session-secret' = "ADMIN_PASSWORD=existing-test-password`nSESSION_SECRET=replace-with-a-long-random-value"
    'duplicate-session-secret' = "ADMIN_PASSWORD=existing-test-password`nSESSION_SECRET=one-secret-long-enough-to-pass-validation`nSESSION_SECRET=another-secret-long-enough-to-pass-validation"
    'mixed-case-duplicate-secret' = "SESSION_SECRET=one-secret-long-enough-to-pass-validation`nsession_secret=another-secret-long-enough-to-pass-validation"
    'colon-duplicate-secret' = "SESSION_SECRET=one-secret-long-enough-to-pass-validation`nSESSION_SECRET: short"
    'multiline-duplicate-secret' = "SESSION_SECRET=one-secret-long-enough-to-pass-validation`nSESSION_SECRET`n=short"
    'secret-inside-multiline-value' = "ADMIN_PASSWORD=`"line one`nSESSION_SECRET=not-a-real-secret-long-enough-to-pass`nline three`""
    'lowercase-session-secret' = 'session_secret=existing-random-session-secret-0123456789'
    'expanded-session-secret' = 'SESSION_SECRET=$SOME_EXTERNAL_VALUE'
    'malformed-quoted-secret' = 'SESSION_SECRET="an-unclosed-session-secret-longer-than-32-characters'
    'escaped-session-secret' = 'SESSION_SECRET=a-long-existing-secret-with-a-backslash\inside-it'
    'utf16-session-secret' = 'SESSION_SECRET=existing-random-session-secret-0123456789'
  }
  foreach ($scenario in (@($rollbackCases.Keys) + @($invalidSecrets.Keys) + @('config-changed-during-build', 'success', 'quoted-secret', 'build-failure', 'installer-failure', 'precopy-backup-failure', 'managed-stop-order', 'unsafe-orphan'))) {
    $global:jaamiUpgradeScenario = $scenario
    $global:jaamiUpgradeStarts = [Collections.Generic.List[string]]::new()
    $global:jaamiUpgradeStops = [Collections.Generic.List[string]]::new()
    $global:jaamiRestoredTasks = [Collections.Generic.List[string]]::new()
    $global:jaamiTreeStopped = $false
    $global:jaamiServiceStopped = $false
    $scenarioRoot = Join-Path $fixtureRoot $scenario
    $install = Join-Path $scenarioRoot 'installed'
    $source = Join-Path $scenarioRoot 'update'
    foreach ($folder in @($install, $source)) {
      New-Item -ItemType Directory -Path (Join-Path $folder 'scripts\windows'), (Join-Path $folder '.board-data'), (Join-Path $folder 'uploads') -Force | Out-Null
      [IO.File]::WriteAllText((Join-Path $folder 'package.json'), '{"name":"test-board"}')
    }
    $config = "ADMIN_PASSWORD=existing-test-password`nSESSION_SECRET=existing-random-session-secret-0123456789"
    if ($invalidSecrets.Contains($scenario)) { $config = $invalidSecrets[$scenario] }
    if ($scenario -eq 'quoted-secret') { $config = "ADMIN_PASSWORD=existing-test-password`nSESSION_SECRET='existing-random-session-secret-0123456789'" }
    if ($scenario -eq 'utf16-session-secret') {
      [IO.File]::WriteAllText((Join-Path $install '.env'), $config, [Text.Encoding]::Unicode)
    } else {
      [IO.File]::WriteAllText((Join-Path $install '.env'), $config)
    }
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
    $installer = @'
param([switch]$PrepareOnly, [switch]$UsePreparedBuild, [switch]$SkipPrerequisiteInstall)
$ErrorActionPreference = 'Stop'
$project = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
if ($PrepareOnly) {
  if (Test-Path (Join-Path $project 'fail-build')) { exit 12 }
  $mutation = Join-Path $project 'mutate-config'
  if (Test-Path -LiteralPath $mutation) {
    $configPath = [IO.File]::ReadAllText($mutation)
    [IO.File]::WriteAllText($configPath, 'SESSION_SECRET=short')
  }
  New-Item -ItemType Directory (Join-Path $project 'dist'), (Join-Path $project 'node_modules') | Out-Null
  Set-Content -LiteralPath (Join-Path $project 'dist\prepared') -Value 'Prepared in the staging directory'
  exit 0
}
if (-not $UsePreparedBuild -or -not (Test-Path (Join-Path $project 'dist\prepared'))) { exit 27 }
if (Test-Path (Join-Path $project 'fail-activation')) {
  Set-Content -LiteralPath (Join-Path $project '.board-data\migration-marker') -Value 'Failed candidate data'
  exit 12
}
exit 0
'@
    [IO.File]::WriteAllText((Join-Path $source 'scripts\windows\Install-Board.ps1'), $installer)
    if ($scenario -eq 'build-failure') { New-Item -ItemType File (Join-Path $source 'fail-build') | Out-Null }
    if ($scenario -eq 'config-changed-during-build') { [IO.File]::WriteAllText((Join-Path $source 'mutate-config'), (Join-Path $install '.env')) }
    if ($scenario -eq 'installer-failure') { New-Item -ItemType File (Join-Path $source 'fail-activation') | Out-Null }
    # ACL policy is tested separately; this fixture exercises preservation in TEMP.
    [IO.File]::WriteAllText((Join-Path $source 'scripts\windows\Protect-BoardInstallation.ps1'), 'function Assert-BoardInstallPath { param($Path) }; function New-BoardDirectoryAcl { Get-Acl -LiteralPath $install }; function Get-BoardInstallationItems { param($Path) }')
    [IO.File]::WriteAllText((Join-Path $source 'scripts\windows\Stop-UpgradeRunner.ps1'), 'param($InstallPath) $global:jaamiTreeStopped = $true')
    $stopFixture = @'
param($InstallPath)
if ($global:jaamiUpgradeScenario -eq 'unsafe-orphan') { throw 'Synthetic unexpected board process' }
$global:jaamiTreeStopped = $true
Stop-ScheduledTask -TaskName 'Jaami Masjid Display Service'
'@
    [IO.File]::WriteAllText((Join-Path $source 'scripts\windows\Stop-Board.ps1'), $stopFixture)
    [IO.File]::WriteAllText((Join-Path $source 'scripts\windows\Board-Processes.ps1'), 'function Assert-BoardStopped { param($Root) }; function Get-BoardListeners {}')
    Copy-Item -LiteralPath (Join-Path $root 'scripts\windows\Backup-Board.ps1'), (Join-Path $root 'scripts\windows\Board-Archive.ps1') -Destination (Join-Path $source 'scripts\windows')
    Copy-Item -LiteralPath (Join-Path $root 'scripts\windows\Test-BoardSessionSecret.ps1') -Destination (Join-Path $source 'scripts\windows')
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
    try { & $scriptPath -InstallPath $install -SourcePath $source } catch {
      if ($scenario -in @('success', 'quoted-secret', 'managed-stop-order')) { throw }
      $failed = $true
    }
    Assert-Equal $failed ($scenario -notin @('success', 'quoted-secret', 'managed-stop-order')) "$scenario returned the wrong success/failure result."
    if ($rollbackCases.Contains($scenario) -or $invalidSecrets.Contains($scenario) -or $scenario -in @('build-failure', 'config-changed-during-build')) {
      Assert-Equal $global:jaamiUpgradeStops.Count 0 "$scenario stopped a scheduled task."
      Assert-Equal $global:jaamiTreeStopped $false "$scenario stopped the runner."
      Assert-Equal $global:jaamiUpgradeStarts.Count 0 "$scenario restarted a scheduled task."
      Assert-Equal (Test-Path -LiteralPath (Join-Path $install 'backups')) $false "$scenario attempted a backup."
      Assert-Equal ([IO.File]::ReadAllText((Join-Path $install 'app-marker.txt'))) 'previous app' "$scenario changed the installed app."
      if ($invalidSecrets.Contains($scenario)) {
        Assert-Equal ([IO.File]::ReadAllText((Join-Path $install '.env'))) $config "$scenario changed the original configuration."
      }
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
    Assert-Equal ([IO.File]::ReadAllText((Join-Path $install '.env'))) $config "$scenario replaced credentials."
    if ($scenario -eq 'installer-failure') {
      Assert-Equal ([IO.File]::ReadAllText((Join-Path $install 'app-marker.txt'))) 'previous app' 'Rollback did not restore the previous app.'
      Assert-Equal (Test-Path -LiteralPath (Join-Path $install '.board-data\migration-marker')) $false 'Rollback included failed candidate data.'
      Assert-Equal $global:jaamiRestoredTasks.Count 2 'Rollback did not restore both task definitions.'
      Assert-Equal ($global:jaamiUpgradeStarts -join '|') 'Jaami Masjid Display Service|Jaami Masjid Display Watchdog' 'Rollback did not restart the previously running tasks.'
      $retained = @(Get-ChildItem -LiteralPath $scenarioRoot -Filter 'JaamiMasjidBoard-upgrade-*' -Directory)
      Assert-Equal (Test-Path -LiteralPath (Join-Path $retained[0].FullName 'candidate\.board-data\migration-marker')) $true 'Failed candidate data was not retained separately.'
    } else {
      Assert-Equal ([IO.File]::ReadAllText((Join-Path $install 'app-marker.txt'))) 'updated app' 'Application update was not copied.'
      Assert-Equal ([IO.File]::ReadAllText((Join-Path $install 'app\api\media\route.ts'))) 'application media route' 'Root upload exclusions must not omit application media routes.'
    }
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
