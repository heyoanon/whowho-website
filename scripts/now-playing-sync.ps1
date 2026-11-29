# Windows Now Playing Broadcast Script for Whoami
# Automatically detects current audio playback from Spotify, YouTube Music, Apple Music, and any browser/desktop app
# and syncs it in real-time to your Whoami website whenever a track changes or pauses, including streaming service & device location.

param(
    [string]$ApiUrl = "https://whowho-website.vercel.app/api/now-playing",
    [string]$Secret = ""
)

# Terminate any duplicate previous instance of now-playing-sync via instant PID check
$pidFile = [System.IO.Path]::Combine([System.IO.Path]::GetTempPath(), "whowho-now-playing-sync.pid")
if (Test-Path $pidFile) {
    try {
        $oldPid = [int](Get-Content $pidFile -ErrorAction SilentlyContinue)
        if ($oldPid -and $oldPid -ne $PID) {
            $oldProc = Get-Process -Id $oldPid -ErrorAction SilentlyContinue
            if ($oldProc -and $oldProc.ProcessName -match "powershell") {
                Stop-Process -Id $oldPid -Force -ErrorAction SilentlyContinue
            }
        }
    } catch {}
}
try { [System.IO.File]::WriteAllText($pidFile, "$PID") } catch {}

Write-Host "==========================================================" -ForegroundColor Cyan
Write-Host "  ★ WHOAMI NOW PLAYING MULTI-STREAMING SYNC (WINDOWS)" -ForegroundColor Cyan
Write-Host "  Tracks Spotify, YouTube Music & Apple Music in Real Time" -ForegroundColor Gray
Write-Host "  Target API: $ApiUrl" -ForegroundColor Gray
Write-Host "==========================================================" -ForegroundColor Cyan

# Setup WinRT Async helper for PowerShell 5.1 & PowerShell Core
try {
    Add-Type -AssemblyName System.Runtime.WindowsRuntime
    $asTaskGeneric = [System.WindowsRuntimeSystemExtensions].GetMethods() | Where-Object {
        $_.Name -eq 'AsTask' -and $_.GetParameters().Count -eq 1 -and $_.GetParameters()[0].ParameterType.Name -eq 'IAsyncOperation`1'
    }[0]

    Function Await-WinRT($asyncOp, $type) {
        if (-not $asyncOp) { return $null }
        $asTask = $asTaskGeneric.MakeGenericMethod($type)
        $netTask = $asTask.Invoke($null, @($asyncOp))
        if (-not $netTask) { return $null }
        $netTask.Wait(-1) | Out-Null
        return $netTask.Result
    }

    [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager, Windows.Media.Control, ContentType = WindowsRuntime] | Out-Null
    [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties, Windows.Media.Control, ContentType = WindowsRuntime] | Out-Null
    [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionTimelineProperties, Windows.Media.Control, ContentType = WindowsRuntime] | Out-Null
    [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionPlaybackInfo, Windows.Media.Control, ContentType = WindowsRuntime] | Out-Null
    $manager = $null
    for ($attempt = 1; $attempt -le 5; $attempt++) {
        try {
            $op = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager]::RequestAsync()
            $manager = Await-WinRT $op ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager])
            if ($manager) { break }
        } catch {
            Start-Sleep -Milliseconds 600
        }
    }
    if (-not $manager) {
        throw "Could not acquire GlobalSystemMediaTransportControlsSessionManager after 5 attempts."
    }
    Write-Host "[OK] Connected to Windows System Media Transport Controls." -ForegroundColor Green
} catch {
    Write-Host "[ERROR] Unable to access Windows Media Session: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}

$cachedStreamingService = $null
$lastStreamingServiceCheck = [DateTime]::MinValue

# Automatically detects which streaming service is active in the user's web browsers
Function Detect-BrowserStreamingService {
    # Cache for 20 seconds to prevent blocking disk I/O on every 200ms iteration!
    if ($cachedStreamingService -and ([DateTime]::UtcNow - $lastStreamingServiceCheck).TotalSeconds -lt 20) {
        return $cachedStreamingService
    }
    $paths = @(
        "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\User Data\Default\IndexedDB",
        "$env:LOCALAPPDATA\BraveSoftware\Brave-Browser\User Data\*\IndexedDB",
        "$env:LOCALAPPDATA\Google\Chrome\User Data\Default\IndexedDB",
        "$env:LOCALAPPDATA\Google\Chrome\User Data\*\IndexedDB",
        "$env:LOCALAPPDATA\Microsoft\Edge\User Data\Default\IndexedDB",
        "$env:LOCALAPPDATA\Microsoft\Edge\User Data\*\IndexedDB",
        "$env:APPDATA\Opera Software\Opera GX Stable\IndexedDB",
        "$env:APPDATA\Opera Software\Opera Stable\IndexedDB",
        "$env:LOCALAPPDATA\Vivaldi\User Data\Default\IndexedDB",
        "$env:APPDATA\zen\Profiles\*\storage\default",
        "$env:APPDATA\LibreWolf\Profiles\*\storage\default",
        "$env:APPDATA\Mozilla\Firefox\Profiles\*\storage\default",
        "$env:APPDATA\Waterfox\Profiles\*\storage\default",
        "$env:APPDATA\Floorp\Profiles\*\storage\default"
    )
    $bestService = $null
    $latestTime = [DateTime]::MinValue
    foreach ($p in $paths) {
        if (Test-Path $p) {
            $spotify = Get-ChildItem $p -Filter "*spotify*" -ErrorAction SilentlyContinue
            foreach ($d in $spotify) {
                if ($d.LastWriteTime -gt $latestTime) {
                    $latestTime = $d.LastWriteTime
                    $bestService = "Spotify"
                }
            }
            $ytm = Get-ChildItem $p -Filter "*music.youtube*" -ErrorAction SilentlyContinue
            foreach ($d in $ytm) {
                if ($d.LastWriteTime -gt $latestTime) {
                    $latestTime = $d.LastWriteTime
                    $bestService = "YouTube Music"
                }
            }
            $apple = Get-ChildItem $p -Filter "*apple*" -ErrorAction SilentlyContinue
            foreach ($d in $apple) {
                if ($d.LastWriteTime -gt $latestTime) {
                    $latestTime = $d.LastWriteTime
                    $bestService = "Apple Music"
                }
            }
            $sc = Get-ChildItem $p -Filter "*soundcloud*" -ErrorAction SilentlyContinue
            foreach ($d in $sc) {
                if ($d.LastWriteTime -gt $latestTime) {
                    $latestTime = $d.LastWriteTime
                    $bestService = "SoundCloud"
                }
            }
            $bc = Get-ChildItem $p -Filter "*bitchord*" -ErrorAction SilentlyContinue
            foreach ($d in $bc) {
                if ($d.LastWriteTime -gt $latestTime) {
                    $latestTime = $d.LastWriteTime
                    $bestService = "BitChord"
                }
            }
        }
    }
    $script:cachedStreamingService = $bestService
    $script:lastStreamingServiceCheck = [DateTime]::UtcNow
    return $bestService
}

$lastTrack = ""
$lastBroadcastPosition = -1
$lastBroadcastTime = [DateTime]::MinValue
$artworkCache = @{}

Function Get-CandidateScore {
    param(
        [string]$itemArtist = "",
        [string]$itemTitle = "",
        [string]$itemAlbum = "",
        [string]$recordType = "",
        [string]$cleanArtist = "",
        [string]$cleanTitle = "",
        [string]$cleanAlbum = ""
    )
    $iArtist = $itemArtist.ToLower()
    $iTitle = $itemTitle.ToLower()
    $iAlbum = $itemAlbum.ToLower()
    $cArtist = $cleanArtist.ToLower()
    $cTitle = $cleanTitle.ToLower()
    $cAlbum = $cleanAlbum.ToLower()

    $artistMatches = (-not $cArtist) -or $iArtist.Contains($cArtist) -or $cArtist.Contains($iArtist)
    $titleMatches = (-not $cTitle) -or $iTitle.Contains($cTitle) -or $cTitle.Contains($iTitle)

    if ((-not $artistMatches) -and (-not $titleMatches)) { return -1 }

    $score = 0
    if ($artistMatches) { $score += 30 }
    if ($titleMatches) { $score += 40 }

    # Strict Album Matching: Prioritize the specific album where the track belongs
    if ($cAlbum) {
        if ($iAlbum -eq $cAlbum) {
            $score += 120 # Exact album match
        } elseif ($iAlbum.Contains($cAlbum) -or $cAlbum.Contains($iAlbum)) {
            $score += 85  # Substring album match
        } else {
            $words = $cAlbum -split '\s+' | Where-Object { $_.Length -gt 2 }
            if ($words -and $words.Count -gt 0) {
                $matchedWords = $words | Where-Object { $iAlbum.Contains($_) }
                if ($matchedWords -and $matchedWords.Count -gt 0) {
                    $score += [int](($matchedWords.Count / $words.Count) * 60)
                } else {
                    $score -= 40 # Penalty for mismatched album
                }
            } else {
                $score -= 40
            }
        }
    } else {
        if ($recordType -eq "album" -or $recordType -match "album") {
            $score += 20
        } elseif ($recordType -eq "single") {
            $score += 5
        }
    }

    $combined = "$iArtist $iTitle $iAlbum"
    if ($combined -match '\b(karaoke|tribute|cover band|instrumental version)\b') {
        $score -= 60
    }

    return $score
}

Function Get-TrackArtwork {
    param(
        [string]$artist = "",
        [string]$title = "",
        [string]$album = ""
    )
    if (-not $title) { return @{ artworkUrl = ""; album = $album } }
    $cacheKey = if ($album) { "$artist - $title - $album" } else { "$artist - $title" }
    if ($artworkCache.ContainsKey($cacheKey)) {
        return $artworkCache[$cacheKey]
    }

    $rawArtist = $artist.Trim()
    $rawTitle = $title.Trim()
    $cleanAlbum = $album.Trim()
    $isGeneric = (-not $rawArtist) -or ($rawArtist -match "^(bitchord|youtube music|spotify|apple music|music|unknown|radio)$")

    # If artist is generic or empty, attempt title separation
    if ($isGeneric -and ($rawTitle -match "^(.*?)\s+[-–—|:]\s+(.*)$")) {
        $rawArtist = $matches[1].Trim()
        $rawTitle = $matches[2].Trim()
    }

    # Clean title: strip video/audio tags, quotes, etc.
    $cleanTitle = $rawTitle -replace '\s*[\(\[\{【〔「『][^\)\]\}】〕」』]*(?:official|video|music video|mv\b|audio|lyrics?|remaster|deluxe|version|ver\b|edit|mix|feat|ft\.|live|bonus|explicit|visualizer|clip|special|soundtrack|ost|performance|stage|fancam|4k|hd|sub|eng|thai|rom|color\s*coded|side\s*[ab])[^\)\]\}】〕」』]*[\)\]\}】〕」』]', ' '
    $cleanTitle = $cleanTitle -replace '\b(?:official\s+(?:music\s+)?video|official\s+audio|official\s+mv|music\s+video|lyric\s+video|visualizer|color\s+coded\s+lyrics?|audio\s+only|audio\b|m\/?v\b|full\s+audio)\b', ' '
    $cleanTitle = $cleanTitle -replace '[\"''`「」『』?!,.:;~@#$%^&*_+=\/\\|<>]', ' ' -replace '\s+', ' '
    $cleanTitle = $cleanTitle.Trim()

    # Clean artist
    $primaryArtist = ($rawArtist -split '[,&/]|feat\.|ft\.|with\s+')[0]
    $primaryArtist = $primaryArtist -replace '\s*[\(\[\{【〔「『][^\)\]\}】〕」』]*[\)\]\}】〕」』]', ' '
    $primaryArtist = $primaryArtist -replace '[\"''`「」『』?!,.:;~@#$%^&*_+=\/\\|<>]', ' ' -replace '\s+', ' '
    $primaryArtist = $primaryArtist.Trim()

    $queries = @(
        "$primaryArtist $cleanTitle $cleanAlbum",
        "$primaryArtist $cleanAlbum",
        "$primaryArtist $cleanTitle",
        "$cleanTitle $primaryArtist",
        "$cleanTitle"
    )

    foreach ($q in $queries) {
        $trimmedQ = $q.Trim()
        if (-not $trimmedQ) { continue }
        try {
            $enc = [System.Uri]::EscapeDataString($trimmedQ)
            $url = "https://api.deezer.com/search?q=$enc&limit=8"
            $resp = Invoke-RestMethod -Uri $url -Method GET -TimeoutSec 3 -ErrorAction SilentlyContinue
            if ($resp -and $resp.data -and $resp.data.Count -gt 0) {
                $bestMatch = $null
                $bestScore = -1

                foreach ($item in $resp.data) {
                    $itemArtist = if ($item.artist -and $item.artist.name) { $item.artist.name } else { "" }
                    $itemTitle = if ($item.title) { $item.title } else { "" }
                    $itemAlbum = if ($item.album -and $item.album.title) { $item.album.title } else { "" }
                    $recType = if ($item.record_type) { $item.record_type } else { "" }

                    $s = Get-CandidateScore -itemArtist $itemArtist -itemTitle $itemTitle -itemAlbum $itemAlbum -recordType $recType -cleanArtist $primaryArtist -cleanTitle $cleanTitle -cleanAlbum $cleanAlbum
                    if ($s -gt $bestScore) {
                        $bestScore = $s
                        $bestMatch = $item
                    }
                }

                if ($bestMatch -and $bestMatch.album -and $bestScore -gt 0) {
                    $art = if ($bestMatch.album.cover_xl) { $bestMatch.album.cover_xl } elseif ($bestMatch.album.cover_big) { $bestMatch.album.cover_big } else { $bestMatch.album.cover_medium }
                    $alb = if ($bestMatch.album.title) { $bestMatch.album.title } elseif ($album) { $album } else { "" }
                    $dur = if ($bestMatch.duration -and $bestMatch.duration -gt 0) { [int]$bestMatch.duration } else { 0 }
                    $res = @{ artworkUrl = $art; album = $alb; durationSec = $dur }
                    $artworkCache[$cacheKey] = $res
                    return $res
                }
            }
        } catch {}
    }

    # 2. Try iTunes Search API as secondary fallback with album scoring
    $itQueries = @(
        "$primaryArtist $cleanTitle $cleanAlbum",
        "$primaryArtist $cleanTitle",
        "$cleanTitle"
    )
    foreach ($q in $itQueries) {
        $trimmedQ = $q.Trim()
        if (-not $trimmedQ) { continue }
        try {
            $term = [System.Uri]::EscapeDataString($trimmedQ)
            $itUrl = "https://itunes.apple.com/search?term=$term&entity=song&limit=8"
            $itResp = Invoke-RestMethod -Uri $itUrl -Method GET -TimeoutSec 3 -ErrorAction SilentlyContinue
            if ($itResp -and $itResp.results -and $itResp.results.Count -gt 0) {
                $bestIt = $null
                $bestScore = -1

                foreach ($item in $itResp.results) {
                    $itemArtist = if ($item.artistName) { $item.artistName } else { "" }
                    $itemTitle = if ($item.trackName) { $item.trackName } else { "" }
                    $itemAlbum = if ($item.collectionName) { $item.collectionName } else { "" }
                    $recType = if ($item.collectionType) { $item.collectionType } else { "" }

                    $s = Get-CandidateScore -itemArtist $itemArtist -itemTitle $itemTitle -itemAlbum $itemAlbum -recordType $recType -cleanArtist $primaryArtist -cleanTitle $cleanTitle -cleanAlbum $cleanAlbum
                    if ($s -gt $bestScore) {
                        $bestScore = $s
                        $bestIt = $item
                    }
                }

                if ($bestIt -and $bestScore -gt 0) {
                    $rawArt = if ($bestIt.artworkUrl100) { $bestIt.artworkUrl100 } else { $bestIt.artworkUrl60 }
                    $art = if ($rawArt) { $rawArt -replace '\/\d+x\d+bb\.', '/600x600bb.' } else { "" }
                    $alb = if ($bestIt.collectionName) { $bestIt.collectionName } elseif ($album) { $album } else { "" }
                    $dur = if ($bestIt.trackTimeMillis -and $bestIt.trackTimeMillis -gt 0) { [Math]::Round($bestIt.trackTimeMillis / 1000) } else { 0 }
                    $res = @{ artworkUrl = $art; album = $alb; durationSec = $dur }
                    $artworkCache[$cacheKey] = $res
                    return $res
                }
            }
        } catch {}
    }

    $res = @{ artworkUrl = ""; album = $album; durationSec = 0 }
    $artworkCache[$cacheKey] = $res
    return $res
}

Function Test-IsAdvertisement {
    param(
        [string]$title = "",
        [string]$artist = "",
        [string]$album = "",
        [string]$app = ""
    )
    $t = if ($title) { $title.Trim().ToLower() } else { "" }
    $a = if ($artist) { $artist.Trim().ToLower() } else { "" }
    $alb = if ($album) { $album.Trim().ToLower() } else { "" }
    $ap = if ($app) { $app.Trim().ToLower() } else { "" }

    if ($t -match '^(advertisement|audio ad|commercial|sponsored|promo|ad|spotify ad)$') { return $true }
    if ($t.StartsWith("advertisement") -or $t.EndsWith("advertisement")) { return $true }
    if ($t -eq "spotify" -and (-not $a -or $a -eq "spotify")) { return $true }
    if ($t -eq "spotify free" -or $a -eq "advertisement" -or $a -eq "spotify advertisement") { return $true }
    if ($alb -match '^(advertisement|commercial)$') { return $true }
    return $false
}

while ($true) {
    try {
        # Ensure manager is valid
        if (-not $manager) {
            try {
                $op = [Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager]::RequestAsync()
                $manager = Await-WinRT $op ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionManager])
            } catch {
                Start-Sleep -Milliseconds 500
                continue
            }
        }

        $session = $null
        try {
            $cur = $manager.GetCurrentSession()
            if ($cur) {
                $pb = $cur.GetPlaybackInfo()
                if ($pb -and ($pb.PlaybackStatus -eq 4 -or $pb.PlaybackStatus -eq "Playing")) {
                    $session = $cur
                }
            }
        } catch {
            $manager = $null
        }

        # If current focused session is not playing, check all sessions for active background playback
        if (-not $session -and $manager) {
            try {
                $allSessions = $manager.GetSessions()
                if ($allSessions) {
                    foreach ($s in $allSessions) {
                        try {
                            $pb = $s.GetPlaybackInfo()
                            if ($pb -and ($pb.PlaybackStatus -eq 4 -or $pb.PlaybackStatus -eq "Playing")) {
                                $session = $s
                                break
                            }
                        } catch {}
                    }
                }
            } catch {
                $manager = $null
            }
        }

        # If still no playing session found, check if there is at least an existing session with metadata
        if (-not $session -and $manager) {
            try {
                $session = $manager.GetCurrentSession()
            } catch {}
        }

        $mediaInfo = $null
        $playbackInfo = $null
        if ($session) {
            try {
                $propOp = $session.TryGetMediaPropertiesAsync()
                $mediaInfo = Await-WinRT $propOp ([Windows.Media.Control.GlobalSystemMediaTransportControlsSessionMediaProperties])
                $playbackInfo = $session.GetPlaybackInfo()
            } catch {
                $session = $null
            }
        }

        if ($session -and $mediaInfo -and $mediaInfo.Title) {
            $status = if ($playbackInfo) { $playbackInfo.PlaybackStatus } else { 0 }
            $isPlaying = ($status -eq 4 -or $status -eq "Playing")
            $title = $mediaInfo.Title
            $artist = $mediaInfo.Artist
            $album = $mediaInfo.AlbumTitle
            $sourceApp = $session.SourceAppUserModelId

            # Filter advertisements (Spotify, YouTube, browser ads)
            if (Test-IsAdvertisement -title $title -artist $artist -album $album -app $sourceApp) {
                Start-Sleep -Milliseconds 200
                continue
            }

            # Retrieve track timeline properties (start to finish duration & live position)
            $durationSec = 0
            $positionSec = 0
            try {
                $tl = $session.GetTimelineProperties()
                if ($tl) {
                    if ($tl.EndTime -and $tl.EndTime.TotalSeconds -gt 0) {
                        $durationSec = [Math]::Round($tl.EndTime.TotalSeconds)
                    }
                    if ($tl.Position -and $tl.Position.TotalSeconds -ge 0) {
                        $basePos = $tl.Position.TotalSeconds
                        if ($isPlaying -and $tl.LastUpdatedTime -and $tl.LastUpdatedTime.Year -gt 2000) {
                            $diffSec = ([DateTimeOffset]::UtcNow - $tl.LastUpdatedTime.ToUniversalTime()).TotalSeconds
                            if ($diffSec -gt 0) {
                                $basePos += $diffSec
                            }
                        }
                        if ($durationSec -gt 0) {
                            $roundedBase = [Math]::Max(0, [Math]::Round($basePos))
                            if ($isPlaying -and $roundedBase -ge $durationSec) {
                                # Track finished while still playing: wrap around to track from start
                                $positionSec = [int]($roundedBase % $durationSec)
                            } else {
                                $positionSec = [Math]::Min($durationSec, $roundedBase)
                            }
                        } else {
                            $positionSec = [Math]::Max(0, [Math]::Round($basePos))
                        }
                    }
                }
            } catch {}

            $trackKey = "$title - $artist - $album - $isPlaying - $sourceApp"
            $isNewTrack = ($trackKey -ne $lastTrack)
            if ($isNewTrack) {
                # Schedule a fast follow-up sync 1.5s later to capture settled timeline properties from GSMTC
                $script:fastResyncDue = [DateTime]::UtcNow.AddSeconds(1.5)
            }

            $isFastResync = ($script:fastResyncDue -and [DateTime]::UtcNow -ge $script:fastResyncDue)
            if ($isFastResync) {
                $script:fastResyncDue = $null
            }

            $isSeek = $false
            if (-not $isNewTrack -and $isPlaying -and $lastBroadcastPosition -ge 0) {
                $elapsedSinceLast = ([DateTime]::UtcNow - $lastBroadcastTime).TotalSeconds
                $expectedPos = $lastBroadcastPosition + $elapsedSinceLast
                if ([Math]::Abs($positionSec - $expectedPos) -ge 2) {
                    $isSeek = $true
                }
            }
            $isPeriodicSync = ($isPlaying -and ([DateTime]::UtcNow - $lastBroadcastTime).TotalSeconds -ge 10)

            $shouldBroadcast = $isNewTrack -or $isFastResync -or $isSeek -or $isPeriodicSync

            if ($title -and $shouldBroadcast) {
                $lastTrack = $trackKey
                $lastBroadcastPosition = $positionSec
                $lastBroadcastTime = [DateTime]::UtcNow

                # Determine streaming platform
                $source = "Music"
                $appLower = if ($sourceApp) { $sourceApp.ToLower() } else { "" }
                $titleLower = if ($title) { $title.ToLower() } else { "" }

                # Determine friendly device info ("where it plays")
                $deviceApp = "Desktop Audio"
                $isBrowser = $false

                if ($appLower -match "spotify") {
                    $source = "Spotify"
                    $deviceApp = "Spotify App"
                } elseif ($appLower -match "applemusic|itunes|cider") {
                    $source = "Apple Music"
                    $deviceApp = "Apple Music"
                } elseif ($appLower -match "youtube|ytm|music.youtube") {
                    $source = "YouTube Music"
                    $deviceApp = "YouTube Music App"
                } elseif ($appLower -match "bitchord") {
                    $source = "BitChord"
                    $deviceApp = "BitChord"
                } elseif ($appLower -match "tidal") {
                    $source = "Tidal"
                    $deviceApp = "Tidal App"
                } elseif ($appLower -match "deezer") {
                    $source = "Deezer"
                    $deviceApp = "Deezer App"
                } elseif ($appLower -match "foobar2000") {
                    $source = "Music"
                    $deviceApp = "foobar2000"
                } elseif ($appLower -match "vlc") {
                    $source = "Music"
                    $deviceApp = "VLC Media Player"
                } elseif ($appLower -match "musicbee") {
                    $source = "Music"
                    $deviceApp = "MusicBee"
                } elseif ($appLower -match "aimp") {
                    $source = "Music"
                    $deviceApp = "AIMP"
                } elseif ($appLower -match "winamp") {
                    $source = "Music"
                    $deviceApp = "Winamp"
                # --- Multi-Browser Detection ---
                } elseif ($appLower -match "zen") {
                    $deviceApp = "Zen Browser"
                    $isBrowser = $true
                } elseif ($appLower -match "librewolf") {
                    $deviceApp = "LibreWolf Browser"
                    $isBrowser = $true
                } elseif ($appLower -match "operagx") {
                    $deviceApp = "Opera GX"
                    $isBrowser = $true
                } elseif ($appLower -match "opera") {
                    $deviceApp = "Opera Browser"
                    $isBrowser = $true
                } elseif ($appLower -match "brave") {
                    $deviceApp = "Brave Browser"
                    $isBrowser = $true
                } elseif ($appLower -match "vivaldi") {
                    $deviceApp = "Vivaldi Browser"
                    $isBrowser = $true
                } elseif ($appLower -match "arc") {
                    $deviceApp = "Arc Browser"
                    $isBrowser = $true
                } elseif ($appLower -match "waterfox") {
                    $deviceApp = "Waterfox Browser"
                    $isBrowser = $true
                } elseif ($appLower -match "floorp") {
                    $deviceApp = "Floorp Browser"
                    $isBrowser = $true
                } elseif ($appLower -match "thorium") {
                    $deviceApp = "Thorium Browser"
                    $isBrowser = $true
                } elseif ($appLower -match "chromium") {
                    $deviceApp = "Chromium Browser"
                    $isBrowser = $true
                } elseif ($appLower -match "chrome") {
                    $deviceApp = "Chrome Browser"
                    $isBrowser = $true
                } elseif ($appLower -match "msedge|edge") {
                    $deviceApp = "Edge Browser"
                    $isBrowser = $true
                } elseif ($appLower -match "firefox") {
                    $deviceApp = "Firefox Browser"
                    $isBrowser = $true
                } elseif ($appLower -match "tor") {
                    $deviceApp = "Tor Browser"
                    $isBrowser = $true
                } else {
                    $cleanName = $sourceApp -replace '\.exe$', '' -replace '^.*\\', ''
                    $deviceApp = if ($cleanName) { $cleanName } else { "Desktop Audio" }
                    if ($deviceApp -match "browser|web") { $isBrowser = $true }
                }

                # If playing in any browser, accurately detect streaming platform
                if ($isBrowser) {
                    if ($titleLower -match "bitchord" -or $sourceApp -match "bitchord") {
                        $source = "BitChord"
                    } elseif ($titleLower -match "spotify" -or $sourceApp -match "spotify") {
                        $source = "Spotify"
                    } elseif ($titleLower -match "apple music|itunes" -or $sourceApp -match "apple") {
                        $source = "Apple Music"
                    } elseif ($titleLower -match "youtube music|yt music" -or $sourceApp -match "youtube") {
                        $source = "YouTube Music"
                    } elseif ($titleLower -match "soundcloud") {
                        $source = "SoundCloud"
                    } elseif ($titleLower -match "tidal") {
                        $source = "Tidal"
                    } elseif ($titleLower -match "deezer") {
                        $source = "Deezer"
                    } else {
                        # Auto-detect which streaming platform is actively open/active in the browser
                        $detectedBrowserService = Detect-BrowserStreamingService
                        if ($detectedBrowserService) {
                            $source = $detectedBrowserService
                        } else {
                            $source = "Spotify"
                        }
                    }
                }

                $bullet = [char]0x2022
                if ($deviceApp -match "bitchord" -or $source -eq "BitChord") {
                    if ($isBrowser) {
                        $rawDev = "Desktop PC $bullet $deviceApp (BitChord)"
                    } else {
                        $rawDev = "Desktop PC $bullet BitChord"
                    }
                } else {
                    if ($isBrowser) {
                        $rawDev = "Desktop PC $bullet $deviceApp ($source)"
                    } elseif ($deviceApp.ToLower().Contains($source.ToLower())) {
                        $rawDev = "Desktop PC $bullet $deviceApp"
                    } else {
                        $rawDev = "Desktop PC $bullet $deviceApp ($source)"
                    }
                }
                $device = ($rawDev -replace '(?:\s*[\.\-\u2022\u00B7\u25CF\uFFFD\?]+\s*)+', " $bullet ").Trim()

                $cacheKey = "$artist - $title - $album"
                $hasCachedArt = $artworkCache.ContainsKey($cacheKey)

                if ($hasCachedArt) {
                    $artInfo = $artworkCache[$cacheKey]
                    $artworkUrl = if ($artInfo.artworkUrl) { $artInfo.artworkUrl } else { "" }
                    if (-not $album -and $artInfo.album) { $album = $artInfo.album }
                    if ($durationSec -le 0 -and $artInfo.durationSec -gt 0) { $durationSec = $artInfo.durationSec }
                } else {
                    $artworkUrl = ""
                }

                # BROADCAST INSTANTLY (0ms delay - do not wait for external artwork lookups)
                $payload = @{
                    source = $source
                    title = $title
                    artist = $artist
                    album = $album
                    artworkUrl = $artworkUrl
                    isPlaying = $isPlaying
                    device = $device
                    deviceType = "desktop"
                    duration = $durationSec
                    position = $positionSec
                    clientTimestamp = [DateTimeOffset]::UtcNow.ToUnixTimeMilliseconds()
                }
                if ($Secret) {
                    $payload["secret"] = $Secret
                }
                $jsonBody = $payload | ConvertTo-Json -Compress
                $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($jsonBody)

                try {
                    Invoke-RestMethod -Uri $ApiUrl -Method POST -Body $bodyBytes -ContentType "application/json; charset=utf-8" -TimeoutSec 3 | Out-Null
                } catch {}

                $stateIcon = if ($isPlaying) { "PLAYING" } else { "PAUSED" }
                $timeSuffix = if ($durationSec -gt 0) {
                    $currM = [int][Math]::Floor($positionSec / 60)
                    $currS = [int]($positionSec % 60)
                    $durM = [int][Math]::Floor($durationSec / 60)
                    $durS = [int]($durationSec % 60)
                    " [{0:D2}:{1:D2} / {2:D2}:{3:D2}]" -f $currM, $currS, $durM, $durS
                } else { "" }
                if ($isNewTrack -or $isSeek) {
                    $actionPrefix = if ($isSeek) {
                        if ($positionSec -le 3 -and $lastBroadcastPosition -ge ($durationSec - 5) -and $durationSec -gt 0) {
                            "Track Finished -> Auto-Tracking"
                        } else {
                            "Seek/Jump Detected"
                        }
                    } else { "Track Detected Instantly" }
                    Write-Host "[$([DateTime]::Now.ToString('HH:mm:ss'))] $actionPrefix -> [$stateIcon] $title by $artist on $source ($device)$timeSuffix" -ForegroundColor Green
                }

                # If artwork was not cached, resolve it now and send fast enrichment update
                if (-not $hasCachedArt -and $isPlaying -and $title) {
                    $artInfo = Get-TrackArtwork -artist $artist -title $title -album $album
                    if ($artInfo.artworkUrl -or ($artInfo.album -and -not $album) -or ($durationSec -le 0 -and $artInfo.durationSec -gt 0)) {
                        if ($artInfo.artworkUrl) { $payload["artworkUrl"] = $artInfo.artworkUrl }
                        if ($artInfo.album) { $payload["album"] = $artInfo.album }
                        if ($durationSec -le 0 -and $artInfo.durationSec -gt 0) {
                            $durationSec = $artInfo.durationSec
                            $payload["duration"] = $durationSec
                        }
                        $enrichBytes = [System.Text.Encoding]::UTF8.GetBytes(($payload | ConvertTo-Json -Compress))
                        try {
                            Invoke-RestMethod -Uri $ApiUrl -Method POST -Body $enrichBytes -ContentType "application/json; charset=utf-8" -TimeoutSec 3 | Out-Null
                        } catch {}
                    }
                }
            }
        } else {
            # If playback was active but session is now closed, broadcast paused state
            if ($lastTrack -ne "") {
                $lastTrack = ""
                $lastBroadcastPosition = -1
                $lastBroadcastTime = [DateTime]::MinValue
                $payloadJson = @{
                    isPlaying = $false
                    title = ""
                } | ConvertTo-Json -Compress
                $payloadBytes = [System.Text.Encoding]::UTF8.GetBytes($payloadJson)
                try {
                    Invoke-RestMethod -Uri $ApiUrl -Method POST -Body $payloadBytes -ContentType "application/json; charset=utf-8" -TimeoutSec 3 | Out-Null
                    Write-Host "[$([DateTime]::Now.ToString('HH:mm:ss'))] Playback stopped. Broadcasted standby." -ForegroundColor Yellow
                } catch {}
            }
        }
    } catch {
        Write-Host "LOOP ERROR: $($_.Exception.Message)" -ForegroundColor Red
        Start-Sleep -Milliseconds 500
    }

    # Ultra-responsive 200ms check for instant track start detection
    Start-Sleep -Milliseconds 200
}
