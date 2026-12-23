$ErrorActionPreference='Stop'
. ([IO.Path]::Combine($PSScriptRoot,'trusted-guard-setup.ps1'))
$u=[IO.Path]::Combine($PSHOME,'Modules','Microsoft.PowerShell.Utility','Microsoft.PowerShell.Utility.psd1')
$m=[IO.Path]::Combine($PSHOME,'Modules','Microsoft.PowerShell.Management','Microsoft.PowerShell.Management.psd1')
$uh=(Microsoft.PowerShell.Utility\Get-FileHash $u).Hash.ToLowerInvariant();$mh=(Microsoft.PowerShell.Utility\Get-FileHash $m).Hash.ToLowerInvariant()
foreach($hashes in @(@(('0'*64),$mh),@($uh,('0'*64)))){
 $before=$global:PSModuleAutoLoadingPreference;$rejected=$false
 try{$null=Initialize-TrustedGuard $hashes[0] $hashes[1]}catch{$rejected=$true}
 if(-not $rejected -or $global:PSModuleAutoLoadingPreference -ne $before){throw 'Hash rejection changed policy'}
}
$r=Initialize-TrustedGuard $uh $mh
if($r.policy -ne 'None' -or $r.modules.Count -ne 2 -or $r.pid -ne $PID){throw 'Setup not applied'}
if((Microsoft.PowerShell.Core\Get-Command Add-Type -ListImported).ImplementingType.FullName -ne 'Microsoft.PowerShell.Commands.AddTypeCommand'){throw 'Wrong dependency'}
if((@{answer=17}|ConvertTo-Json -Compress) -ne '{"answer":17}'){throw 'JSON dependency unavailable'}
if((Join-Path $PSHOME 'owned') -ne [IO.Path]::Combine($PSHOME,'owned')){throw 'Path dependency unavailable'}
$missing=Get-Command 'OwnedMissing_TrustedGuardControl' -ListImported -CommandType Cmdlet -ErrorAction SilentlyContinue
if($null -ne $missing){throw 'Missing command accepted'}
'PASS both manifest hash rejections preserve policy; exact imported dependency, JSON, path and missing-name assertions with None'
