# M98 local fake of the two automatic-artwork sources (CI smoke and the
# Ally device gates). It listens on 127.0.0.1 only and never contacts the
# network. HomeDeck is pointed at it with
# HOMEDECK_AUTOART_BASE_URL=http://127.0.0.1:<port>, which maps
#   https://shared.steamstatic.com/store_item_assets/steam/apps/<id>/<asset>
#     -> /steam/store_item_assets/steam/apps/<id>/<asset>
#   https://raw.githubusercontent.com/libretro-thumbnails/<sys>/master/Named_Boxarts/<name>.png
#     -> /libretro/libretro-thumbnails/<sys>/master/Named_Boxarts/<name>.png
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File autoart_fake_server.ps1 `
#     -Port 8138 -Log <path> [-HaveAppIds 900101] [-HaveRoms 'Tetris (World)']
#
# Steam appids in -HaveAppIds get a synthetic PNG for library_600x900.jpg,
# library_hero.jpg and logo.png; ROM names in -HaveRoms get a boxart PNG;
# everything else is 404. The log gets one line per request:
# `<steam|libretro|other> <status>`, never a full URL. Runs until stopped.
param(
  [Parameter(Mandatory = $true)][int]$Port,
  [Parameter(Mandatory = $true)][string]$Log,
  [string[]]$HaveAppIds = @('900101'),
  [string[]]$HaveRoms = @()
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
$assets = @{
  'library_600x900.jpg' = (SyntheticPng 60 90 1)
  'library_hero.jpg'    = (SyntheticPng 192 62 2)
  'logo.png'            = (SyntheticPng 128 72 3)
}
$boxart = SyntheticPng 64 64 4

function Send($stream, [int]$status, [string]$reason, [string]$type, [byte[]]$body) {
  if ($null -eq $body) { $body = [byte[]]@() }
  $head = "HTTP/1.1 $status $reason`r`nContent-Type: $type`r`nContent-Length: $($body.Length)`r`nConnection: close`r`n`r`n"
  $headBytes = [Text.Encoding]::ASCII.GetBytes($head)
  $stream.Write($headBytes, 0, $headBytes.Length)
  if ($body.Length -gt 0) { $stream.Write($body, 0, $body.Length) }
  $stream.Flush()
}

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
      while ($true) {
        $h = $reader.ReadLine()
        if ($null -eq $h -or $h -eq '') { break }
      }
      $parts = $line -split ' '
      if ($parts.Count -lt 2 -or $parts[0] -ne 'GET') {
        Add-Content -Path $Log -Value 'other 400'
        Send $stream 400 'Bad Request' 'text/plain' $null
        continue
      }
      $path = [Uri]::UnescapeDataString(($parts[1] -split '\?')[0])
      $kind = 'other'
      $body = $null
      if ($path -match '^/steam/store_item_assets/steam/apps/(\d+)/([A-Za-z0-9_.]+)$') {
        $kind = 'steam'
        if ($HaveAppIds -contains $Matches[1] -and $assets.ContainsKey($Matches[2])) { $body = $assets[$Matches[2]] }
      } elseif ($path -match '^/libretro/libretro-thumbnails/[^/]+/master/Named_Boxarts/(.+)\.png$') {
        $kind = 'libretro'
        if ($HaveRoms -contains $Matches[1]) { $body = $boxart }
      }
      if ($null -ne $body) {
        Add-Content -Path $Log -Value "$kind 200"
        Send $stream 200 'OK' 'image/png' $body
      } else {
        Add-Content -Path $Log -Value "$kind 404"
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
