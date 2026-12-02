function Assert-BoardSessionSecret([string]$ConfigPath) {
  if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
    throw 'The existing .env file is missing. The board was not stopped. Restore the original configuration before upgrading.'
  }
  try {
    $bytes = [IO.File]::ReadAllBytes($ConfigPath)
    if ($bytes.Length -ge 2 -and (($bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) -or ($bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF))) { throw 'Unsupported encoding' }
    $content = [IO.File]::ReadAllText($ConfigPath, [Text.UTF8Encoding]::new($false, $true))
    if ($content.Contains([char]0)) { throw 'Unsupported encoding' }
  } catch {
    throw 'The existing .env file is not readable as UTF-8. The board was not stopped. Check its encoding before upgrading.'
  }
  # Count even unsupported dotenv forms (such as colon syntax) so they cannot
  # override an otherwise valid assignment without being checked.
  $keys = @([regex]::Matches($content, '(?im)^[ \t]*(?:export[ \t]+)?SESSION_SECRET(?=[ \t=:\r\n])'))
  $entries = @([regex]::Matches($content, '(?im)^[ \t]*(?:export[ \t]+)?(SESSION_SECRET)[ \t]*=[^\r\n]*'))
  # Match Wrangler's bundled dotenv grammar, including multi-line quoted values.
  # A line that looks like a setting may actually be inside a previous value.
  $dotenvPattern = @'
(?m)^\s*(?:export\s+)?([A-Za-z0-9_.-]+)(?:\s*=\s*?|:\s+?)(\s*'(?:\\'|[^'])*'|\s*"(?:\\"|[^"])*"|\s*`(?:\\`|[^`])*`|[^#\r\n]+)?\s*(?:#.*)?$
'@
  $normalized = $content -replace "`r`n?", "`n"
  $parsed = @([regex]::Matches($normalized, $dotenvPattern) | Where-Object { $_.Groups[1].Value -ieq 'SESSION_SECRET' })
  if ($keys.Count -ne 1 -or $entries.Count -ne 1 -or $parsed.Count -ne 1) {
    throw 'The existing .env must contain exactly one SESSION_SECRET. The board was not stopped. Consult the Windows update guide before changing it.'
  }
  if ($entries[0].Groups[1].Value -cne 'SESSION_SECRET') {
    throw 'Use the exact SESSION_SECRET setting name in .env. The board was not stopped. Consult the Windows update guide.'
  }
  $value = $parsed[0].Groups[2].Value.Trim()
  if ($value.Length -gt 0 -and $value[0] -in @([char]39, [char]34, [char]96)) {
    $quote = $value[0]
    $closing = $value.IndexOf($quote, 1)
    if ($closing -lt 0 -or $value.Substring($closing + 1).Trim() -notmatch '^(?:#.*)?$') {
      throw 'The SESSION_SECRET format is not supported for automatic verification. The board was not stopped. Consult the Windows update guide.'
    }
    $value = $value.Substring(1, $closing - 1)
  } else {
    $comment = $value.IndexOf('#')
    if ($comment -ge 0) { $value = $value.Substring(0, $comment).TrimEnd() }
    if ($value.IndexOfAny([char[]]@([char]39, [char]34, [char]96)) -ge 0) {
      throw 'The SESSION_SECRET format is not supported for automatic verification. The board was not stopped. Consult the Windows update guide.'
    }
  }
  # Wrangler expands dollar expressions and processes escapes; do not guess at
  # the effective value when configuration requires those transformations.
  if ($value.Contains('$') -or $value.Contains('\')) {
    throw 'The SESSION_SECRET uses expansion or escapes that cannot be checked safely. The board was not stopped. Consult the Windows update guide.'
  }
  $trimmed = $value.Trim()
  if ($trimmed.Length -lt 32 -or $trimmed.ToLowerInvariant() -in @(
      'changeme', 'change-this-before-production', 'development-only-change-me',
      'replace-with-a-long-random-value', 'replace-with-a-unique-password')) {
    throw 'The existing SESSION_SECRET is missing, too short or a placeholder. The board was not stopped. Consult the Windows update guide before changing it.'
  }
}
