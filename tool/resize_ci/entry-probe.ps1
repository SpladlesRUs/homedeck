param([Parameter(Mandatory)][string]$Directory,[Parameter(Mandatory)][string]$Mode,[Parameter(Mandatory)][string]$Nonce)
$ErrorActionPreference='Stop'
# Intentionally no cmdlet, module autoload, pipeline or JSON serializer in raw path.
function Raw([string]$stage){
 $path=[IO.Path]::Combine($Directory,'raw.jsonl')
 $line='{"stage":"'+$stage+'","pid":'+$PID+',"nonce":"'+$Nonce+'","ps":"'+$PSVersionTable.PSVersion.ToString()+'"}'+"`n"
 $bytes=[Text.Encoding]::UTF8.GetBytes($line)
 $f=[IO.FileStream]::new($path,[IO.FileMode]::Append,[IO.FileAccess]::Write,[IO.FileShare]::ReadWrite,4096,[IO.FileOptions]::WriteThrough)
 try{$f.Write($bytes,0,$bytes.Length);$f.Flush($true)}finally{$f.Dispose()}
}
Raw 'entered'
try{
 if($Mode -eq 'streams'){
  Raw 'before-handle-interop'
  Add-Type 'using System;using System.Runtime.InteropServices;public static class ProbeHandles{[DllImport("kernel32.dll")]public static extern IntPtr GetStdHandle(int which);[DllImport("kernel32.dll")]public static extern uint GetFileType(IntPtr h);}'
  Raw 'after-handle-interop'
  foreach($id in @(-10,-11,-12)){
   Raw ('before-handle-'+(-$id))
   $handle=[ProbeHandles]::GetStdHandle($id)
   if($handle -eq [IntPtr]::Zero){Raw ('handle-'+(-$id)+'-null')}
   elseif($handle -eq [IntPtr](-1)){Raw ('handle-'+(-$id)+'-invalid')}
   else{Raw ('handle-'+(-$id)+'-type-'+[ProbeHandles]::GetFileType($handle))}
  }
  Raw 'complete';exit 0
 }
 if($Mode -eq 'raw'){Raw 'complete';exit 0}
 if($Mode -eq 'failure'){Raw 'injected-failure';throw 'injected'}
 if($Mode -eq 'blocked'){Raw 'injected-block';$event=[Threading.ManualResetEvent]::new($false);try{$null=$event.WaitOne()}finally{$event.Dispose()};throw 'unexpected unblock'}
 if($Mode -eq 'autoload'){
  Raw 'before-joinpath';$helper=Join-Path $PSScriptRoot 'guard-receipts.ps1';Raw 'after-joinpath'
 }elseif($Mode -eq 'helpers'){$helper=[IO.Path]::Combine($PSScriptRoot,'guard-receipts.ps1')}
 else{throw 'unsupported mode'}
 Raw 'before-dot-source';. $helper;Raw 'after-dot-source'
 $events=[IO.Path]::Combine($Directory,'helper.jsonl')
 Raw 'before-json';$json=@{pid=$PID;stage='probe'}|ConvertTo-Json -Compress;Raw 'after-json'
 Raw 'before-helper';Write-GuardReceipt $events 'probe';Raw 'after-helper'
 Raw 'complete'
}catch{Raw 'failed';exit 7}
