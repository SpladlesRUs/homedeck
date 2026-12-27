# M97 local fake of the RetroAchievements Web API (CI smoke and the Ally
# device gates). It listens on 127.0.0.1 only, answers the four endpoints
# HomeDeck reads with synthetic data, and never contacts the network.
#
#   powershell -NoProfile -ExecutionPolicy Bypass -File retro_fake_server.ps1 `
#     -Port 8137 -RomHash <md5 of the fixture ROM> -Log <path> [-User FakeUser01] [-Key <32 chars>]
#
# A request whose `y` (Web API key) differs from -Key gets 401; an unknown
# path 404. The log gets one line per request: `<endpoint> key=<ok|bad>`;
# it never records the query string (the key travels in it), the user name
# or a body. Runs until the process is stopped.
param(
  [Parameter(Mandatory = $true)][int]$Port,
  [Parameter(Mandatory = $true)][string]$RomHash,
  [Parameter(Mandatory = $true)][string]$Log,
  [string]$User = 'FakeUser01',
  [string]$Key = 'SynthKey0SynthKey0SynthKey0Synth'
)
$ErrorActionPreference = 'Stop'
if ($RomHash -notmatch '^[0-9a-fA-F]{32}$') { throw 'RomHash must be an MD5' }
$RomHash = $RomHash.ToLowerInvariant()

function Answer([string]$endpoint) {
  switch ($endpoint) {
    'API_GetUserProfile' {
      return @{ User = $User; ULID = 'ZYNTHETCZYNTHETCZYNTHETCZZ'; TotalPoints = 120 }
    }
    'API_GetGameList' {
      # The leading comma keeps a list a list (PowerShell unrolls arrays
      # returned from a function).
      return ,@(
        @{ ID = 9001; Title = 'Synthetic Quest'; ConsoleID = 4; NumAchievements = 40; Hashes = @($RomHash) },
        @{ ID = 9002; Title = 'Other Synthetic Game'; ConsoleID = 4; NumAchievements = 10; Hashes = @('00000000000000000000000000000000') }
      )
    }
    'API_GetUserCompletionProgress' {
      return @{ Count = 1; Total = 1; Results = @(
        @{ GameID = 9001; Title = 'Synthetic Quest'; ConsoleID = 4; MaxPossible = 40; NumAwarded = 12; NumAwardedHardcore = 10; MostRecentAwardedDate = '2026-12-20T10:00:00+00:00' }
      ) }
    }
    'API_GetUserRecentAchievements' {
      return ,@(
        @{ Date = '2026-12-20 10:00:00'; HardcoreMode = 1; AchievementID = 77; Title = 'First Synthetic Step'; Description = 'Clear the first synthetic stage'; Points = 5; GameID = 9001; GameTitle = 'Synthetic Quest' }
      )
    }
  }
  return $null
}

function Send($stream, [int]$status, [string]$reason, [string]$json) {
  $body = [Text.Encoding]::UTF8.GetBytes($json)
  $head = "HTTP/1.1 $status $reason`r`nContent-Type: application/json`r`nContent-Length: $($body.Length)`r`nConnection: close`r`n`r`n"
  $headBytes = [Text.Encoding]::ASCII.GetBytes($head)
  $stream.Write($headBytes, 0, $headBytes.Length)
  $stream.Write($body, 0, $body.Length)
  $stream.Flush()
}

Add-Type -AssemblyName System.Web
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
        Add-Content -Path $Log -Value 'bad_request key=bad'
        Send $stream 400 'Bad Request' '{"message":"bad request"}'
        continue
      }
      $target = $parts[1]
      $path = ($target -split '\?', 2)[0]
      $query = if ($target.Contains('?')) { ($target -split '\?', 2)[1] } else { '' }
      $params = [System.Web.HttpUtility]::ParseQueryString($query)
      $keyOk = [string]$params['y'] -ceq $Key
      $endpoint = if ($path -match '^/API/(API_[A-Za-z]+)\.php$') { $Matches[1] } else { 'unknown' }
      Add-Content -Path $Log -Value ("{0} key={1}" -f $endpoint, $(if ($keyOk) { 'ok' } else { 'bad' }))
      if (-not $keyOk) {
        Send $stream 401 'Unauthorized' '{"message":"Unauthenticated."}'
        continue
      }
      $answer = Answer $endpoint
      if ($null -eq $answer) {
        Send $stream 404 'Not Found' '{}'
        continue
      }
      Send $stream 200 'OK' (ConvertTo-Json -InputObject $answer -Depth 6 -Compress)
    } catch {
      # One bad connection never stops the fake.
    } finally {
      $client.Close()
    }
  }
} finally {
  $listener.Stop()
}
