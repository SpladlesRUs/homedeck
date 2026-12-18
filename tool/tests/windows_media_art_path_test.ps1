$ErrorActionPreference = 'Stop'
$source = Join-Path (Split-Path $PSScriptRoot -Parent) 'windows_media_smoke.ps1'
$tokens = $null; $parseErrors = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($source, [ref]$tokens, [ref]$parseErrors)
if ($parseErrors.Count) { throw ($parseErrors -join "`n") }
$fn = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'GameArtDirectory' }, $true)
if (-not $fn) { throw 'GameArtDirectory not found' }
Invoke-Expression $fn.Extent.Text
$cases = Get-Content (Join-Path $PSScriptRoot '../../test/fixtures/art_identity_paths.json') -Raw | ConvertFrom-Json
$seen = @{}
foreach ($case in $cases) {
  $id = -join @($case.units | ForEach-Object { [char][int]$_ })
  $actual = (GameArtDirectory $id).Replace('\', '/')
  $expected = 'art/' + $case.relative
  if ($actual -ne $expected) { throw "Path mismatch: $($case.name)" }
  if ($seen.ContainsKey($actual)) { throw "Identity alias: $($case.name)" }
  $seen[$actual] = $true
}
Write-Host "MEDIA_ART_PATH_TEST PASS ($($cases.Count) vectors)"
