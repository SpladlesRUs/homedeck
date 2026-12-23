$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot 'guard-receipts.ps1')
$dir=Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString());New-Item -ItemType Directory $dir|Out-Null
try{
 foreach($mode in @('exited','live','drain-error','dispose-error')){
  $f=[pscustomobject]@{Mode=$mode;ExitCode=7;WaitArg=0;DrainArg=0;Disposed=$false}
  $f|Add-Member ScriptMethod Wait {param($ms);$this.WaitArg=$ms;return $this.Mode -eq 'exited'}
  $f|Add-Member ScriptMethod StopAndDrain {param($ms);$this.DrainArg=$ms;if($this.Mode -eq 'drain-error'){throw 'secret'};return $true}
  $f|Add-Member ScriptMethod Dispose {$this.Disposed=$true;if($this.Mode -eq 'dispose-error'){throw 'secret'}}
  $r=[ordered]@{setup_error=@{phase='injected'}}
  Wait-GuardTarget $f $r (Join-Path $dir ($mode+'.jsonl'));Stop-GuardClient $f $r ''
  if($f.WaitArg -ne 20000 -or $f.DrainArg -ne 5000 -or -not $f.Disposed -or -not $r.setup_error){throw 'contract'}
  if(($r|ConvertTo-Json -Depth 8).Contains('secret')){throw 'raw error leak'}
  "PASS $mode after setup failure retains wait, exit state, independent cleanup and redacted errors"
 }
}finally{Remove-Item $dir -Recurse -Force}
