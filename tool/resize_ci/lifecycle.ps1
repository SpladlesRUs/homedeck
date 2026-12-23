function New-OwnedRecord($Process,[string]$Exe,[string]$Hash){
 return [pscustomobject]@{Process=$Process;Pid=$Process.Id;Ticks=$Process.StartTime.ToUniversalTime().Ticks;Exe=[IO.Path]::GetFullPath($Exe);Hash=$Hash}
}
function Assert-Owned($Record){
 if(-not $Record -or $Record.Process.HasExited -or $Record.Process.Id -ne $Record.Pid -or $Record.Process.StartTime.ToUniversalTime().Ticks -ne $Record.Ticks){throw 'Owned lifetime mismatch'}
 if(-not [string]::Equals($Record.Process.MainModule.FileName,$Record.Exe,[StringComparison]::OrdinalIgnoreCase)){throw 'Owned executable mismatch'}
 if((Get-FileHash $Record.Exe).Hash -ne $Record.Hash){throw 'Owned binary changed'}
}
function Stop-Owned($Record){
 if($Record.Process.HasExited){return}
 Assert-Owned $Record
 if([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT){[void]$Record.Process.CloseMainWindow()}
 if(-not $Record.Process.WaitForExit(5000)){Assert-Owned $Record;$Record.Process.Kill();if(-not $Record.Process.WaitForExit(5000)){throw 'Owned teardown timeout'}}
}
function Wait-OwnedClient($Process,[int]$Milliseconds){
 if(-not $Process.WaitForExit($Milliseconds)){$Process.Kill();if(-not $Process.WaitForExit(5000)){throw 'Client teardown timeout'};throw 'Client deadline exceeded'}
 if($Process.ExitCode -ne 0){throw 'Client qualification failed'}
}
function Set-IsolatedChildEnvironment($Info){
 $Info.EnvironmentVariables.Clear()
 foreach($name in @('SystemRoot','WINDIR','SystemDrive','COMSPEC','PATH','PATHEXT','TEMP','TMP','APPDATA','LOCALAPPDATA','USERPROFILE','HOMEDRIVE','HOMEPATH','PROGRAMDATA','PROGRAMFILES','PROGRAMFILES(X86)','OS','PROCESSOR_ARCHITECTURE','NUMBER_OF_PROCESSORS','DOTNET_ROOT','DOTNET_ROOT_ARM64','DOTNET_ROOT_X64')){
  $value=[Environment]::GetEnvironmentVariable($name);if($null -ne $value){$Info.EnvironmentVariables[$name]=$value}
 }
}
