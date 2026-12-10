param([Parameter(Mandatory)][string]$EvidenceRoot)
# Evidence acquisition only. No preference changes, assembly loader, cmdlet
# instance, target conversion, validation script or copied-code invocation.
$doc=[Xml.XmlDocument]::new();$root=$doc.CreateElement('Acquisition');[void]$doc.AppendChild($root)
$root.SetAttribute('scope','FRESH_READONLY_IMPLEMENTATION_ACQUISITION_NOT_HISTORICAL_RESOLUTION_OR_VALIDATION')
$root.SetAttribute('receiptAuthority','false');$root.SetAttribute('historicalJsonResolutionKnown','false')
function Event($kind,$fields){$e=$doc.CreateElement('Event');$e.SetAttribute('kind',$kind);$e.SetAttribute('utc',[DateTime]::UtcNow.ToString('o'));foreach($k in $fields.Keys){$n=$doc.CreateElement([string]$k);if($null -eq $fields[$k]){$n.SetAttribute('missing','true')}else{$n.InnerText=[string]$fields[$k]};[void]$e.AppendChild($n)};[void]$root.AppendChild($e)}
function Hash($path){$f=[IO.File]::OpenRead($path);$h=[Security.Cryptography.SHA256]::Create();try{return [BitConverter]::ToString($h.ComputeHash($f)).Replace('-','').ToLowerInvariant()}finally{$h.Dispose();$f.Dispose()}}
function ErrorText($errorObject){try{return $errorObject.GetType().FullName+': '+$errorObject.Message}catch{return 'ERROR_FORMATTING_UNAVAILABLE'}}
function Need($condition,$message){if(!$condition){throw $message}}
function Persist(){if(!(Test-Path -LiteralPath $EvidenceRoot)){[void][IO.Directory]::CreateDirectory($EvidenceRoot)};$f=[IO.File]::Open((Join-Path $EvidenceRoot 'ACQUISITION.xml'),[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::Read);try{$doc.Save($f)}finally{$f.Dispose()}}
$failed=$null;$python=$null;$script:copied=0;$script:totalBytes=[long]0
$visited=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
$queue=[Collections.Generic.Queue[object]]::new()
function CopyBound($path,$role,$expected){
 $path=[IO.Path]::GetFullPath($path);$before=Hash $path;$info=[IO.FileInfo]::new($path)
 Event 'SOURCE_BEFORE' @{role=$role;path=$path;bytes=$info.Length;sha256=$before;expectedSha256=$expected;lastWriteUtc=$info.LastWriteTimeUtc.ToString('o');attributes=$info.Attributes.ToString()}
 if($expected){Need ([string]::Equals($before,$expected,[StringComparison]::Ordinal)) ('EXACT_REQUIRED_HASH_MISMATCH: '+$role)}
 Need ($script:copied -lt 8 -and ($script:totalBytes+$info.Length) -le 33554432) 'Bounded eight-assembly/32MiB evidence limit reached; no expansion'
 $i=$script:copied;$script:copied++;$script:totalBytes+=$info.Length
 $stem=('{0:d2}-' -f $i)+$role;$metadata=Join-Path $EvidenceRoot ($stem+'.metadata.xml')
 & $python (Join-Path $PSScriptRoot 'pe-metadata.py') $path $metadata 1> (Join-Path $EvidenceRoot ($stem+'.metadata.stdout')) 2> (Join-Path $EvidenceRoot ($stem+'.metadata.stderr'))
 $parserExit=$LASTEXITCODE;Event 'METADATA_PARSER_EXIT' @{role=$role;exit=$parserExit;source=$path;metadata=$metadata}
 Need ($parserExit -is [int] -and $parserExit -eq 0) 'Metadata parser failure; no substitution or retry'
 $m=[xml][IO.File]::ReadAllText($metadata);Need ([string]$m.Metadata.sha256 -ceq $before) 'Metadata/source hash changed before copy'
 $name=Join-Path $EvidenceRoot ($stem+'.dll');[IO.File]::Copy($path,$name,$false)
 $copy=Hash $name;$after=Hash $path;$afterInfo=[IO.FileInfo]::new($path)
 Event 'COPY_AND_AFTER' @{role=$role;source=$path;copy=$name;beforeSha256=$before;copySha256=$copy;afterSha256=$after;beforeBytes=$info.Length;copyBytes=([IO.FileInfo]::new($name)).Length;afterBytes=$afterInfo.Length;metadataMvid=$m.Metadata.mvid;assemblyName=$m.Metadata.Assembly.name;assemblyVersion=$m.Metadata.Assembly.version;assemblyCulture=$m.Metadata.Assembly.culture;publicKeyToken=$m.Metadata.Assembly.publicKeyToken;metadataSha256=(Hash $metadata);fileVersion=([Diagnostics.FileVersionInfo]::GetVersionInfo($path)).FileVersion}
 Need ($before -ceq $copy -and $before -ceq $after -and $info.Length -eq $afterInfo.Length) 'Source/copy/after mismatch; retain and stop'
 return @{metadata=$m;source=$path;sha256=$copy;copy=$name;role=$role}
}
try{
 [void][IO.Directory]::CreateDirectory($EvidenceRoot)
 Event 'FRESH_CONTEXT' @{runId=$env:GITHUB_RUN_ID;attempt=$env:GITHUB_RUN_ATTEMPT;workflowSha=$env:GITHUB_SHA;imageOS=$env:ImageOS;imageVersion=$env:ImageVersion;edition=$PSVersionTable.PSEdition;version=$PSVersionTable.PSVersion.ToString();clr=[Environment]::Version.ToString();os=[Environment]::OSVersion.ToString();pointerBytes=[IntPtr]::Size;pid=$PID;historicalResolution='UNKNOWN_NOT_RECONSTRUCTED';validationRun='false';targetConversionRun='false'}
 Need ($env:OS -ceq 'Windows_NT' -and $PSVersionTable.PSEdition -ceq 'Desktop' -and $PSVersionTable.PSVersion.Major -eq 5 -and $PSVersionTable.PSVersion.Minor -eq 1 -and [IntPtr]::Size -eq 8) 'Existing Desktop5.1x64 required'
 Need ((Hash (Join-Path $PSScriptRoot 'ACQUISITION-REQUIREMENTS.json')) -ceq '466c290eb0915f2c4b66f387de77fba2c155730f90c1584734c5ec5fbb284a16') 'Exact acquisition requirements differ'
 Need ((Hash (Join-Path $PSScriptRoot 'ACCEPTED-REVIEW.md')) -ceq '205b8f4fb55819f7ff1a2ea2a19fcd60f172bb265807e7e906b1a1a033f733ad') 'Exact review differs'
 # Gate before command resolution or copied implementation bytes.
 $sma='C:\Windows\Microsoft.Net\assembly\GAC_MSIL\System.Management.Automation\v4.0_3.0.0.0__31bf3856ad364e35\System.Management.Automation.dll'
 $smaExpected='126ac1c6a64b8836ba4e3b4e9f3ab93b48e8291bb05eceb1fd298bae71e09207'
 $smaHash=Hash $sma;Event 'EXACT_SMA_GATE' @{path=$sma;actualSha256=$smaHash;requiredSha256=$smaExpected;bytes=([IO.FileInfo]::new($sma)).Length}
 Need ($smaHash -ceq $smaExpected) 'EXACT_SMA_MISMATCH_STOP_NO_COPY_NO_RESOLUTION_NO_SUBSTITUTION'
 $loadedSma=[Management.Automation.PSObject].Assembly
 Event 'LOADED_SMA_IDENTITY' @{path=$loadedSma.Location;sha256=(Hash $loadedSma.Location);fullName=$loadedSma.FullName;mvid=$loadedSma.ManifestModule.ModuleVersionId.ToString()}
 Need ((Hash $loadedSma.Location) -ceq $smaExpected) 'Loaded resolver SDK differs from exact observed SMA; stop'
 $pythonInfo=Get-Command python.exe -CommandType Application -ErrorAction Stop;$python=$pythonInfo.Source
 Event 'EXISTING_METADATA_TOOL' @{path=$python;sha256=(Hash $python);scriptSha256=(Hash (Join-Path $PSScriptRoot 'pe-metadata.py'));loaderUsed='false';ILDecoded='false'}
 $smaCopy=CopyBound $sma 'exact-observed-sma' $smaExpected
 [void]$visited.Add($sma)
 # Only command discovery/identity. No cmdlet instance or serializer invocation.
 $commands=@(Get-Command -Name ConvertTo-Json -ErrorAction Stop)
 Need ($commands.Count -eq 1 -and $commands[0].CommandType -eq [Management.Automation.CommandTypes]::Cmdlet) 'Fresh resolution ambiguous/noncmdlet; stop without forced substitution'
 $c=$commands[0];$t=$c.ImplementingType;$assembly=$t.Assembly;$module=$c.Module
 Event 'FRESH_JSON_RESOLUTION_NOT_HISTORICAL' @{name=$c.Name;commandType=$c.CommandType.ToString();source=$c.Source;implementingType=$t.FullName;moduleName=$c.ModuleName;modulePath=$(if($module){$module.Path}else{$null});moduleVersion=$(if($module){$module.Version.ToString()}else{$null});assemblyPath=$assembly.Location;assemblyFullName=$assembly.FullName;assemblyVersion=$assembly.GetName().Version.ToString();assemblySha256=(Hash $assembly.Location);mvid=$t.Module.ModuleVersionId.ToString();historicalResolution='UNKNOWN';targetConversionRun='false'}
 $commandCopy=CopyBound $assembly.Location 'fresh-json-command' $null
 Need ([string]::Equals([string]$commandCopy.metadata.Metadata.mvid,$t.Module.ModuleVersionId.ToString(),[StringComparison]::OrdinalIgnoreCase)) 'Loaded command/file MVID differs'
 [void]$visited.Add([IO.Path]::GetFullPath($assembly.Location));$queue.Enqueue($commandCopy)
 while($queue.Count -gt 0){
  $item=$queue.Dequeue();$meta=$item.metadata
  foreach($ref in @($meta.Metadata.AssemblyRef)){if($null -eq $ref){continue};Event 'ASSEMBLY_REF_CONTEXT_NOT_AUTOMATIC_COPY' @{from=$item.role;name=$ref.name;version=$ref.version;culture=$ref.culture;publicKeyToken=$ref.publicKeyToken;rid=$ref.rid}}
  foreach($edge in @($meta.Metadata.SerializerTypeRef)){
   if($null -eq $edge){continue}
   $rid=[string]$edge.assemblyRef
   if(!$rid){Event 'SERIALIZER_TYPE_REF_LOCAL_OR_UNRESOLVED' @{from=$item.role;namespace=$edge.namespace;name=$edge.name;scope='No external AssemblyRef resolved; not semantic completeness proof'};continue}
   $refs=@($meta.Metadata.AssemblyRef|Where-Object {[string]$_.rid -ceq $rid});Need ($refs.Count -eq 1) 'Serializer metadata reference unresolved'
   $ref=$refs[0];Event 'SERIALIZER_DEPENDENCY_EDGE' @{from=$item.role;namespace=$edge.namespace;typeName=$edge.name;assemblyName=$ref.name;version=$ref.version;culture=$ref.culture;publicKeyToken=$ref.publicKeyToken;selection=$edge.selection}
   if([string]$ref.name -ceq 'System.Management.Automation'){continue}
   $candidates=[Collections.Generic.List[string]]::new()
   if([string]$ref.name -ceq 'mscorlib'){$candidates.Add('C:\Windows\Microsoft.NET\Framework64\v4.0.30319\mscorlib.dll')}
   else{
    foreach($gac in @('GAC_MSIL','GAC_64','GAC_32')){$dir=Join-Path $env:windir ('Microsoft.NET\assembly\'+$gac+'\'+[string]$ref.name);if([IO.Directory]::Exists($dir)){foreach($f in [IO.Directory]::GetFiles($dir,([string]$ref.name+'.dll'),[IO.SearchOption]::AllDirectories)){$candidates.Add($f)}}}
    $sibling=Join-Path ([IO.Path]::GetDirectoryName($item.source)) ([string]$ref.name+'.dll');if([IO.File]::Exists($sibling)){$candidates.Add($sibling)}
   }
   $identityMatches=[Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
   foreach($f in $candidates){
    $id=[Reflection.AssemblyName]::GetAssemblyName($f);$pkt=([BitConverter]::ToString($id.GetPublicKeyToken())).Replace('-','').ToLowerInvariant();if(!$pkt){$pkt='null'};$culture=if(!$id.CultureName){'neutral'}else{$id.CultureName}
    Event 'DEPENDENCY_CANDIDATE_METADATA' @{path=$f;name=$id.Name;version=$id.Version.ToString();culture=$culture;publicKeyToken=$pkt}
    if($id.Name -ceq [string]$ref.name -and $id.Version.ToString() -ceq [string]$ref.version -and $culture -ceq [string]$ref.culture -and $pkt -ceq [string]$ref.publicKeyToken){[void]$identityMatches.Add([IO.Path]::GetFullPath($f))}
   }
   Need ($identityMatches.Count -eq 1) 'Missing/ambiguous metadata-required serializer dependency; retain partial and stop'
   $file=@($identityMatches)[0];if($visited.Add($file)){$required=if([string]$ref.name -ceq 'mscorlib'){'11ac114c43ecf6996bef58ba3c99fba3693a4560a84eeadde54d193060dc626c'}else{$null};$copy=CopyBound $file ('serializer-dependency-'+$script:copied) $required;$queue.Enqueue($copy)}
  }
 }
 Event 'ACQUISITION_RETURN' @{copiedAssemblies=$script:copied;copiedBytes=$script:totalBytes;closureScope='Metadata JSON-namespace/JavaScriptSerializer reference closure only; general Framework context refs recorded, not broad-copied; semantic path completeness deferred';historicalJsonResolution='UNKNOWN';validationRun='false';targetConversionRun='false';receiptAuthority='false'}
}catch{$failed=ErrorText $_.Exception;Event 'ACQUISITION_FAILURE_STOP' @{error=$failed;copiedAssemblies=$script:copied;copiedBytes=$script:totalBytes;retry='false';historicalJsonResolution='UNKNOWN'}}
finally{Persist}
if($failed){Write-Error -Message $failed -ErrorAction Continue;exit 1}
exit 0
