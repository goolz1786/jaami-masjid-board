$ErrorActionPreference = 'Stop'
$previousLocation = Get-Location
$root = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$fixture = Join-Path ([IO.Path]::GetTempPath()) ('jaami-install-config-test-' + [Guid]::NewGuid().ToString('N'))
try {
  $scripts = Join-Path $fixture 'scripts\windows'
  New-Item -ItemType Directory -Path $scripts, (Join-Path $fixture '.board-data') -Force | Out-Null
  Copy-Item -LiteralPath (Join-Path $root 'scripts\windows\Test-BoardSessionSecret.ps1') -Destination $scripts
  [IO.File]::WriteAllText((Join-Path $scripts 'Protect-BoardInstallation.ps1'), 'function Assert-BoardInstallPath { param($Path) }')
  [IO.File]::WriteAllText((Join-Path $scripts 'Stop-Board.ps1'), 'Set-Content -LiteralPath (Join-Path $PSScriptRoot "stop-called") -Value "called"; throw "Fixture stop called"')

  # Replace only the machine prerequisites so the real installer control flow
  # runs against disposable data without touching a Windows service.
  $original = Get-Content -LiteralPath (Join-Path $root 'scripts\windows\Install-Board.ps1') -Raw
  $tokens = $null; $errors = $null
  $ast = [Management.Automation.Language.Parser]::ParseInput($original, [ref]$tokens, [ref]$errors)
  $functions = @($ast.FindAll({ param($node) $node -is [Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -in @('Test-Administrator', 'Test-CompatibleNode') }, $true) | Sort-Object { $_.Extent.StartOffset } -Descending)
  if ($functions.Count -ne 2) { throw 'Installer prerequisite functions were not found.' }
  foreach ($function in $functions) {
    $original = $original.Substring(0, $function.Extent.StartOffset) + "function $($function.Name) { return `$true }" + $original.Substring($function.Extent.EndOffset)
  }
  $installer = Join-Path $scripts 'Install-Board.ps1'
  [IO.File]::WriteAllText($installer, $original)

  foreach ($scenario in @('missing', 'invalid', 'valid')) {
    $config = Join-Path $fixture '.env'
    $marker = Join-Path $scripts 'stop-called'
    if (Test-Path -LiteralPath $config) { Remove-Item -LiteralPath $config }
    if (Test-Path -LiteralPath $marker) { Remove-Item -LiteralPath $marker }
    if ($scenario -eq 'invalid') { [IO.File]::WriteAllText($config, 'SESSION_SECRET=short') }
    if ($scenario -eq 'valid') { [IO.File]::WriteAllText($config, 'SESSION_SECRET=existing-random-session-secret-0123456789') }
    $message = ''
    try { & $installer -SkipPrerequisiteInstall } catch { $message = $_.Exception.Message }
    if ($scenario -eq 'valid') {
      if ($message -ne 'Fixture stop called' -or -not (Test-Path -LiteralPath $marker)) { throw 'Valid configuration did not reach the normal stop step.' }
    } else {
      if ($message -notmatch 'board was not stopped' -or (Test-Path -LiteralPath $marker)) { throw "$scenario configuration did not stop before service shutdown: $message" }
    }
    Write-Host "PASS: direct installer $scenario configuration follows the expected path."
  }
} finally {
  Set-Location -LiteralPath $previousLocation.Path
  if (Test-Path -LiteralPath $fixture) {
    $resolved = (Resolve-Path -LiteralPath $fixture).Path
    $tempRoot = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\'
    if (-not $resolved.StartsWith($tempRoot, [StringComparison]::OrdinalIgnoreCase) -or (Split-Path $resolved -Leaf) -notlike 'jaami-install-config-test-*') { throw 'Unsafe test cleanup path.' }
    Remove-Item -LiteralPath $resolved -Recurse -Force
  }
}
