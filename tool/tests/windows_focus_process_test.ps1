# Controlled ownership/exit contract, never starts or stops a process.
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot '../windows_focus_counter.ps1')
$path = Join-Path $PSScriptRoot '../windows_library_launch_focus_smoke.ps1'
$e = $null; $t = $null
$ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$t, [ref]$e)
if ($e.Count) { throw 'Fixture script failed parsing' }
$node = $ast.Find({ param($n) $n -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $n.Name -eq 'Owned-CounterProcesses' }, $true)
. ([scriptblock]::Create($node.Extent.Text))
Add-Type -TypeDefinition 'public static class HdPage { public static string LongPath(string p) { return p.Replace("RUNNER~1", "Runner"); } }'
function Require($ok, $message) { if (-not $ok) { throw $message } }
function Log($message) {}
function Get-ChildItem { [CmdletBinding()]param($Path, $Filter, [switch]$Recurse) [pscustomobject]@{ FullName='owned-counter-log' } }
function Get-Content { [CmdletBinding()]param($LiteralPath) 'started pid=101' }
function Get-Process { [CmdletBinding()]param($Id) if ($Id -eq 101) { $script:counterProcess } }
$fixtureRoot = 'C:\Users\Runner\Temp\owned'
$seenCounterPids = @{}
$script:counterProcess = [pscustomobject]@{ Id=101; HasExited=$false; Path='C:\Users\RUNNER~1\Temp\owned\Fixture01\FocusCounter.exe' }
Require (-not $counterProcess.Path.StartsWith($fixtureRoot)) 'Synthetic data did not reproduce legacy prefix miss'
Require (@(Owned-CounterProcesses).Count -eq 1) 'Live short-path counter falsely reported exited'
$counterProcess.Path = 'c:\USERS\Runner\Temp\OWNED\Fixture01\FocusCounter.exe'
Require (@(Owned-CounterProcesses).Count -eq 1) 'Case variant falsely reported exited'
$counterProcess.HasExited = $true
Require (@(Owned-CounterProcesses).Count -eq 0) 'Exited process retained'
$counterProcess.HasExited = $false; $counterProcess.Path = 'C:\Other\FocusCounter.exe'
Require (@(Owned-CounterProcesses).Count -eq 0) 'Reused PID outside the owned root accepted'
$counterProcess.Path = $null
$rejected = $false
try { Owned-CounterProcesses | Out-Null } catch { $rejected = $true }
Require $rejected 'Unreadable live process image was treated as exited'
Write-Host 'FOCUS_PROCESS_TEST PASS (6 controlled cases; no process or Win32 execution)'
