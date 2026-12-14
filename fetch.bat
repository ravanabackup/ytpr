@echo off
setlocal EnableExtensions
title SMS YT

set "BRAVE=C:\Program Files\BraveSoftware\Brave-Browser-Nightly\Application\brave.exe"
set "VIDEO_URL=https://www.youtube.com/watch?v=KR89hv_p41Y"
set "SELF=%~f0"

if not exist "%BRAVE%" (
    echo ERROR: Brave Nightly was not found:
    echo %BRAVE%
    pause
    exit /b 1
)

where curl.exe >nul 2>&1
if errorlevel 1 (
    echo ERROR: curl.exe was not found.
    pause
    exit /b 1
)

powershell.exe -NoProfile -ExecutionPolicy Bypass -Command ^
 "$lines = Get-Content -LiteralPath $env:SELF; $i = [Array]::IndexOf($lines, '#PS1'); if ($i -lt 0) { exit 99 }; $code = $lines[($i + 1)..($lines.Count - 1)] -join [Environment]::NewLine; & ([ScriptBlock]::Create($code))"

set "RC=%ERRORLEVEL%"

echo.
if not "%RC%"=="0" (
    echo SMS YT finished with error code %RC%.
)

pause
exit /b %RC%

#PS1

$ErrorActionPreference = 'Stop'

try {
    [Net.ServicePointManager]::SecurityProtocol =
        [Net.ServicePointManager]::SecurityProtocol -bor
        [Net.SecurityProtocolType]::Tls12
} catch {}

# Enable ANSI escape codes in Windows Console
$ESC = [char]27
try {
    $Kernel32 = Add-Type -MemberDefinition @'
[DllImport("kernel32.dll", SetLastError = true)]
public static extern IntPtr GetStdHandle(int nStdHandle);
[DllImport("kernel32.dll", SetLastError = true)]
public static extern bool GetConsoleMode(IntPtr hConsoleHandle, out uint lpMode);
[DllImport("kernel32.dll", SetLastError = true)]
public static extern bool SetConsoleMode(IntPtr hConsoleHandle, uint dwMode);
'@ -Name 'ConsoleAnsi' -Namespace 'Win32' -PassThru
    $Handle = $Kernel32::GetStdHandle(-11)
    $Mode = 0
    if ($Kernel32::GetConsoleMode($Handle, [ref]$Mode)) {
        [void]$Kernel32::SetConsoleMode($Handle, ($Mode -bor 0x0004))
    }
} catch {}

# ============================================
# PROXY SOURCES (GITHUB ONLY)
# ============================================

$Sources = @(
    [pscustomobject]@{
        Name = 'GitHub Working Proxies'
        Url = 'https://raw.githubusercontent.com/ravanabackup/ytpr/refs/heads/main/working_proxies.txt'
    }
)

# ============================================
# SETTINGS
# ============================================

$YouTubeTestUrl = 'https://www.youtube.com/generate_204'

$CandidateSchemes = @('http', 'https', 'socks5', 'socks4')
$MaximumCandidates = 500
$ParallelTests = 10
$ConnectTimeoutSeconds = 4
$MaximumTestSeconds = 9

# ============================================
# ANIMATION HELPERS
# ============================================

function Show-AnimatedBanner {
    try { [Console]::CursorVisible = $false } catch {}
    Clear-Host

    $Colors = @(
        "$ESC[96m", # Bright Cyan
        "$ESC[95m", # Bright Magenta
        "$ESC[93m", # Bright Yellow
        "$ESC[92m"  # Bright Green
    )
    $Reset = "$ESC[0m"

    $Art = @(
        '  ____  __  __  ____        __   _______  '
        ' / ___||  \/  |/ ___|       \ \ / /_   _| '
        ' \___ \| |\/| |\___ \   _____\ V /  | |   '
        '  ___) | |  | | ___) | |_____|| |   | |   '
        ' |____/|_|  |_||____/         |_|   |_|   '
    )

    for ($Frame = 0; $Frame -lt 12; $Frame++) {
        [Console]::SetCursorPosition(0, 0)
        $C1 = $Colors[$Frame % $Colors.Count]
        $C2 = $Colors[($Frame + 1) % $Colors.Count]

        $SweepPos = ($Frame * 4) % 40
        $SweepBar = ('=' * $SweepPos) + '>>>' + ('=' * [Math]::Max(0, 37 - $SweepPos))

        Write-Host "$C2+$SweepBar+$Reset"
        foreach ($Line in $Art) {
            Write-Host "$C1$Line$Reset"
        }
        Write-Host "$C2+$SweepBar+$Reset"
        Start-Sleep -Milliseconds 55
    }

    try { [Console]::CursorVisible = $true } catch {}
    Write-Host
}

function Show-LockOnExplosion {
    param(
        [string]$ProxyUrl,
        [string]$LocationInfo
    )

    $Frames = @(
        '  [ * . o O 0 TARGET ACQUIRED 0 O o . * ]  '
        '  [ # = # = # TARGET ACQUIRED # = # = # ]  '
        '  [ >>> >>> > TARGET LOCKED! < <<< <<<  ]  '
    )
    $Colors = @("$ESC[93m", "$ESC[95m", "$ESC[92m")
    $Reset = "$ESC[0m"

    Write-Host
    for ($i = 0; $i -lt 9; $i++) {
        $F = $Frames[$i % $Frames.Count]
        $C = $Colors[$i % $Colors.Count]
        Write-Host "`r$C$F$Reset" -NoNewline
        Start-Sleep -Milliseconds 65
    }
    Write-Host "`r$ESC[92m  [ >>> >>> > TARGET LOCKED! < <<< <<<  ]$Reset   "
    Write-Host
    Write-Host "$ESC[92mSelected working proxy:$Reset"
    Write-Host "  Endpoint: $ESC[93m$ProxyUrl$Reset"
    Write-Host "  Location: $ESC[96m$LocationInfo$Reset"
}

# ============================================
# HELPER: NORMALIZE PROXY ENTRY
# ============================================

function Expand-ProxyEntry {
    param(
        [string]$RawEntry,
        [string[]]$Schemes
    )

    $Cleaned = $RawEntry -replace '^(https?|socks4|socks5):/(?!/)', '$1://'

    $Pattern = '^(?:(?<scheme>https?|socks4|socks5)://)?(?<host>\[[0-9a-fA-F:]+\]|[a-zA-Z0-9.-]+):(?<port>[0-9]{1,5})$'
    if ($Cleaned -notmatch $Pattern) {
        return @()
    }

    $ExplicitScheme = $Matches['scheme']
    $HostName = $Matches['host']
    $Port = [int]$Matches['port']

    if ($Port -lt 1 -or $Port -gt 65535) {
        return @()
    }

    if ($ExplicitScheme) {
        return @(('{0}://{1}:{2}' -f $ExplicitScheme.ToLowerInvariant(), $HostName, $Port))
    }

    $Expanded = @()
    foreach ($Scheme in $Schemes) {
        $Expanded += ('{0}://{1}:{2}' -f $Scheme.ToLowerInvariant(), $HostName, $Port)
    }
    return $Expanded
}

# ============================================
# HELPER: FETCH PROXY IP LOCATION ONLINE
# ============================================

function Get-ProxyLocation {
    param(
        [string]$ProxyUrl
    )

    if ($ProxyUrl -notmatch '^[a-zA-Z0-9]+://(?<host>\[[0-9a-fA-F:]+\]|[^:/]+):[0-9]+$') {
        return 'Location unavailable (could not parse host)'
    }

    $TargetHost = $Matches['host'].Trim('[', ']')

    $Job = Start-Job -ScriptBlock {
        param($HostTarget)
        try {
            $Uri = "http://ip-api.com/json/$HostTarget`?fields=status,country,regionName,city,isp,query"
            $Geo = Invoke-RestMethod -Uri $Uri -TimeoutSec 6
            if ($Geo -and $Geo.status -eq 'success') {
                $Parts = @($Geo.city, $Geo.regionName, $Geo.country) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
                $Place = if ($Parts.Count -gt 0) { $Parts -join ', ' } else { 'Unknown location' }
                $IspText = if (-not [string]::IsNullOrWhiteSpace($Geo.isp)) { " | ISP: $($Geo.isp)" } else { '' }
                return "$Place$IspText (IP: $($Geo.query))"
            }
        } catch {}

        try {
            $FallbackUri = "https://api.ipinfo.io/lite/$HostTarget"
            $Info = Invoke-RestMethod -Uri $FallbackUri -TimeoutSec 6
            if ($Info) {
                $CountryText = if ($Info.country) { $Info.country } else { 'Unknown country' }
                $AsnText = if ($Info.as_name) { " | Org: $($Info.as_name)" } else { '' }
                return "$CountryText$AsnText (IP: $HostTarget)"
            }
        } catch {}

        return "Location lookup failed for $HostTarget"
    } -ArgumentList $TargetHost

    $Frames = @('(o    )', '( o   )', '(  o  )', '(   o )', '(    o)', '(   o )', '(  o  )', '( o   )')
    $Tick = 0
    while ($Job.State -eq 'Running') {
        $Spinner = $Frames[$Tick % $Frames.Count]
        Write-Host "`r$ESC[96mTracing Geo-IP satellite lock $Spinner$ESC[0m" -NoNewline
        Start-Sleep -Milliseconds 80
        $Tick++
    }
    Write-Host "`r                                                  `r" -NoNewline

    $ResultText = Receive-Job -Job $Job
    Remove-Job -Job $Job -Force
    return $ResultText
}

# ============================================
# HELPER: FIND NEXT WORKING PROXY (ANIMATED)
# ============================================

function Find-NextWorkingProxy {
    param(
        [string[]]$CandidatePool,
        [ref]$NextIndexRef,
        [System.Collections.Generic.HashSet[string]]$UsedProxiesSet,
        [int]$BatchSize,
        [int]$ConnectTimeout,
        [int]$MaxTestTime,
        [string]$TestUrl
    )

    $TestedInThisRun = 0
    $TotalCount = $CandidatePool.Count
    $Radar = @('|', '/', '-', '\')
    $WaveColors = @("$ESC[96m", "$ESC[94m", "$ESC[95m", "$ESC[93m")
    $Reset = "$ESC[0m"
    $FrameTick = 0

    try { [Console]::CursorVisible = $false } catch {}

    try {
        while ($NextIndexRef.Value -lt $TotalCount) {
            $StartIdx = $NextIndexRef.Value
            $EndIdx = [Math]::Min($StartIdx + $BatchSize - 1, $TotalCount - 1)
            $NextIndexRef.Value = $EndIdx + 1

            $RunningTests = @()

            foreach ($Proxy in $CandidatePool[$StartIdx..$EndIdx]) {
                if ($UsedProxiesSet.Contains($Proxy)) {
                    continue
                }

                $TestedInThisRun++

                $CurlProxy = $Proxy
                if ($CurlProxy -like 'socks5://*') {
                    $CurlProxy = $CurlProxy -replace '^socks5://', 'socks5h://'
                }
                elseif ($CurlProxy -like 'socks4://*') {
                    $CurlProxy = $CurlProxy -replace '^socks4://', 'socks4a://'
                }

                try {
                    $CurlArguments = @(
                        '--fail'
                        '--location'
                        '--silent'
                        '--connect-timeout'
                        $ConnectTimeout
                        '--max-time'
                        $MaxTestTime
                        '--proxy'
                        $CurlProxy
                        '--output'
                        'NUL'
                        $TestUrl
                    )

                    $Process = Start-Process `
                        -FilePath 'curl.exe' `
                        -ArgumentList $CurlArguments `
                        -WindowStyle Hidden `
                        -PassThru

                    $RunningTests += [pscustomobject]@{
                        Proxy   = $Proxy
                        Process = $Process
                    }
                }
                catch {}
            }

            if ($RunningTests.Count -eq 0) {
                continue
            }

            $BatchStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
            $HardLimitMs = ($MaxTestTime + 3) * 1000

            while ($true) {
                $AllDone = $true
                $ActiveCount = 0

                foreach ($Test in $RunningTests) {
                    if (-not $Test.Process.HasExited) {
                        $AllDone = $false
                        $ActiveCount++
                    }
                }

                if ($AllDone -or $BatchStopwatch.ElapsedMilliseconds -ge $HardLimitMs) {
                    break
                }

                $SpinChar = $Radar[$FrameTick % $Radar.Count]
                $Color = $WaveColors[$FrameTick % $WaveColors.Count]

                $Pct = [Math]::Min(100, [Math]::Round(($NextIndexRef.Value / [Math]::Max(1, $TotalCount)) * 100))
                $BarWidth = 24
                $Filled = [Math]::Round(($Pct / 100) * $BarWidth)
                $Bar = ('#' * $Filled) + ('.' * ($BarWidth - $Filled))

                $SampleProxy = $RunningTests[$FrameTick % $RunningTests.Count].Proxy
                if ($SampleProxy.Length -gt 28) {
                    $SampleProxy = $SampleProxy.Substring(0, 28)
                }

                $Line = "`r$Color[$SpinChar] SCANNING [$Bar] $Pct% ($($NextIndexRef.Value)/$TotalCount) | Active:$ActiveCount | Probing: $SampleProxy$Reset"
                Write-Host ($Line.PadRight(105)) -NoNewline

                Start-Sleep -Milliseconds 75
                $FrameTick++
            }

            $SuccessfulProxies = @()

            foreach ($Test in $RunningTests) {
                try {
                    if (-not $Test.Process.HasExited) {
                        try { $Test.Process.Kill() } catch {}
                        continue
                    }

                    if ($Test.Process.ExitCode -eq 0) {
                        $SuccessfulProxies += $Test.Proxy
                    }
                }
                catch {}
                finally {
                    try { $Test.Process.Dispose() } catch {}
                }
            }

            if ($SuccessfulProxies.Count -gt 0) {
                Write-Host ("`r" + (' ' * 105) + "`r") -NoNewline
                $Picked = $SuccessfulProxies | Get-Random
                [void]$UsedProxiesSet.Add($Picked)
                return [pscustomobject]@{
                    Proxy       = $Picked
                    TestedCount = $TestedInThisRun
                }
            }
        }

        Write-Host ("`r" + (' ' * 105) + "`r") -NoNewline
        return $null
    }
    finally {
        try { [Console]::CursorVisible = $true } catch {}
    }
}

# ============================================
# HELPER: RESTART BRAVE WITH PROXY
# ============================================

function Start-BraveWithProxy {
    param(
        [string]$BraveExe,
        [string]$ProxyUrl,
        [string]$LocationInfo,
        [string]$VideoUrl
    )

    Write-Host
    Write-Host 'Closing existing Brave Nightly processes...'

    $BraveProcesses = @(
        Get-CimInstance Win32_Process -Filter "Name = 'brave.exe'" |
        Where-Object {
            $_.ExecutablePath -ieq $BraveExe
        }
    )

    foreach ($Process in $BraveProcesses) {
        try {
            Stop-Process -Id $Process.ProcessId -Force -ErrorAction Stop
        }
        catch {}
    }

    $Timeout = 15
    $Elapsed = 0

    do {
        Start-Sleep -Seconds 1
        $Elapsed++

        $StillRunning = @(
            Get-CimInstance Win32_Process -Filter "Name = 'brave.exe'" |
            Where-Object {
                $_.ExecutablePath -ieq $BraveExe
            }
        )
    } while ($StillRunning.Count -gt 0 -and $Elapsed -lt $Timeout)

    if ($StillRunning.Count -gt 0) {
        Write-Host 'ERROR: Brave Nightly is still running.' -ForegroundColor Red
        return $false
    }

    Write-Host 'Brave Nightly closed successfully.' -ForegroundColor Green

    $RocketFrames = @(
        '  [=>                  ] Igniting Brave Engine...'
        '  [=====>              ] Binding Proxy Tunnel...'
        '  [==========>         ] Disabling WebRTC Leaks...'
        '  [===============>    ] Routing YouTube Stream...'
        '  [====================] LAUNCHED!'
    )
    foreach ($RF in $RocketFrames) {
        Write-Host "`r$ESC[96m$RF$ESC[0m" -NoNewline
        Start-Sleep -Milliseconds 90
    }
    Write-Host

    $BraveArguments = @(
        ('--proxy-server={0}' -f $ProxyUrl)
        '--disable-quic'
        '--force-webrtc-ip-handling-policy=disable_non_proxied_udp'
        '--no-first-run'
        '--no-default-browser-check'
        $VideoUrl
    )

    Start-Process `
        -FilePath $BraveExe `
        -ArgumentList $BraveArguments | Out-Null

    Write-Host
    Write-Host '============================================' -ForegroundColor Green
    Write-Host '           SMS YT LAUNCHED SUCCESSFULLY' -ForegroundColor Green
    Write-Host '============================================' -ForegroundColor Green
    Write-Host
    Write-Host "Proxy:    $ProxyUrl" -ForegroundColor Yellow
    Write-Host "Location: $LocationInfo" -ForegroundColor Cyan
    Write-Host
    Write-Host 'Opened website:'
    Write-Host '  YouTube'
    Write-Host
    Write-Host 'Using your existing Brave Nightly profile.'
    Write-Host 'No isolated profile.'
    Write-Host 'No incognito window.'
    Write-Host
    Write-Host 'IMPORTANT: Public proxies are untrusted.'
    Write-Host 'Avoid logging into sensitive accounts through them.'

    return $true
}

# ============================================
# STARTUP ANIMATION & DOWNLOAD PROXY LISTS
# ============================================

Show-AnimatedBanner

Write-Host '[1/3] Downloading proxy list from GitHub...' -ForegroundColor Cyan
Write-Host

$ProxySet = New-Object 'System.Collections.Generic.HashSet[string]' (
    [StringComparer]::OrdinalIgnoreCase
)

foreach ($Source in $Sources) {
    try {
        $DlJob = Start-Job -ScriptBlock {
            param($U)
            (Invoke-WebRequest -Uri $U -UseBasicParsing -TimeoutSec 25).Content
        } -ArgumentList $Source.Url

        $DlSpinner = @('[=   ]', '[==  ]', '[=== ]', '[ ===]', '[  ==]', '[   =]')
        $DlTick = 0
        while ($DlJob.State -eq 'Running') {
            $Frame = $DlSpinner[$DlTick % $DlSpinner.Count]
            Write-Host "`r$ESC[95mDownloading $($Source.Name) $Frame$ESC[0m" -NoNewline
            Start-Sleep -Milliseconds 80
            $DlTick++
        }
        Write-Host "`r                                                           `r" -NoNewline

        $Content = Receive-Job -Job $DlJob
        Remove-Job -Job $DlJob -Force

        $Lines = $Content -split '\r?\n'
        $Added = 0

        foreach ($Line in $Lines) {
            $Entry = $Line.Trim()

            if (-not $Entry) { continue }
            if ($Entry.StartsWith('#')) { continue }
            if ($Entry.StartsWith(';')) { continue }

            $Entry = ($Entry -split '\s+', 2)[0].Trim()

            foreach ($ExpandedProxy in (Expand-ProxyEntry -RawEntry $Entry -Schemes $CandidateSchemes)) {
                if ($ProxySet.Add($ExpandedProxy)) {
                    $Added++
                }
            }
        }

        Write-Host "  Added $Added new proxy endpoints." -ForegroundColor DarkGray
    }
    catch {
        Write-Warning "Could not download $($Source.Name): $($_.Exception.Message)"
    }
}

if ($ProxySet.Count -eq 0) {
    Write-Host 'ERROR: No proxy entries downloaded.' -ForegroundColor Red
    exit 1
}

Write-Host
Write-Host "Collected $($ProxySet.Count) unique proxy endpoints across protocols." -ForegroundColor Green

# ============================================
# PREPARE CANDIDATE POOL
# ============================================

$Candidates = @(
    @($ProxySet) |
    Get-Random -Count ([Math]::Min($MaximumCandidates, $ProxySet.Count))
)

$NextCandidateIndex = 0
$UsedProxies = New-Object 'System.Collections.Generic.HashSet[string]' (
    [StringComparer]::OrdinalIgnoreCase
)

# ============================================
# MAIN LOOP: TEST, LOCATE, LAUNCH, ENTER FOR NEXT
# ============================================

while ($true) {
    Write-Host
    Write-Host '[2/3] Testing proxies against YouTube...' -ForegroundColor Cyan
    Write-Host

    $Result = Find-NextWorkingProxy `
        -CandidatePool $Candidates `
        -NextIndexRef ([ref]$NextCandidateIndex) `
        -UsedProxiesSet $UsedProxies `
        -BatchSize $ParallelTests `
        -ConnectTimeout $ConnectTimeoutSeconds `
        -MaxTestTime $MaximumTestSeconds `
        -TestUrl $YouTubeTestUrl

    if (-not $Result) {
        Write-Host
        Write-Host 'ERROR: No more working proxies found in candidate pool.' -ForegroundColor Red
        Write-Host 'Try running the script again later to refresh the proxy list.'
        exit 2
    }

    $LocationInfo = Get-ProxyLocation -ProxyUrl $Result.Proxy
    Show-LockOnExplosion -ProxyUrl $Result.Proxy -LocationInfo $LocationInfo
    Write-Host "  Candidates tested this cycle: $($Result.TestedCount) (Pool progress: $NextCandidateIndex/$($Candidates.Count))"

    Write-Host
    Write-Host '[3/3] Restarting Brave Nightly...' -ForegroundColor Cyan

    try {
        $Launched = Start-BraveWithProxy `
            -BraveExe $env:BRAVE `
            -ProxyUrl $Result.Proxy `
            -LocationInfo $LocationInfo `
            -VideoUrl $env:VIDEO_URL

        if (-not $Launched) {
            exit 3
        }
    }
    catch {
        Write-Host
        Write-Host "ERROR: $($_.Exception.Message)" -ForegroundColor Red
        exit 3
    }

    Write-Host
    Write-Host 'Press ENTER to test and launch the next working proxy, or type Q and press ENTER to quit...' -ForegroundColor Cyan
    $UserInput = [Console]::ReadLine()

    if ($null -eq $UserInput) {
        break
    }

    $TrimmedInput = $UserInput.Trim().ToLowerInvariant()
    if ($TrimmedInput -eq 'q' -or $TrimmedInput -eq 'quit' -or $TrimmedInput -eq 'exit') {
        Write-Host 'Exiting SMS YT.' -ForegroundColor DarkGray
        break
    }
}

exit 0