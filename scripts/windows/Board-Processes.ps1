function Get-BoardListeners {
  # Query all listeners so a system query failure cannot be confused with an empty port.
  Get-NetTCPConnection -State Listen -ErrorAction Stop | Where-Object { $_.LocalPort -eq 3000 }
}

function Test-BoardRunnerCommandLine($Process, [string]$Root) {
  if (-not $Process -or $Process.Name -ne 'powershell.exe') { return $false }
  $expectedExePath = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
  if (-not [string]::Equals($Process.ExecutablePath, $expectedExePath, [StringComparison]::OrdinalIgnoreCase)) { return $false }
  $exe = [regex]::Escape($expectedExePath)
  $expected = [regex]::Escape((Join-Path $Root 'scripts\windows\Run-Board.ps1'))
  $pattern = '(?i)^"?' + $exe + '"?\s+-NoProfile\s+(?:-NonInteractive\s+)?-ExecutionPolicy\s+Bypass\s+-File\s+(?:"' + $expected + '"|' + $expected + ')\s*$'
  return $Process.CommandLine -match $pattern
}

function Get-ManagedBoardRunner([string]$Root) {
  $pidFile = Join-Path $Root '.board-runtime\board.pid.json'
  if (-not (Test-Path -LiteralPath $pidFile)) { return $null }
  try {
    $record = Get-Content -LiteralPath $pidFile -Raw | ConvertFrom-Json
    $id = [int]$record.pid
    if ($id -le 0) { return $null }
    $process = Get-CimInstance Win32_Process -Filter "ProcessId=$id" -ErrorAction Stop
    if (-not (Test-BoardRunnerCommandLine -Process $process -Root $Root)) { return $null }
    $started = [DateTimeOffset]::Parse([string]$record.startedAt)
    $created = [DateTimeOffset]$process.CreationDate
    if ([math]::Abs(($started - $created).TotalSeconds) -gt 60) { return $null }
    return $process
  } catch { return $null }
}

function Test-BoardProcessTree([int]$ProcessId, $Runner) {
  $seen = [Collections.Generic.HashSet[int]]::new()
  $childCreated = $null
  for ($depth = 0; $depth -lt 64 -and $ProcessId -gt 0; $depth++) {
    if (-not $seen.Add($ProcessId)) { return $false }
    $node = Get-CimInstance Win32_Process -Filter "ProcessId=$ProcessId" -ErrorAction Stop
    if (-not $node -or -not $node.CreationDate) { return $false }
    $created = [DateTime]$node.CreationDate
    if ($childCreated -and $created -gt $childCreated) { return $false }
    if ($node.ProcessId -eq $Runner.ProcessId) { return $created -eq [DateTime]$Runner.CreationDate }
    $childCreated = $created
    $ProcessId = [int]$node.ParentProcessId
  }
  return $false
}

function Test-BoardListenersOwnedByRunner($Listeners, $Runner) {
  if (-not $Runner) { return $false }
  foreach ($listener in $Listeners) {
    if (-not (Test-BoardProcessTree -ProcessId ([int]$listener.OwningProcess) -Runner $Runner)) { return $false }
  }
  return $true
}

function Get-InstalledBoardProcesses([string]$Root) {
  $wrangler = Join-Path $Root 'node_modules\wrangler\'
  $runtime = (Join-Path $Root 'node_modules').TrimEnd('\') + '\'
  Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='node.exe' OR Name='workerd.exe'" -ErrorAction Stop | Where-Object {
    # Missing identity data (e.g. insufficient rights) cannot rule out a board worker.
    ($_.Name -eq 'workerd.exe' -and (-not $_.ExecutablePath -or $_.ExecutablePath.StartsWith($runtime, [StringComparison]::OrdinalIgnoreCase))) -or
    ($_.Name -eq 'node.exe' -and (-not $_.CommandLine -or $_.CommandLine.Replace('/', '\').IndexOf($wrangler, [StringComparison]::OrdinalIgnoreCase) -ge 0)) -or
    (Test-BoardRunnerCommandLine -Process $_ -Root $Root)
  }
}

function Test-InstalledBoardProcessesOwnedByRunner([string]$Root, $Runner) {
  foreach ($process in @(Get-InstalledBoardProcesses -Root $Root)) {
    if (-not $Runner -or -not (Test-BoardProcessTree -ProcessId ([int]$process.ProcessId) -Runner $Runner)) { return $false }
  }
  return $true
}

function Assert-BoardStopped([string]$Root) {
  if (@(Get-InstalledBoardProcesses -Root $Root).Count) {
    throw 'A board runner or worker still exists. Inspect its ownership before continuing.'
  }
  if (@(Get-BoardListeners).Count) { throw 'Port 3000 is still occupied. Inspect its owner before continuing.' }
}
