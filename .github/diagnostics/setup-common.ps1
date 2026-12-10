function Need-Sdk([bool]$Value,$Message){if(!$Value){throw ('SDK_SETUP_REFUSED: '+$Message)}}
function Sdk-Hash($Path){(Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()}
function Sdk-Equal($A,$B){return ($A -is [string] -and $B -is [string] -and [string]::Equals($A,$B,[StringComparison]::Ordinal))}
function Verify-SdkArchive($Path,$Digest){
 Need-Sdk ($Digest -is [string] -and $Digest -cmatch '\A[a-f0-9]{64}\z') 'Canonical archive digest required'
 Need-Sdk (Sdk-Equal (Sdk-Hash $Path) $Digest) 'Actual SDK archive SHA256 differs'
}
function Verify-SdkZip($Path){
 $archive=[IO.Compression.ZipFile]::OpenRead($Path)
 try{
  $names=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
  foreach($entry in $archive.Entries){
   $name=$entry.FullName;$canonical=$name.TrimEnd('/')
   Need-Sdk ($canonical -is [string] -and ![string]::IsNullOrWhiteSpace($canonical) -and ![IO.Path]::IsPathRooted($canonical) -and $canonical -cnotmatch '(^|/)\.{1,2}(/|$)|[:\\\x00-\x1f]' -and ($canonical -ceq 'flutter' -or $canonical.StartsWith('flutter/',[StringComparison]::Ordinal)) -and $names.Add($canonical)) 'Unsafe/duplicate SDK ZIP entry'
   Need-Sdk ((($entry.ExternalAttributes -shr 16) -band 0xf000) -ne 0xa000) 'SDK ZIP symlink refused'
  }
  Need-Sdk ($names.Count -gt 0) 'Empty SDK archive refused'
  return $names.Count
 }finally{$archive.Dispose()}
}
function Expand-OwnedSdk($Archive,$Destination){
 Need-Sdk (!(Test-Path -LiteralPath $Destination)) 'Fresh extraction destination required'
 $count=Verify-SdkZip $Archive
 Expand-Archive -LiteralPath $Archive -DestinationPath $Destination -ErrorAction Stop
 return $count
}
