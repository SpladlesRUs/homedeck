$ErrorActionPreference='Stop'
$failed=$false
foreach($file in @('windows_focus_intent_probe.ps1','run_windows_focus_probe.ps1','focus_trace_acceptance.ps1','qualify_hosted.ps1')) {
 $tokens=$null;$parseErrors=$null
 [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $PSScriptRoot $file),[ref]$tokens,[ref]$parseErrors)|Out-Null
 if($parseErrors){$failed=$true;$parseErrors|Format-List}
}
if($failed){exit 1}
Write-Output 'Four PowerShell scripts syntax PASS'
