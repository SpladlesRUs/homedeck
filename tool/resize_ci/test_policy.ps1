$ErrorActionPreference='Stop'
Add-Type -Path (Join-Path $PSScriptRoot 'MetadataResize.cs')
function Good {
 $s=New-Object ResizeMetadata.Snapshot
 $s.Identity=$true;$s.Window=$true;$s.Nonce=$true;$s.Child=$true;$s.Foreground=$true;$s.Focus=$true;$s.Bounds=$true
 $s.Width=944;$s.Height=561;$s.ChildWidth=944;$s.ChildHeight=561;$s.Dpi=96;$s.ChildDpi=96
 return $s
}
function Check($name,$expected,$a,$b,$flight=$false){
 $actual=[ResizeMetadata.Qualification]::Reject($a,$b,$flight)
 if($actual -ne $expected){throw "$name expected=$expected actual=$actual"}
 Write-Output "PASS $name $actual pixels=none"
}
Check coherent 'coherent-metadata-only' (Good) (Good)
$a=Good;$a.Foreground=$false;Check foreignForeground 'foreign-foreground' $a (Good)
$a=Good;$a.Identity=$false;Check processReuse 'identity' $a (Good)
$a=Good;$a.Window=$false;Check destroyedWindow 'stale-window' $a (Good)
$a=Good;$a.Nonce=$false;Check samePidHwndReuse 'stale-window' $a (Good)
$a=Good;$a.Child=$false;Check ambiguousChild 'ambiguous-child' $a (Good)
$a=Good;$a.Focus=$false;Check foreignFocus 'foreign-focus' $a (Good)
$a=Good;$a.Bounds=$false;Check invalidBounds 'invalid-bounds' $a (Good)
$a=Good;$a.Width=0;Check zeroBounds 'invalid-bounds' $a (Good)
$a=Good;$a.Dpi=0;Check zeroDpi 'invalid-bounds' $a (Good)
$a=Good;$a.Width=1280;$a.Height=800;$a.ChildWidth=1280;$a.ChildHeight=800
Check inFlightShrink 'in-flight-resize' $a (Good) $true
Check shrinkDuringRead 'unstable-bounds' $a (Good)
$a=Good;$a.Dpi=144;Check dpiDuringRead 'unstable-bounds' $a (Good)
$a=Good;$a.ChildWidth=1280;Check staleChild 'child-parent-mismatch' $a $a
$a=Good;$a.ChildX=1;Check misalignedChild 'child-parent-mismatch' $a $a
[ResizeMetadata.Qualification]::RequireCaptureOff('Off')
$rejected=$false;try{[ResizeMetadata.Qualification]::RequireCaptureOff('Window')}catch{$rejected=$true}
if(-not $rejected){throw 'Unqualified capture mode accepted'}
Write-Output 'PASS window-capture request rejected without backend or pixel API'
$source=Get-Content (Join-Path $PSScriptRoot 'MetadataResize.cs') -Raw
foreach($forbidden in @('CopyFromScreen','PrintWindow','BitBlt','GetDC','System.Drawing','Bitmap','GraphicsCaptureItem')){if($source.Contains($forbidden)){throw "Pixel backend present: $forbidden"}}
Write-Output 'PASS no image or desktop capture backend exists'
Write-Output 'CSharp compilation and 17 local policy/source checks PASS; no Win32 method executed'
