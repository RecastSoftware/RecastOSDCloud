function step-Save-WindowsDriver-DriverPack {
    [CmdletBinding()]
    param (
        [System.String]
        $DriverPackName = $global:OSDCloudWorkflowInvoke.DriverPackName,

        $DriverPackCloudObject = $global:OSDCloudWorkflowInvoke.DriverPackCloudObject,

        [switch]$PreOOBE
    )
    #=================================================
    $Error.Clear()
    $ProgressPhase = 'Starting driver pack staging'

    try {
    $deferToPreOOBE = $PreOOBE -and @($global:OSDCloudDeploy.WorkflowTaskObject.steps | Where-Object {
        $_.command -eq 'step-update-osdcloudpost' -and $_.skip -ne $true -and $_.disable -ne $true
    }).Count -eq 1
    if ($deferToPreOOBE) {
        $manifestPath = 'C:\Windows\Setup\Scripts\OSDCloudPreOOBE.DriverPack.json'
        if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
            Remove-Item -LiteralPath $manifestPath -Force -ErrorAction Stop
        }
    }
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
    #=================================================
    $Step = $global:OSDCloudCurrentStep
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPackName: $DriverPackName"
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPackCloudObject.Url: $($DriverPackCloudObject.Url)"
    Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DriverPack: $DriverPackName"

    if ($global:OSDCloudWorkflowInvoke.ModelDriversCacheObject) {
        $ProgressPhase = 'Staging cached ModelDrivers'
        $global:OSDCloudWorkflowInvoke.ModelDriversStaged = $false
        $modelDriversPath = Resolve-OSDCoreModelDriversPath -CacheObject $global:OSDCloudWorkflowInvoke.ModelDriversCacheObject
        if (-not $modelDriversPath) {
            Write-Host -ForegroundColor DarkYellow "[$(Get-Date -format s)] [WARN] ModelDrivers source is no longer available"
            return
        }
        $expandPath = 'C:\Windows\Temp\osdcloud-driverpack-expand'
        if (Test-Path -LiteralPath $expandPath) {
            Write-Host -ForegroundColor DarkYellow "[$(Get-Date -format s)] [WARN] ModelDrivers not staged. Destination already exists:"
            Write-Host -ForegroundColor DarkGray "  $expandPath"
            return
        }
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Copying ModelDrivers from:"
        Write-Host -ForegroundColor DarkGray "  $modelDriversPath"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] to:"
        Write-Host -ForegroundColor DarkGray "  $expandPath"
        New-Item -Path $expandPath -ItemType Directory -ErrorAction Stop | Out-Null
        Invoke-OSDCloudTimedOperation -Name stepDriverPackCopy -Action {
            Get-ChildItem -LiteralPath $modelDriversPath -Force -ErrorAction Stop |
            ForEach-Object {
                Copy-Item -LiteralPath $_.FullName -Destination $expandPath -Recurse -Force -ErrorAction Stop
            }
        }
        $InfCount = @(Get-ChildItem -LiteralPath $expandPath -Recurse -File -Filter '*.inf' -ErrorAction Stop).Count
        if ($InfCount -eq 0) {
            Write-Host -ForegroundColor DarkYellow "[$(Get-Date -format s)] [WARN] ModelDrivers not staged. No INF files found:"
            Write-Host -ForegroundColor DarkYellow "  $modelDriversPath"
            Remove-Item -LiteralPath $expandPath -Recurse -Force -ErrorAction SilentlyContinue
            return
        }
        $global:OSDCloudWorkflowInvoke.ModelDriversStaged = $true
        try {
            $stagedBytes = (Get-ChildItem -LiteralPath $expandPath -Recurse -File -Force -ErrorAction Stop |
                Measure-Object -Property Length -Sum -ErrorAction Stop).Sum
            Set-OSDCloudAcquisitionResult -Content DriverPack -Bytes $stagedBytes
        }
        catch {
            Write-Warning "Could not measure staged ModelDrivers: $($_.Exception.Message)"
        }
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Staged $InfCount INF file(s):"
        Write-Host -ForegroundColor DarkGray "  $expandPath"
        return
    }

    # Is DriverPackName set to None?
    if ($DriverPackName -eq 'None') {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPackName bypass is None."
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DriverPack: None"
        return
    }
    #=================================================
    # Is DriverPackName set to Microsoft Update Catalog?
    if ($DriverPackName -eq 'Microsoft Update Catalog') {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPackName bypass is Microsoft Update Catalog."
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DriverPack: Microsoft Update Catalog"
        return
    }
    #=================================================
    # Is there a DriverPack Object?
    if (-not ($DriverPackCloudObject)) {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPackCloudObject was not provided."
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DriverPack: Not selected"
        return
    }
    #=================================================
    # Is there a URL?
    if (-not $($DriverPackCloudObject.Url)) {
        Write-Host -ForegroundColor DarkYellow "[$(Get-Date -format s)] [WARN] Skipping DriverPack. No download URL."
        return
    }
    if (-not $DriverPackCloudObject.FileName) {
        Write-Host -ForegroundColor DarkYellow "[$(Get-Date -format s)] [WARN] Skipping DriverPack. No file name."
        return
    }
    #=================================================
    # Is it reachable online?
    $IsOnline = $false
    $ProgressPhase = 'Checking driver pack URL availability'
    Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Testing DriverPack URL:"
    Write-Host -ForegroundColor DarkGray "  $($DriverPackCloudObject.Url)"
    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Testing DriverPack URL with HEAD request."
        $WebRequest = Invoke-WebRequest -Uri $DriverPackCloudObject.Url -UseBasicParsing -Method Head -ErrorAction Stop
        if ($WebRequest.StatusCode -eq 200) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPack URL is reachable online."
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DriverPack is available online"
            $IsOnline = $true
        }
        else {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DriverPack is not available online (HTTP $($WebRequest.StatusCode))"
        }
    }
    catch {
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DriverPack is not available online: $($_.Exception.Message)"
    }
    #=================================================
    # Does the file exist on a Drive?
    $IsOffline = $false
    $FileName = $DriverPackCloudObject.FileName
    $ProgressPhase = 'Searching local driver pack caches'
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Searching local drives for DriverPack file: $FileName"
    $MatchingFiles = @()
    $driveMap = @(Get-OSDCloudDriveMap)
    $MatchingFiles = Get-PSDrive -PSProvider FileSystem | Where-Object {
        $driveLetter = $_.Name
        -not @($driveMap | Where-Object { $_.DriveLetter -in @($driveLetter, '*') -and -not $_.IsUsable }).Count
    } | ForEach-Object {
        Get-ChildItem "$($_.Name):\OSDCloud\DriverPacks\" -Include "$FileName" -File -Recurse -Force -ErrorAction Ignore
    }

    if ($MatchingFiles) {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Offline DriverPack matches found: $(@($MatchingFiles).Count)"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Found $(@($MatchingFiles).Count) DriverPack(s) in local cache"
        $IsOffline = $true
    }
    else {
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DriverPack is not in local cache"
    }
    #=================================================
    # Nothing to do if it is unavailable online and offline
    if ($IsOnline -eq $false -and $IsOffline -eq $false) {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPack unavailable online and offline. Skipping save."
        Write-Host -ForegroundColor DarkYellow "[$(Get-Date -format s)] [WARN] Skipping DriverPack. Not available online or in local cache."
        return
    }
    #=================================================
    # Variables
    $LogPath = "C:\Windows\Temp\osdcloud-logs"
    $Manufacturer = $DriverPackCloudObject.Manufacturer
    $ScriptsPath = "C:\Windows\Setup\Scripts"
    $SetupCompleteCmd = "$ScriptsPath\SetupComplete.cmd"
    $SetupSpecializeCmd = "C:\Windows\Temp\osdcloud\SetupSpecialize.cmd"
    $Url = $DriverPackCloudObject.Url
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Manufacturer: $Manufacturer; Download URL: $Url; LogPath: $LogPath"
    #=================================================
    # Create Download Directory
    $DownloadPath = "C:\Windows\Temp\osdcloud-driverpack-download"
    $Params = @{
        ErrorAction = 'SilentlyContinue'
        Force       = $true
        ItemType    = 'Directory'
        Path        = $DownloadPath
    }
    if (!(Test-Path $Params.Path -ErrorAction SilentlyContinue)) {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Creating driver pack download path: $($Params.Path)"
        $Params.ErrorAction = 'Stop'
        New-Item @Params | Out-Null
    }
    #=================================================
    $FileInfo = $null
    if (-not $IsOnline -and $MatchingFiles) {
        $ProgressPhase = 'Reusing an offline driver pack copy'
        $CachedFile = $MatchingFiles | Select-Object -First 1
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Copying DriverPack from local cache:"
        Write-Host -ForegroundColor DarkGray "  $($CachedFile.FullName)"
        $null = Invoke-OSDCloudTimedOperation -Name stepDriverPackCopy -Action {
            Copy-Item -LiteralPath $CachedFile.FullName -Destination $DownloadPath -Force -ErrorAction Stop
        }
        $FileInfo = Get-Item -LiteralPath (Join-Path $DownloadPath $CachedFile.Name) -ErrorAction Stop
    }
    #=================================================
    # Is there a USB drive available?
    $USBDrive = $null
    if (-not $FileInfo) {
        $ProgressPhase = 'Finding a USB driver pack cache'
        $USBDrive = Get-DeviceUSBVolume | Where-Object { ($_.FileSystemLabel -match "OSDCloud|USB-DATA") } | `
                    Where-Object { $_.SizeGB -ge 16 } | Where-Object { $_.SizeRemainingGB -ge 10 } | Select-Object -First 1
    }

    if ($FileInfo) {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Using offline driver pack: $($FileInfo.FullName)"
    }
    elseif ($USBDrive) {
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DriverPack URL:"
        Write-Host -ForegroundColor DarkGray "  $($DriverPackCloudObject.Url)"
        $USBDownloadPath = "$($USBDrive.DriveLetter):\OSDCloud\DriverPacks\$Manufacturer"
        $ProgressPhase = "Using USB driver pack cache at $USBDownloadPath"
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] USB cache drive selected: $($USBDrive.DriveLetter); USBDownloadPath: $USBDownloadPath"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Local cache (USB):"
        Write-Host -ForegroundColor DarkGray "  $USBDownloadPath"

        $FileInfo = $null
        try {
            if (-not (Test-Path -LiteralPath $USBDownloadPath -ErrorAction Stop)) {
                Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Creating USB driver pack download path: $USBDownloadPath"
                $null = New-Item -Path $USBDownloadPath -ItemType Directory -Force -ErrorAction Stop
            }
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Downloading DriverPack to USB cache."
            $SaveWebFile = Invoke-OSDCloudTimedOperation -Name stepDriverPackCache -CachedFilePath (Join-Path $USBDownloadPath $FileName) -Action {
                Invoke-RecastOSDDownloadFile -SourceUrl $DriverPackCloudObject.Url -DestinationDirectory $USBDownloadPath -DestinationName $FileName -ErrorAction Stop
            }
            if ($SaveWebFile) {
                Set-OSDCloudAcquisitionResult -Content DriverPack -Bytes $SaveWebFile.Length
                Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Copying cached DriverPack from $($SaveWebFile.FullName) to $DownloadPath."
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Copying DriverPack from:"
                Write-Host -ForegroundColor DarkGray "  $($SaveWebFile.FullName)"
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] to:"
                Write-Host -ForegroundColor DarkGray "  $DownloadPath"
                $null = Invoke-OSDCloudTimedOperation -Name stepDriverPackCopy -Action {
                    Copy-Item -LiteralPath $SaveWebFile.FullName -Destination $DownloadPath -Force -ErrorAction Stop
                }
                $FileInfo = Get-Item -LiteralPath (Join-Path $DownloadPath $SaveWebFile.Name) -ErrorAction Stop
            }
        }
        catch {
            Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] Local cache (USB) failed: $($_.Exception.Message)"
        }
        if (-not $FileInfo) {
            $ProgressPhase = "Downloading driver pack to $DownloadPath"
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Downloading to:"
            Write-Host -ForegroundColor DarkGray "  $DownloadPath"
            $SaveWebFile = Invoke-OSDCloudTimedOperation -Name stepDriverPackDownload -CachedFilePath (Join-Path $DownloadPath $FileName) -Action {
                Invoke-RecastOSDDownloadFile -SourceUrl $DriverPackCloudObject.Url -DestinationDirectory $DownloadPath -DestinationName $FileName -ErrorAction Stop
            }
            $FileInfo = $SaveWebFile
        }
    }
    else {
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DriverPack URL:"
        Write-Host -ForegroundColor DarkGray "  $($DriverPackCloudObject.Url)"
        $ProgressPhase = "Downloading driver pack to $DownloadPath"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Downloading to:"
        Write-Host -ForegroundColor DarkGray "  $DownloadPath"
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Downloading DriverPack directly to $DownloadPath."
        $SaveWebFile = Invoke-OSDCloudTimedOperation -Name stepDriverPackDownload -CachedFilePath (Join-Path $DownloadPath $FileName) -Action {
            Invoke-RecastOSDDownloadFile -SourceUrl $DriverPackCloudObject.Url -DestinationDirectory $DownloadPath -ErrorAction Stop
        }
        $FileInfo = $SaveWebFile
    }
    #=================================================
    # Verify download
    if (-not $FileInfo -or -not (Test-Path -LiteralPath $FileInfo.FullName -PathType Leaf)) {
        Write-Host -ForegroundColor DarkYellow "[$(Get-Date -format s)] [WARN] DriverPack could not be downloaded: $FileName"
        return
    }
    $OutFileObject = Get-Item -LiteralPath $FileInfo.FullName -ErrorAction Stop
    Set-OSDCloudAcquisitionResult -Content DriverPack -Bytes $OutFileObject.Length
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Downloaded DriverPack file: $($OutFileObject.FullName); Extension: $($OutFileObject.Extension)"
    $ProgressPhase = 'Validating downloaded driver pack'
    Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DriverPack ($([math]::Round($OutFileObject.Length / 1MB)) MB):"
    Write-Host -ForegroundColor DarkGray "  $($OutFileObject.FullName)"
    # Store this as a FileInfo Object
    $MetadataPath = "$($OutFileObject.FullName).json"
    $DriverPackCloudObject | ConvertTo-Json | Out-File $MetadataPath -Encoding ascii -Width 2000 -Force -ErrorAction Stop
    #=================================================
    # Expand the DriverPack
    $DownloadedFile = $OutFileObject.FullName
    if ($deferToPreOOBE -and (
        ($OutFileObject.Extension -eq '.exe' -and $DriverPackCloudObject.Manufacturer -match 'Lenovo') -or
        ($OutFileObject.Extension -eq '.msi' -and $OutFileObject.Name -match 'surface')
    )) {
        Save-OSDCloudPreOOBEDriverManifest -Package $OutFileObject -Manufacturer $DriverPackCloudObject.Manufacturer
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DriverPack installation deferred to OSDCloud Post PreOOBE:"
        Write-Host -ForegroundColor DarkGray "  $DownloadedFile"
        return
    }
    $ExpandPath = 'C:\Windows\Temp\osdcloud-driverpack-expand'
    if (-not (Test-Path "$ExpandPath")) {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Creating driver pack expand path: $ExpandPath"
        New-Item $ExpandPath -ItemType Directory -Force -ErrorAction Stop | Out-Null
    }
    $removeExistingPath = {
        param (
            [System.String]
            $Path
        )

        if (Test-Path -LiteralPath $Path) {
            Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
    #=================================================
    #   Cab
    #=================================================
    if ($OutFileObject.Extension -eq '.cab') {
        $ProgressPhase = "Expanding CAB driver pack to $ExpandPath"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Expanding CAB DriverPack to:"
        Write-Host -ForegroundColor DarkGray "  $ExpandPath"
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Expanding CAB DriverPack: $DownloadedFile"
        $extractionExitCode = Invoke-OSDCloudTimedOperation -Name stepDriverPackExpand -Action {
            Expand -R "$DownloadedFile" -F:* "$ExpandPath" | Out-Null
            $LASTEXITCODE
        }
        if ($extractionExitCode -ne 0) {
            Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] CAB extraction failed (exit code $extractionExitCode). Skipping DriverPack."
            & $removeExistingPath -Path $ExpandPath
            return
        }

        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Applying drivers"
        $ProgressPhase = 'Applying CAB driver pack'
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Running Add-WindowsDriver for CAB DriverPack."
        Add-WindowsDriver -Path "C:\" -Driver $ExpandPath -Recurse -ForceUnsigned -LogPath "$LogPath\dism-add-windowsdriver-driverpack.log" -ErrorAction Stop | Out-Null

        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Removing temporary files"
        & $removeExistingPath -Path "C:\Windows\Temp\osdcloud-driverpack-download"

        & $removeExistingPath -Path $ExpandPath

        & $removeExistingPath -Path "C:\Drivers"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] CAB DriverPack complete"
        return
    }
    #=================================================
    #   Zip
    #=================================================
    if ($OutFileObject.Extension -eq '.zip') {
        $ProgressPhase = "Expanding ZIP driver pack to $ExpandPath"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Expanding ZIP DriverPack to:"
        Write-Host -ForegroundColor DarkGray "  $ExpandPath"
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Expanding ZIP DriverPack: $DownloadedFile"
        Invoke-OSDCloudTimedOperation -Name stepDriverPackExpand -Action {
            Expand-Archive -Path $DownloadedFile -DestinationPath $ExpandPath -Force
        }

        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Applying drivers"
        $ProgressPhase = 'Applying ZIP driver pack'
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Running Add-WindowsDriver for ZIP DriverPack."
        Add-WindowsDriver -Path "C:\" -Driver $ExpandPath -Recurse -ForceUnsigned -LogPath "$LogPath\dism-add-windowsdriver-driverpack.log" -ErrorAction Stop | Out-Null

        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Removing temporary files"
        & $removeExistingPath -Path "C:\Windows\Temp\osdcloud-driverpack-download"

        & $removeExistingPath -Path $ExpandPath

        & $removeExistingPath -Path "C:\Drivers"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] ZIP DriverPack complete"
        return
    }
    #=================================================
    #   Dell
    #=================================================
    if (($OutFileObject.Extension -eq '.exe') -and ($OutFileObject.VersionInfo.FileDescription -match 'Dell')) {
        $ProgressPhase = "Expanding Dell driver pack to $ExpandPath"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] FileDescription: $($OutFileObject.VersionInfo.FileDescription)"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] ProductVersion: $($OutFileObject.VersionInfo.ProductVersion)"

        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Expanding Dell DriverPack to:"
        Write-Host -ForegroundColor DarkGray "  $ExpandPath"
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Expanding Dell DriverPack with Start-Process: $DownloadedFile"
        $null = New-Item -Path $ExpandPath -ItemType Directory -Force -ErrorAction Ignore | Out-Null
        $ExpandProcess = Invoke-OSDCloudTimedOperation -Name stepDriverPackExpand -Action {
            Start-Process -FilePath $DownloadedFile -ArgumentList "/s /e=`"$ExpandPath`"" -Wait -PassThru
        }
        if ($ExpandProcess.ExitCode -ne 0) {
            Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] Dell extraction failed (exit code $($ExpandProcess.ExitCode)). Skipping DriverPack."
            & $removeExistingPath -Path $ExpandPath
            return
        }

        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Applying drivers"
        $ProgressPhase = 'Applying Dell driver pack'
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Running Add-WindowsDriver for Dell DriverPack."
        Add-WindowsDriver -Path "C:\" -Driver $ExpandPath -Recurse -ForceUnsigned -LogPath "$LogPath\dism-add-windowsdriver-driverpack.log" -ErrorAction Stop | Out-Null

        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Removing temporary files"
        & $removeExistingPath -Path "C:\Windows\Temp\osdcloud-driverpack-download"

        & $removeExistingPath -Path $ExpandPath

        & $removeExistingPath -Path "C:\Drivers"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Dell DriverPack complete"
        return
    }
    #=================================================
    #   HP
    #=================================================
    if (($OutFileObject.Extension -eq '.exe') -and ($OutFileObject.VersionInfo.InternalName -match 'hpsoftpaqwrapper')) {
        $ProgressPhase = 'Expanding HP driver pack'
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] FileDescription: $($OutFileObject.VersionInfo.FileDescription)"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] InternalName: $($OutFileObject.VersionInfo.InternalName)"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] ProductVersion: $($OutFileObject.VersionInfo.ProductVersion)"

        if (Test-Path -Path $env:windir\System32\7za.exe) {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Expanding HP DriverPack to:"
            Write-Host -ForegroundColor DarkGray "  $ExpandPath"
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Expanding HP DriverPack with 7za.exe: $DownloadedFile"
            # Start-Process -FilePath $DownloadedFile -ArgumentList "/s /e /f `"$ExpandPath`"" -Wait
            $extractionExitCode = Invoke-OSDCloudTimedOperation -Name stepDriverPackExpand -Action {
                & 7za x "$DownloadedFile" -o"C:\Windows\Temp\osdcloud-driverpack-expand" | Out-Host
                $LASTEXITCODE
            }
            if ($extractionExitCode -ne 0) {
                Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] HP extraction failed (exit code $extractionExitCode). Skipping DriverPack."
                & $removeExistingPath -Path $ExpandPath
                return
            }

            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Applying drivers"
            $ProgressPhase = 'Applying HP driver pack'
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Running Add-WindowsDriver for HP DriverPack."
            Add-WindowsDriver -Path "C:\" -Driver $ExpandPath -Recurse -ForceUnsigned -LogPath "$LogPath\dism-add-windowsdriver-driverpack.log" -ErrorAction Stop | Out-Null

            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Removing temporary files"
            & $removeExistingPath -Path "C:\Windows\Temp\osdcloud-driverpack-download"

            & $removeExistingPath -Path $ExpandPath

            & $removeExistingPath -Path "C:\Drivers"
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] HP DriverPack complete"
        }
        else {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] 7za.exe was not found at $env:windir\System32\7za.exe."
            Write-Host -ForegroundColor DarkYellow "[$(Get-Date -format s)] [WARN] 7za.exe is required in WinPE to expand HP DriverPacks"
            Write-Host -ForegroundColor DarkYellow "[$(Get-Date -format s)] [WARN] DriverPack saved but not expanded:"
            Write-Host -ForegroundColor DarkYellow "  $DownloadedFile"

            & $removeExistingPath -Path $ExpandPath
            & $removeExistingPath -Path "C:\Drivers"
        }
        return
    }
    #=================================================
    #   Lenovo
    #=================================================
    if (($OutFileObject.Extension -eq '.exe') -and ($DriverPackCloudObject.Manufacturer -match 'Lenovo')) {
        $ProgressPhase = "Configuring Lenovo driver pack for installation during SetupComplete"
        if (-not (Test-Path $ScriptsPath)) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Creating scripts path for Lenovo SetupComplete: $ScriptsPath"
            New-Item -Path $ScriptsPath -ItemType Directory -Force -ErrorAction Ignore | Out-Null
        }
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Adding Lenovo driver install commands to:"
        Write-Host -ForegroundColor DarkGray "  $SetupCompleteCmd"
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Appending Lenovo DriverPack install commands to $SetupCompleteCmd."

$Content = @"
:: ========================================================
:: RecastOSDCloud DriverPack Installation for Lenovo
$DownloadedFile /SILENT /SUPPRESSMSGBOXES
reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\UnattendSettings\PnPUnattend\DriverPaths\1" /v Path /t REG_SZ /d "C:\Drivers" /f
pnpunattend.exe AuditSystem /L
reg delete "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\UnattendSettings\PnPUnattend\DriverPaths\1" /v Path /f
rd /s /q C:\Drivers
rd /s /q C:\Windows\Temp\osdcloud-driverpack-download
:: ========================================================
"@
        $Content | Out-File -FilePath $SetupCompleteCmd -Append -Encoding ascii -Width 2000 -Force
    & $removeExistingPath -Path $ExpandPath
        return

        <#
        # Write-Host -ForegroundColor DarkGray "FileDescription: $($OutFileObject.VersionInfo.FileDescription)"
        # Write-Host -ForegroundColor DarkGray "ProductVersion: $($OutFileObject.VersionInfo.ProductVersion)"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Adding Lenovo SetupSpecialize commands to:"
        Write-Host -ForegroundColor DarkGray "  $SetupSpecializeCmd"

$Content = @"
:: ========================================================
:: RecastOSDCloud DriverPack Installation for Lenovo
$DownloadedFile /SILENT /SUPPRESSMSGBOXES
reg add "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\UnattendSettings\PnPUnattend\DriverPaths\1" /v Path /t REG_SZ /d "C:\Drivers" /f
pnpunattend.exe AuditSystem /L
reg delete "HKLM\SOFTWARE\Microsoft\Windows NT\CurrentVersion\UnattendSettings\PnPUnattend\DriverPaths\1" /v Path /f
rd /s /q C:\Drivers
rd /s /q C:\Windows\Temp\osdcloud-driverpack-download
:: ========================================================
"@

        $SetupSpecializePath = "C:\Windows\Temp\osdcloud"
        $Params = @{
            ErrorAction = 'SilentlyContinue'
            Force       = $true
            ItemType    = 'Directory'
            Path        = $SetupSpecializePath
        }
        if (!(Test-Path $Params.Path -ErrorAction SilentlyContinue)) {
            New-Item @Params | Out-Null
        }

        $Content | Out-File -FilePath $SetupSpecializeCmd -Append -Encoding ascii -Width 2000 -Force

        $ProvisioningPackage = Join-Path $$($MyInvocation.MyCommand.Module.ModuleBase) "core\setupspecialize\setupspecialize.ppkg"

        if (Test-Path $ProvisioningPackage) {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Adding SetupSpecialize provisioning package:"
            Write-Host -ForegroundColor DarkGray "  $ProvisioningPackage"
            $ArgumentList = "/Image=C:\ /Add-ProvisioningPackage /PackagePath:`"$ProvisioningPackage`""
            $null = Start-Process -FilePath 'dism.exe' -ArgumentList $ArgumentList -Wait -NoNewWindow
        }

        & $removeExistingPath -Path $ExpandPath
        return
        #>
    }
    #=================================================
    #   Surface
    #=================================================
    if (($OutFileObject.Extension -eq '.msi') -and ($OutFileObject.Name -match 'surface')) {
        $ProgressPhase = "Configuring Surface driver pack for installation during SetupComplete"
        if (-not (Test-Path $ScriptsPath)) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Creating scripts path for Surface SetupComplete: $ScriptsPath"
            New-Item -Path $ScriptsPath -ItemType Directory -Force -ErrorAction Ignore | Out-Null
        }
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Adding Surface driver install commands to:"
        Write-Host -ForegroundColor DarkGray "  $SetupCompleteCmd"
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Appending Surface MSI install commands to $SetupCompleteCmd."

$Content = @"
:: ========================================================
:: RecastOSDCloud DriverPack Installation for Microsoft Surface
msiexec /i $DownloadedFile /qn /norestart /l*v C:\Windows\Temp\osdcloud-logs\drivers-driverpack-microsoft.log
rd /s /q C:\Windows\Temp\osdcloud-driverpack-download
:: ========================================================
"@
        $Content | Out-File -FilePath $SetupCompleteCmd -Append -Encoding ascii -Width 2000 -Force
    & $removeExistingPath -Path $ExpandPath
    & $removeExistingPath -Path "C:\Drivers"
        return
    }
    #=================================================
    # End the function
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] No DriverPack expansion branch matched $($OutFileObject.FullName)."
    Write-Host -ForegroundColor DarkYellow "[$(Get-Date -format s)] [WARN] DriverPack not applied. Unsupported format or manufacturer ($($OutFileObject.Extension), $Manufacturer):`n  $($OutFileObject.Name)"
    $Message = "[$(Get-Date -format s)] End"
    Write-Verbose -Message $Message; Write-Debug -Message $Message
    }
    catch {
        Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] DriverPack step failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}

function Save-OSDCloudPreOOBEDriverManifest {
    <#
    .SYNOPSIS
        Records a validated package handoff for the opted-in PreOOBE task.
    .DESCRIPTION
        Writes package identity, size and hash; no executable commands are stored.
    .PARAMETER Package
        Locally staged driver file.
    .PARAMETER Manufacturer
        Lenovo or Microsoft.
    .EXAMPLE
        Save-OSDCloudPreOOBEDriverManifest -Package $file -Manufacturer Lenovo
    .NOTES
        Used only by explicitly opted-in workflows.
    #>
    [CmdletBinding()]
    param ([Parameter(Mandatory)][IO.FileInfo]$Package, [Parameter(Mandatory)][string]$Manufacturer)
    $Error.Clear()
    Write-Verbose "[$(Get-Date -Format s)] [$($MyInvocation.MyCommand.Name)] Save handoff"
    $root = 'C:\Windows\Temp\osdcloud-driverpack-download\'
    if (-not $Package.FullName.StartsWith($root, [StringComparison]::OrdinalIgnoreCase)) {
        throw "PreOOBE package is outside the staged download directory: $($Package.FullName)"
    }
    $manifest = [ordered]@{
        Version = 1
        Manufacturer = if ($Manufacturer -match 'Lenovo') { 'Lenovo' } else { 'Microsoft' }
        PackagePath = $Package.FullName
        FileName = $Package.Name
        Size = $Package.Length
        Sha256 = (Get-FileHash -LiteralPath $Package.FullName -Algorithm SHA256 -ErrorAction Stop).Hash
    }
    $scripts = 'C:\Windows\Setup\Scripts'
    New-Item -Path $scripts -ItemType Directory -Force -ErrorAction Stop | Out-Null
    $path = Join-Path $scripts 'OSDCloudPreOOBE.DriverPack.json'
    $manifest | ConvertTo-Json | Set-Content -LiteralPath $path -Encoding UTF8 -ErrorAction Stop
    Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] PreOOBE DriverPack manifest:"
    Write-Host -ForegroundColor DarkGray "  $path"
}
