param([string]$Exe = (Join-Path $PWD 'build/windows/x64/runner/Release/homedeck.exe'))
$ErrorActionPreference='Stop'
$temp=Join-Path ([IO.Path]::GetTempPath()) ('hd-trace-synthetic-'+[guid]::NewGuid())
$oldTemp=$env:TEMP;$oldStuck=$env:HOMEDECK_TEST_TRACE_SINK_STUCK
New-Item -ItemType Directory -Path $temp | Out-Null
try {
  $env:TEMP=$temp
  foreach($stuck in '0','1') {
    $env:HOMEDECK_TEST_TRACE_SINK_STUCK=$stuck
    $process=Start-Process -FilePath $Exe -ArgumentList '--native-trace-self-test' -PassThru
    if(-not $process.WaitForExit(20000)) {
      Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue
      throw "Native trace self-test timed out (stuck=$stuck)"
    }
    $process.Refresh()
    if($process.ExitCode -ne 0) {throw "Native trace self-test failed $($process.ExitCode) (stuck=$stuck)"}
  }
  Write-Host 'PASS native normal/stuck helper, bounded backlog/shutdown, joined worker and child exit'
} finally {
  $env:TEMP=$oldTemp;$env:HOMEDECK_TEST_TRACE_SINK_STUCK=$oldStuck
  Remove-Item -Recurse -Force $temp -ErrorAction SilentlyContinue
}
