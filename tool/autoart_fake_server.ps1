# M98 local fake of the SteamGridDB API v2 and its image CDN (CI smoke and
# the Ally device gates). It listens on 127.0.0.1 only and never contacts
# the network. HomeDeck is pointed at it with
# HOMEDECK_AUTOART_BASE_URL=http://127.0.0.1:<port>, which sends
#   GET /api/v2/{grids|heroes|logos}/steam/<appid>?…   (Authorization: Bearer <key>)
#   GET /cdn/{grid|hero|logo}/<appid>.png             (no Authorization)
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File autoart_fake_server.ps1 `
#     -Port 8138 -Log <path> [-HaveAppIds 900101] [-Key <32 hex>]
#
# An API request whose key differs from -Key gets 401. Appids in
# -HaveAppIds get one synthetic image per endpoint; others 404 ("Game not
# found"). The log gets one line per request: `api <status>`,
# `cdn <status>`, `cdn_auth` if a CDN request carried a key, or
# `other <status>`. It never records the key, the query or a full URL.
# Runs until stopped.
param(
  [Parameter(Mandatory = $true)][int]$Port,
  [Parameter(Mandatory = $true)][string]$Log,
  [string[]]$HaveAppIds = @('900101'),
  [string]$Key = '0123456789abcdef0123456789abcdef'
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Drawing

function SyntheticPng([int]$w, [int]$h, [int]$seed) {
  $bmp = New-Object System.Drawing.Bitmap $w, $h
  $g = [System.Drawing.Graphics]::FromImage($bmp)
  $g.Clear([System.Drawing.Color]::FromArgb(255, (40 + $seed * 30) % 256, 90, 160))
  $g.Dispose()
  $ms = New-Object System.IO.MemoryStream
  $bmp.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png)
  $bmp.Dispose()
  return ,$ms.ToArray()
}
$images = @{
  'grid' = (SyntheticPng 60 90 1)
  'hero' = (SyntheticPng 192 62 2)
  'logo' = (SyntheticPng 128 72 3)
}
$kinds = @{ 'grids' = 'grid'; 'heroes' = 'hero'; 'logos' = 'logo' }

function Send($stream, [int]$status, [string]$reason, [string]$type, [byte[]]$body) {
  if ($null -eq $body) { $body = [byte[]]@() }
  $head = "HTTP/1.1 $status $reason`r`nContent-Type: $type`r`nContent-Length: $($body.Length)`r`nConnection: close`r`n`r`n"
  $headBytes = [Text.Encoding]::ASCII.GetBytes($head)
  $stream.Write($headBytes, 0, $headBytes.Length)
  if ($body.Length -gt 0) { $stream.Write($body, 0, $body.Length) }
  $stream.Flush()
}
function Json([string]$text) { return ,[Text.Encoding]::UTF8.GetBytes($text) }

$listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $Port)
$listener.Start()
[IO.File]::WriteAllText("$Log.ready", "$Port")
try {
  while ($true) {
    $client = $listener.AcceptTcpClient()
    try {
      $stream = $client.GetStream()
      $stream.ReadTimeout = 5000
      $reader = New-Object System.IO.StreamReader($stream, [Text.Encoding]::ASCII, $false, 4096, $true)
      $line = $reader.ReadLine()
      if ([string]::IsNullOrEmpty($line)) { continue }
      $auth = $null
      while ($true) {
        $h = $reader.ReadLine()
        if ($null -eq $h -or $h -eq '') { break }
        if ($h -match '^(?i)authorization:\s*(.*)$') { $auth = $Matches[1].Trim() }
      }
      $parts = $line -split ' '
      if ($parts.Count -lt 2 -or $parts[0] -ne 'GET') {
        Add-Content -Path $Log -Value 'other 400'
        Send $stream 400 'Bad Request' 'text/plain' $null
        continue
      }
      $path = [Uri]::UnescapeDataString(($parts[1] -split '\?')[0])
      if ($path -match '^/api/v2/(grids|heroes|logos)/steam/(\d+)$') {
        $endpoint = $Matches[1]; $appId = $Matches[2]
        if ($auth -ne "Bearer $Key") {
          Add-Content -Path $Log -Value 'api 401'
          Send $stream 401 'Unauthorized' 'application/json' (Json '{"success":false,"errors":["Authorization token is missing or invalid"]}')
        } elseif ($HaveAppIds -contains $appId) {
          $kind = $kinds[$endpoint]
          $url = "http://127.0.0.1:$Port/cdn/$kind/$appId.png"
          Add-Content -Path $Log -Value 'api 200'
          Send $stream 200 'OK' 'application/json' (Json ('{"success":true,"page":0,"total":1,"limit":1,"data":[{"id":4242,"score":1,"style":"alternate","url":"' + $url + '","thumb":"' + $url + '","author":{"name":"FakeArtist"}}]}'))
        } else {
          Add-Content -Path $Log -Value 'api 404'
          Send $stream 404 'Not Found' 'application/json' (Json '{"success":false,"errors":["Game not found"]}')
        }
      } elseif ($path -match '^/cdn/(grid|hero|logo)/(\d+)\.png$') {
        if ($null -ne $auth) { Add-Content -Path $Log -Value 'cdn_auth' }
        if ($HaveAppIds -contains $Matches[2]) {
          Add-Content -Path $Log -Value 'cdn 200'
          Send $stream 200 'OK' 'image/png' $images[$Matches[1]]
        } else {
          Add-Content -Path $Log -Value 'cdn 404'
          Send $stream 404 'Not Found' 'text/plain' $null
        }
      } else {
        Add-Content -Path $Log -Value 'other 404'
        Send $stream 404 'Not Found' 'text/plain' $null
      }
    } catch {
      # One bad connection never stops the fake.
    } finally {
      $client.Close()
    }
  }
} finally {
  $listener.Stop()
}
