function step-install-downloadwindowsimage {
    [CmdletBinding()]
    param (
        $OperatingSystemCloudObject = $global:OSDCloudWorkflowInvoke.OperatingSystemCloudObject
    )
    $Error.Clear()
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
    #=================================================
    # Is there an OperatingSystem Object?
    if (-not ($OperatingSystemCloudObject)) {
        Write-OSDCloudStatus -Status FAIL -Message 'No operating system is selected'
        Write-OSDCloudStatus -Status INFO -Message 'Press Ctrl+C to exit OSDCloud'
        Start-Sleep -Seconds 86400
        exit
    }
    #=================================================
    $OperatingSystemFilePath = [string]$OperatingSystemCloudObject.FilePath
    if ([string]::IsNullOrWhiteSpace($OperatingSystemFilePath)) {
        $OperatingSystemFilePath = [string]$OperatingSystemCloudObject.Url
    }
    $OperatingSystemFileName = if ($OperatingSystemCloudObject.FileName) { [string]$OperatingSystemCloudObject.FileName } else { Split-Path $OperatingSystemFilePath -Leaf }
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] OperatingSystemFilePath: $OperatingSystemFilePath"
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] OperatingSystemFileName: $OperatingSystemFileName"
    #=================================================
    # Is there a FilePath?
    if ([string]::IsNullOrWhiteSpace($OperatingSystemFilePath)) {
        Write-OSDCloudStatus -Status FAIL -Message 'The selected operating system has no download URL'
        Write-OSDCloudStatus -Status INFO -Message 'Press Ctrl+C to exit OSDCloud'
        Start-Sleep -Seconds 86400
        exit
    }
    #=================================================
    # Use the selected cache object when initialization found an offline image.
    if ($global:OSDCloudWorkflowInvoke.OperatingSystemCacheObject) {
        $OperatingSystemCachePath = if ($global:OSDCloudWorkflowInvoke.OperatingSystemCacheObject.FullName) { $global:OSDCloudWorkflowInvoke.OperatingSystemCacheObject.FullName } else { [string]$global:OSDCloudWorkflowInvoke.OperatingSystemCacheObject }
        foreach ($move in @($global:OSDCloudWorkflowInvoke.PreinstallDriveLetterReassignments | Where-Object { $_.Released -eq $true })) {
            if ($OperatingSystemCachePath.StartsWith("$($move.OriginalDriveLetter)\", [System.StringComparison]::OrdinalIgnoreCase)) {
                $OperatingSystemCachePath = $move.DriveLetter + $OperatingSystemCachePath.Substring(2)
                break
            }
        }
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Testing selected OperatingSystem cache path: $OperatingSystemCachePath"
        if (Test-Path -LiteralPath $OperatingSystemCachePath) {
            $global:OSDCloudWorkflowInvoke.FileInfoWindowsImage = Invoke-OSDCloudTimedOperation -Name stepOSCopy -Action {
                Get-Item -LiteralPath $OperatingSystemCachePath
            }
            $global:OSDCloudWorkflowInvoke.WindowsImagePath = $global:OSDCloudWorkflowInvoke.FileInfoWindowsImage.FullName
            Set-OSDCloudAcquisitionResult -Content OS -Bytes $global:OSDCloudWorkflowInvoke.FileInfoWindowsImage.Length
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Using cached Windows image: $($global:OSDCloudWorkflowInvoke.WindowsImagePath)"
            Write-OSDCloudStatus -Status PASS -Message 'Using the Windows image from the local cache' -Detail "$($global:OSDCloudWorkflowInvoke.WindowsImagePath)"
            return
        }
    }
    #=================================================
    # Is it reachable online?
    $IsOnline = $false
    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Testing OperatingSystem download URL with HEAD request."
        $WebRequest = Invoke-WebRequest -Uri $OperatingSystemFilePath -UseBasicParsing -Method Head
        if ($WebRequest.StatusCode -eq 200) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] OperatingSystem download URL is reachable online."
            Write-OSDCloudStatus -Status PASS -Message 'Windows image is available online'
            $IsOnline = $true
        }
    }
    catch {
        Write-OSDCloudStatus -Status INFO -Message 'Windows image is not available online'
    }
    #=================================================
    # Does the file exist on a Drive?
    $IsOffline = $false
    $FileName = $OperatingSystemFileName
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Searching local drives for OperatingSystem file: $FileName"
    $MatchingFiles = @()
    $driveMap = @(Get-OSDCloudDriveMap)
    $MatchingFiles = Get-PSDrive -PSProvider FileSystem | Where-Object {
        $driveLetter = $_.Name
        -not @($driveMap | Where-Object { $_.DriveLetter -in @($driveLetter, '*') -and -not $_.IsUsable }).Count
    } | ForEach-Object {
        Get-ChildItem "$($_.Name):\OSDCloud\OS\" -Include "$FileName" -File -Recurse -Force -ErrorAction Ignore
    }

    if ($MatchingFiles) {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Offline OperatingSystem matches found: $(@($MatchingFiles).Count)"
        Write-OSDCloudStatus -Status PASS -Message 'Windows image is in the local cache'
        $FileInfo = $MatchingFiles | Select-Object -First 1
        $IsOffline = $true
    }
    else {
        Write-OSDCloudStatus -Status INFO -Message 'Windows image is not in the local cache'
    }
    #=================================================
    # Nothing to do if it is unavailable online and offline
    if ($IsOnline -eq $false -and $IsOffline -eq $false) {
        Write-OSDCloudStatus -Status FAIL -Message 'Windows image is not available online or in the local cache'
        Write-OSDCloudStatus -Status INFO -Message 'Press Ctrl+C to exit OSDCloud'
        Start-Sleep -Seconds 86400
        exit
    }
    if ($FileInfo) {
        $global:OSDCloudWorkflowInvoke.FileInfoWindowsImage = Invoke-OSDCloudTimedOperation -Name stepOSCopy -Action { $FileInfo }
        $global:OSDCloudWorkflowInvoke.WindowsImagePath = $global:OSDCloudWorkflowInvoke.FileInfoWindowsImage.FullName
        Set-OSDCloudAcquisitionResult -Content OS -Bytes $FileInfo.Length
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Using offline Windows image: $($global:OSDCloudWorkflowInvoke.WindowsImagePath)"
        Write-OSDCloudStatus -Status PASS -Message 'Using the Windows image from the local cache' -Detail "$($global:OSDCloudWorkflowInvoke.WindowsImagePath)"
        return
    }
    #=================================================
    # Create Download Directory
    $DownloadPath = "C:\OSDCloud\OS"
    $ItemParams = @{
        ErrorAction = 'SilentlyContinue'
        Force       = $true
        ItemType    = 'Directory'
        Path        = $DownloadPath
    }
    if (!(Test-Path $ItemParams.Path -ErrorAction SilentlyContinue)) {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Creating download path: $($ItemParams.Path)"
        New-Item @ItemParams | Out-Null
    }
    #=================================================
    # Is there a USB drive available?
    $USBDrive = Get-DeviceUSBVolume | Where-Object { ($_.FileSystemLabel -match "OSDCloud|USB-DATA") } | `
                Where-Object { $_.SizeGB -ge 16 } | Where-Object { $_.SizeRemainingGB -ge 10 } | Select-Object -First 1

    Write-OSDCloudStatus -Status INFO -Message 'Windows image source' -LogOnly -Detail $OperatingSystemFilePath

    # Returns nothing when Connected Cache is not configured or cannot be used
    $connectedCacheDownload = {
        param ($DestinationDirectory)
        if (-not $env:OSDCLOUD_DOCACHEHOST) { return }
        $algorithm = if ($OperatingSystemCloudObject.Sha256) { 'SHA256' } else { 'SHA1' }
        $expectedSize = [long]0
        $null = [long]::TryParse([string]$OperatingSystemCloudObject.Size, [ref]$expectedSize)
        Save-OSDCloudConnectedCacheFile -SourceUrl $OperatingSystemFilePath -DestinationPath (Join-Path $DestinationDirectory $FileName) `
            -ExpectedHash ([string]$OperatingSystemCloudObject.$algorithm) -Algorithm $algorithm -ExpectedSize $expectedSize
    }

    if ($USBDrive) {
        $USBDownloadPath = "$($USBDrive.DriveLetter):\OSDCloud\OS\$($OperatingSystemCloudObject.OperatingSystem)"
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] USB cache drive selected: $($USBDrive.DriveLetter); USBDownloadPath: $USBDownloadPath"
        Write-OSDCloudStatus -Status INFO -Message 'Downloading the Windows image to the USB drive' -Detail $USBDownloadPath

        if (-not (Test-Path $USBDownloadPath)) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Creating USB download path: $USBDownloadPath"
            $null = New-Item -Path $USBDownloadPath -ItemType Directory -Force
        }
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Downloading Windows image to USB cache."
        $SaveWebFile = Invoke-OSDCloudTimedOperation -Name stepOSCache -CachedFilePath (Join-Path $USBDownloadPath $FileName) -Action {
            try { $cachedDownload = & $connectedCacheDownload $USBDownloadPath }
            catch {
                # The download helper below has no stall timeout, so a failed cache download ends here
                Write-OSDCloudStatus -Status WARN -Message "$($_.Exception.Message)"
                return
            }
            if ($cachedDownload) { return $cachedDownload }
            Invoke-RecastOSDDownloadFile -SourceUrl $OperatingSystemFilePath -DestinationDirectory "$USBDownloadPath" -DestinationName $FileName
        }

        if ($SaveWebFile) {
            Set-OSDCloudAcquisitionResult -Content OS -Bytes $SaveWebFile.Length
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Copying cached Windows image from $($SaveWebFile.FullName) to $DownloadPath."
            Write-OSDCloudStatus -Status INFO -Message 'Copying the Windows image to the local disk' -Detail $DownloadPath
            $null = Invoke-OSDCloudTimedOperation -Name stepOSCopy -Action {
                Copy-Item -Path $SaveWebFile.FullName -Destination $DownloadPath -Force
            }
            $FileInfo = Get-Item "$DownloadPath\$($SaveWebFile.Name)"
        }
    }
    else {
        # $SaveWebFile is a FileInfo Object, not a path
        Write-OSDCloudStatus -Status INFO -Message 'Downloading the Windows image' -Detail $DownloadPath
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Downloading Windows image directly to $DownloadPath."
        $SaveWebFile = Invoke-OSDCloudTimedOperation -Name stepOSDownload -CachedFilePath (Join-Path $DownloadPath $FileName) -Action {
            try { $cachedDownload = & $connectedCacheDownload $DownloadPath }
            catch {
                Write-OSDCloudStatus -Status WARN -Message "$($_.Exception.Message)"
                return
            }
            if ($cachedDownload) { return $cachedDownload }
            Invoke-RecastOSDDownloadFile -SourceUrl $OperatingSystemFilePath -DestinationDirectory $DownloadPath -ErrorAction Stop
        }
        $FileInfo = $SaveWebFile
    }
    #=================================================
    # Do we have FileInfo for the downloaded file?
    if (-not ($FileInfo)) {
        Write-OSDCloudStatus -Status FAIL -Message 'Windows image could not be downloaded'
        Write-OSDCloudStatus -Status INFO -Message 'Press Ctrl+C to exit OSDCloud'
        Start-Sleep -Seconds 86400
        exit
    }
    #=================================================
    # Store this as a FileInfo Object
    $global:OSDCloudWorkflowInvoke.FileInfoWindowsImage = $FileInfo
    $global:OSDCloudWorkflowInvoke.WindowsImagePath = $global:OSDCloudWorkflowInvoke.FileInfoWindowsImage.FullName
    Set-OSDCloudAcquisitionResult -Content OS -Bytes $FileInfo.Length
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Downloaded Windows image path: $($global:OSDCloudWorkflowInvoke.WindowsImagePath)"
    Write-OSDCloudStatus -Status PASS -Message 'Windows image downloaded' -Detail "$($global:OSDCloudWorkflowInvoke.WindowsImagePath)"
    #=================================================
    # Check the File Hash
    if ($OperatingSystemCloudObject.Sha1) {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Validating SHA1 hash for $($FileInfo.FullName)."
        Write-OSDCloudStatus -Status INFO -Message 'Verifying the Windows image SHA1'
        $FileHash = (Get-FileHash -Path $FileInfo.FullName -Algorithm SHA1).Hash
        Write-OSDCloudStatus -Status INFO -Message "Expected SHA1: $($OperatingSystemCloudObject.Sha1)" -LogOnly
        Write-OSDCloudStatus -Status INFO -Message "Actual SHA1:   $FileHash" -LogOnly

        if ($OperatingSystemCloudObject.Sha1 -notmatch $FileHash) {
            Write-OSDCloudStatus -Status FAIL -Message 'This operating system cannot be deployed'
            Write-OSDCloudStatus -Status FAIL -Message 'Downloaded Windows image does not match the SHA1 hash from Microsoft'
            Write-OSDCloudStatus -Status INFO -Message 'Press Ctrl+C to exit OSDCloud'
            Start-Sleep -Seconds 86400
        }
        else {
            Write-OSDCloudStatus -Status PASS -Message 'Windows image SHA1 verified'
        }
    }
    if ($OperatingSystemCloudObject.Sha256) {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Validating SHA256 hash for $($FileInfo.FullName)."
        Write-OSDCloudStatus -Status INFO -Message 'Verifying the Windows image SHA256'
        $FileHash = (Get-FileHash -Path $FileInfo.FullName -Algorithm SHA256).Hash
        Write-OSDCloudStatus -Status INFO -Message "Expected SHA256: $($OperatingSystemCloudObject.Sha256)" -LogOnly
        Write-OSDCloudStatus -Status INFO -Message "Actual SHA256:   $FileHash" -LogOnly

        if ($OperatingSystemCloudObject.Sha256 -notmatch $FileHash) {
            Write-OSDCloudStatus -Status FAIL -Message 'This operating system cannot be deployed'
            Write-OSDCloudStatus -Status FAIL -Message 'Downloaded Windows image does not match the SHA256 hash from Microsoft'
            Write-OSDCloudStatus -Status INFO -Message 'Press Ctrl+C to exit OSDCloud'
            Start-Sleep -Seconds 86400
        }
        else {
            Write-OSDCloudStatus -Status PASS -Message 'Windows image SHA256 verified'
        }
    }
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
