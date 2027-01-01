function ConvertTo-OSDCloudConnectedCacheHost {
    <#
    .SYNOPSIS
    Parses a Microsoft Connected Cache host value.

    .DESCRIPTION
    Accepts a DNS name or IPv4 address with an optional port. Schemes, paths,
    queries, credentials, spaces, lists and IPv6 addresses are rejected.

    .PARAMETER Value
    Host value, normally $env:OSDCLOUD_DOCACHEHOST.

    .EXAMPLE
    ConvertTo-OSDCloudConnectedCacheHost -Value 'mcc.contoso.com:8080'
    Returns the Host, Port and Authority of the cache.

    .OUTPUTS
    PSCustomObject with Host, Port and Authority, or $null when the value is invalid.

    .NOTES
    The same rule is applied by OSDCloudBoot when the setting is saved.
    #>
    [CmdletBinding()]
    param (
        [AllowNull()]
        [AllowEmptyString()]
        [string]$Value
    )
    $Error.Clear()
    $text = ([string]$Value).Trim()
    $pattern = '\A(?<host>[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9-]{0,61}[A-Za-z0-9])?)*)(?::(?<port>[0-9]{1,5}))?\z'
    if ($text -notmatch $pattern) { return $null }

    $hostName = $Matches['host']
    $portText = [string]$Matches['port']
    if ($hostName.Length -gt 253) { return $null }
    # A value made only of digits and dots has to be a complete IPv4 address
    if ($hostName -match '\A[0-9.]+\z') {
        $octets = $hostName.Split('.')
        if ($octets.Count -ne 4 -or @($octets | Where-Object { $_.Length -gt 3 -or [int]$_ -gt 255 }).Count) { return $null }
    }
    $port = 80
    if ($portText) {
        $port = [int]$portText
        if ($port -lt 1 -or $port -gt 65535) { return $null }
    }
    [pscustomobject]@{
        Host      = $hostName
        Port      = $port
        Authority = if ($portText) { "${hostName}:$port" } else { $hostName }
    }
}

function Test-OSDCloudConnectedCachePort {
    <#
    .SYNOPSIS
    Tests whether a cache host accepts a TCP connection.

    .DESCRIPTION
    Attempts a single TCP connection and returns $false on any failure.

    .PARAMETER HostName
    DNS name or IPv4 address of the cache.

    .PARAMETER Port
    TCP port of the cache.

    .PARAMETER TimeoutMilliseconds
    Connection timeout.

    .EXAMPLE
    Test-OSDCloudConnectedCachePort -HostName 'mcc.contoso.com' -Port 80

    .OUTPUTS
    System.Boolean

    .NOTES
    Never throws.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter(Mandatory)]
        [string]$HostName,

        [int]$Port = 80,

        [int]$TimeoutMilliseconds = 3000
    )
    $Error.Clear()
    $client = New-Object System.Net.Sockets.TcpClient
    try {
        return [bool]($client.ConnectAsync($HostName, $Port).Wait($TimeoutMilliseconds) -and $client.Connected)
    }
    catch {
        Write-Verbose "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] $($_.Exception.Message)"
        return $false
    }
    finally {
        $client.Close()
    }
}

function Test-OSDCloudConnectedCacheSystemProxy {
    <#
    .SYNOPSIS
    Tests whether a system web proxy is configured.

    .DESCRIPTION
    Uses the same check as Invoke-RecastOSDDownloadFile.

    .EXAMPLE
    Test-OSDCloudConnectedCacheSystemProxy

    .OUTPUTS
    System.Boolean

    .NOTES
    Internal helper.
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param ()
    $Error.Clear()
    [bool](([System.Net.WebRequest]::DefaultWebProxy).Address)
}

function Invoke-OSDCloudConnectedCacheCurl {
    <#
    .SYNOPSIS
    Runs curl.exe and returns its exit code.

    .DESCRIPTION
    Keeps curl output on the host so that only the exit code is returned.

    .PARAMETER ArgumentList
    Arguments passed to curl.exe.

    .PARAMETER Highlight
    Shows the curl progress meter in green, used while downloading from a cache.

    .EXAMPLE
    Invoke-OSDCloudConnectedCacheCurl -ArgumentList '--version'

    .OUTPUTS
    System.Int32

    .NOTES
    Internal helper.
    #>
    [CmdletBinding()]
    [OutputType([int])]
    param (
        [Parameter(Mandatory)]
        [string[]]$ArgumentList,

        [switch]$Highlight
    )
    $Error.Clear()
    # curl writes its progress straight to the console, so the console color is what changes it
    $previousColor = $null
    if ($Highlight) {
        try {
            $previousColor = [Console]::ForegroundColor
            [Console]::ForegroundColor = [ConsoleColor]::Green
        }
        catch { Write-Verbose "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] $($_.Exception.Message)" }
    }
    try {
        & curl.exe @ArgumentList | Out-Host
        return [int]$LASTEXITCODE
    }
    finally {
        # A redirected or missing console reports a value that cannot be set back
        if ($null -ne $previousColor -and [Enum]::IsDefined([ConsoleColor], $previousColor)) {
            [Console]::ForegroundColor = $previousColor
        }
        elseif ($Highlight) { [Console]::ResetColor() }
    }
}

function Save-OSDCloudConnectedCacheFile {
    <#
    .SYNOPSIS
    Downloads a Microsoft Delivery Optimization file through a Connected Cache.

    .DESCRIPTION
    Requests the file from the cache as
    http://<cache><path>?cacheHostOrigin=<original host>. When an attempt makes
    no progress, the download resumes from the other source, switching between
    the cache and the original host. The file is written to <DestinationPath>.partial
    and renamed only after its hash matches.

    Returns nothing when the cache cannot be used, so the caller can continue with
    its normal download. Throws when a cache download started and could not finish.

    .PARAMETER SourceUrl
    Original download URL on dl.delivery.mp.microsoft.com.

    .PARAMETER DestinationPath
    Full path of the downloaded file.

    .PARAMETER ExpectedHash
    Catalog hash of the file. Without a hash the cache is not used.

    .PARAMETER Algorithm
    Hash algorithm of ExpectedHash.

    .PARAMETER ExpectedSize
    Catalog size in bytes. 0 when unknown.

    .PARAMETER CacheHost
    Connected Cache host with optional port.

    .PARAMETER NoProgressTimeoutSeconds
    Gives up after this long without the file growing.

    .PARAMETER MaxRestart
    Number of times the file can be discarded and started again.

    .EXAMPLE
    Save-OSDCloudConnectedCacheFile -SourceUrl $url -DestinationPath 'C:\OSDCloud\OS\install.esd' -ExpectedHash $sha256 -CacheHost 'mcc.contoso.com'

    .OUTPUTS
    System.IO.FileInfo

    .NOTES
    The cache URL is the form Delivery Optimization clients use. It is plain HTTP;
    the hash check protects the content.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [string]$SourceUrl,

        [Parameter(Mandatory)]
        [string]$DestinationPath,

        [AllowNull()]
        [AllowEmptyString()]
        [string]$ExpectedHash,

        [ValidateSet('SHA256', 'SHA1')]
        [string]$Algorithm = 'SHA256',

        [long]$ExpectedSize = 0,

        [string]$CacheHost = $env:OSDCLOUD_DOCACHEHOST,

        [int]$NoProgressTimeoutSeconds = 600,

        [int]$MaxRestart = 3
    )
    $Error.Clear()
    if ([string]::IsNullOrWhiteSpace($CacheHost)) { return }

    $cache = ConvertTo-OSDCloudConnectedCacheHost -Value $CacheHost
    if (-not $cache) {
        Write-Host -ForegroundColor Green "[$(Get-Date -format s)] [WARN] Microsoft Connected Cache (MCC) host is not valid and is ignored: $CacheHost"
        return
    }
    if ([string]::IsNullOrWhiteSpace($ExpectedHash)) {
        Write-Host -ForegroundColor Green "[$(Get-Date -format s)] [WARN] Microsoft Connected Cache (MCC) is not used because the catalog has no hash for this file"
        return
    }
    $source = $SourceUrl -as [System.Uri]
    if (-not $source -or $source.Host -notmatch '(^|\.)dl\.delivery\.mp\.microsoft\.com$') {
        Write-Verbose "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Source host is not served by Microsoft Connected Cache (MCC): $SourceUrl"
        return
    }
    if (-not (Get-Command -Name 'curl.exe' -ErrorAction Ignore)) { return }
    if (-not (Test-OSDCloudConnectedCachePort -HostName $cache.Host -Port $cache.Port)) {
        Write-Host -ForegroundColor Green "[$(Get-Date -format s)] [WARN] Microsoft Connected Cache (MCC) did not answer, using the original source: $($cache.Authority)"
        return
    }

    $cacheUrl = "http://$($cache.Authority)$($source.AbsolutePath)?cacheHostOrigin=$($source.Host)"
    if ($source.Query) { $cacheUrl += '&' + $source.Query.TrimStart('?') }

    # With a system proxy the original source is left to the caller, which uses WebClient
    $hasProxy = Test-OSDCloudConnectedCacheSystemProxy
    $sources = @(
        [pscustomobject]@{ Name = "Microsoft Connected Cache (MCC) $($cache.Authority)"; Url = $cacheUrl; IsCache = $true }
        if (-not $hasProxy) {
            [pscustomobject]@{ Name = $source.Host; Url = $SourceUrl; IsCache = $false }
        }
    )
    $sources = @($sources)

    $directory = Split-Path -Path $DestinationPath -Parent
    if (-not (Test-Path -LiteralPath $directory)) {
        $null = New-Item -Path $directory -ItemType Directory -Force -ErrorAction Stop
    }
    $partialPath = "$DestinationPath.partial"
    $index = 0
    $restartCount = 0
    $exitCode = 0
    $stallTimer = [System.Diagnostics.Stopwatch]::StartNew()

    while ($true) {
        $current = $sources[$index % $sources.Count]
        $length = [long]0
        if (Test-Path -LiteralPath $partialPath) { $length = [long](Get-Item -LiteralPath $partialPath -Force).Length }
        if ($ExpectedSize -gt 0 -and $length -gt $ExpectedSize) {
            Write-Host -ForegroundColor Green "[$(Get-Date -format s)] [WARN] Partial download is larger than expected and is removed"
            Remove-Item -LiteralPath $partialPath -Force -ErrorAction Stop
            $length = 0
        }

        $isComplete = $ExpectedSize -gt 0 -and $length -eq $ExpectedSize
        $newLength = $length
        if (-not $isComplete) {
            Write-Host -ForegroundColor Green "[$(Get-Date -format s)] Downloading from $($current.Name)"
            $arguments = @(
                '--location', '--fail', '--continue-at', '-', '--connect-timeout', '10',
                '--speed-limit', '102400', '--speed-time', '60',
                '--output', $partialPath, '--url', $current.Url
            )
            if ($current.IsCache) { $arguments = @('--noproxy', '*') + $arguments }
            $exitCode = Invoke-OSDCloudConnectedCacheCurl -ArgumentList $arguments -Highlight:$current.IsCache
            $newLength = [long]0
            if (Test-Path -LiteralPath $partialPath) { $newLength = [long](Get-Item -LiteralPath $partialPath -Force).Length }
            $isComplete = ($ExpectedSize -gt 0 -and $newLength -eq $ExpectedSize) -or
                ($ExpectedSize -le 0 -and $exitCode -eq 0)
        }

        $switchSource = $false
        if ($isComplete -and (Test-Path -LiteralPath $partialPath)) {
            $actualHash = (Get-FileHash -LiteralPath $partialPath -Algorithm $Algorithm -ErrorAction Stop).Hash
            if ($actualHash -eq $ExpectedHash.Trim()) {
                Move-Item -LiteralPath $partialPath -Destination $DestinationPath -Force -ErrorAction Stop
                Write-Host -ForegroundColor Green "[$(Get-Date -format s)] Download completed and $Algorithm verified, last source: $($current.Name)"
                return Get-Item -LiteralPath $DestinationPath -Force
            }
            Write-Host -ForegroundColor Green "[$(Get-Date -format s)] [WARN] $Algorithm mismatch after downloading from $($current.Name), starting again"
            Remove-Item -LiteralPath $partialPath -Force -ErrorAction Stop
            $restartCount++
            $switchSource = $true
        }
        elseif ($exitCode -eq 33) {
            Write-Host -ForegroundColor Green "[$(Get-Date -format s)] [WARN] $($current.Name) did not resume the download, starting again"
            Remove-Item -LiteralPath $partialPath -Force -ErrorAction SilentlyContinue
            $restartCount++
            $switchSource = $true
        }
        elseif ($newLength -gt $length) {
            $stallTimer.Restart()
        }
        else {
            Write-Host -ForegroundColor Green "[$(Get-Date -format s)] [WARN] No progress from $($current.Name) (curl exit code $exitCode)"
            Start-Sleep -Seconds 5
            $switchSource = $true
        }

        if ($switchSource) {
            if ($hasProxy) {
                Remove-Item -LiteralPath $partialPath -Force -ErrorAction SilentlyContinue
                Write-Host -ForegroundColor Green "[$(Get-Date -format s)] [WARN] Microsoft Connected Cache (MCC) download failed, using the original source through the system proxy"
                return
            }
            $index++
        }
        if ($restartCount -gt $MaxRestart -or $stallTimer.Elapsed.TotalSeconds -ge $NoProgressTimeoutSeconds) {
            $received = [long]0
            if (Test-Path -LiteralPath $partialPath) { $received = [long](Get-Item -LiteralPath $partialPath -Force).Length }
            throw "Download incomplete using Microsoft Connected Cache (MCC) $($cache.Authority) and $($source.Host): $received bytes received, $restartCount restart(s), last curl exit code $exitCode."
        }
    }
}
