# Only for an explicitly opted-in, isolated synthetic child. No ambient paths.
function Initialize-TrustedGuard([string]$UtilityHash,[string]$ManagementHash) {
 $manifests=@()
 foreach($name in @('Microsoft.PowerShell.Utility','Microsoft.PowerShell.Management')){
  $path=[IO.Path]::Combine($PSHOME,'Modules',$name,($name+'.psd1'))
  $expected=if($name -eq 'Microsoft.PowerShell.Utility'){$UtilityHash}else{$ManagementHash}
  $file=[IO.File]::OpenRead($path);$hash=[Security.Cryptography.SHA256]::Create()
  try{$actual=[BitConverter]::ToString($hash.ComputeHash($file)).Replace('-','').ToLowerInvariant()}finally{$file.Dispose();$hash.Dispose()}
  if($actual -ne $expected){throw 'Trusted manifest hash mismatch'}
  $manifests+=@{name=$name;path=$path;hash=$actual}
 }
 foreach($entry in $manifests){
  $loaded=Microsoft.PowerShell.Core\Import-Module -Name $entry.path -PassThru -ErrorAction Stop
  if($loaded.Name -ne $entry.name -or -not [string]::Equals($loaded.Path,$entry.path,[StringComparison]::OrdinalIgnoreCase)){throw 'Unexpected trusted module'}
 }
 $global:PSModuleAutoLoadingPreference='None'
 return @{status='applied';policy=[string]$global:PSModuleAutoLoadingPreference;modules=$manifests;pid=$PID}
}
