function step-preinstall-partitiontargetdisk {
    [CmdletBinding()]
    param (
        [System.Boolean]
        $RecoveryPartitionForce = $global:OSDCloudWorkflowInvoke.RecoveryPartition.Force,

        [System.Boolean]
        $RecoveryPartitionSkip = $global:OSDCloudWorkflowInvoke.RecoveryPartition.Skip,

        [System.Nullable[System.Int32]]
        $DiskNumber = $global:OSDCloudWorkflowInvoke.DeploymentDiskNumber
    )
    #=================================================
    $Error.Clear()
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DiskNumber: $DiskNumber"
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] RecoveryPartitionForce: $RecoveryPartitionForce; RecoveryPartitionSkip: $RecoveryPartitionSkip; IsVM: $IsVM"

    if ($env:SystemDrive -ne 'X:') {
        throw 'Disk partitioning is only supported in WinPE.'
    }
    $clearedDisk = $global:OSDCloudWorkflowInvoke.PreinstallClearedDisk
    if ($null -eq $clearedDisk -or $null -eq $DiskNumber -or $clearedDisk.Number -ne $DiskNumber) {
        throw 'The target disk was not successfully cleared and confirmed in this workflow; partitioning is stopped.'
    }
    $remainingWait = 15 - ([datetime]::UtcNow - $clearedDisk.ClearedAt).TotalSeconds
    if ($remainingWait -gt 0) {
        Start-Sleep -Seconds ([int][math]::Ceiling($remainingWait))
    }
    $matches = @(Get-OSDCloudPreinstallDiskInventory | Where-Object { $_.Number -eq $DiskNumber })
    foreach ($disk in $matches) {
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Post-clean disk $DiskNumber : Eligible=$($disk.Eligible); Partitions=$(@($disk.Partitions).Count); PNPDeviceID=$($disk.PNPDeviceID); SerialNumber=$($disk.SerialNumber); Size=$($disk.Size); Reason=$($disk.Reason)"
        foreach ($partition in $disk.Partitions) {
            Write-Host -ForegroundColor DarkGray "  Remaining partition: $($partition.DeviceID); Size=$($partition.Size); Type=$($partition.Type)"
        }
    }
    if ($matches.Count -ne 1 -or -not $matches[0].Eligible -or
        $matches[0].PNPDeviceID -ne $clearedDisk.PNPDeviceID -or
        $matches[0].SerialNumber -ne $clearedDisk.SerialNumber -or
        $matches[0].Size -ne $clearedDisk.Size -or @($matches[0].Partitions).Count -ne 0) {
        throw "Disk $DiskNumber changed, became ineligible, or is not empty; partitioning is stopped."
    }

    $diskParameters = Get-OSDCloudDiskParameters -Settings $global:OSDCloudWorkflowInvoke `
        -RecoveryPartitionForce $RecoveryPartitionForce -RecoveryPartitionSkip $RecoveryPartitionSkip
    $systemMB = [uint64][math]::Ceiling([decimal]$diskParameters.SizeSystemGpt / 1MB)
    $recoveryMB = [uint64][math]::Ceiling([decimal]$diskParameters.SizeRecovery / 1MB)
    $layout = $diskParameters.Clone()
    $layout.SizeSystemGpt = $systemMB * 1MB
    $layout.SizeRecovery = $recoveryMB * 1MB
    if ($diskParameters.ContainsKey('SizeWindows')) {
        $windowsMB = [uint64][math]::Ceiling([decimal]$diskParameters.SizeWindows / 1MB)
        $layout.SizeWindows = $windowsMB * 1MB
    }
    Test-OSDCloudDiskLayout -DiskSize $matches[0].Size @layout
    $reservedLetters = @('C:', 'S:', 'R:')
    $logicalDisks = @(Get-CimInstance -ClassName Win32_LogicalDisk -ErrorAction Stop)
    $conflicts = @($logicalDisks | Where-Object { $_.DeviceID -in $reservedLetters })
    $occupied = @($conflicts | Select-Object -ExpandProperty DeviceID)
    if ($occupied.Count -gt 0) {
        $owners = @(
            foreach ($logicalDisk in $conflicts) {
                $partitions = @()
                try {
                    $partitions = @(Get-CimAssociatedInstance -InputObject $logicalDisk `
                        -Association Win32_LogicalDiskToPartition -ResultClassName Win32_DiskPartition -ErrorAction Stop)
                }
                catch {
                    Write-Warning "Could not resolve the partition owner of $($logicalDisk.DeviceID): $($_.Exception.Message)"
                }
                $owner = if ($partitions.Count -gt 0) {
                    ($partitions | ForEach-Object { "Disk $($_.DiskIndex), partition $($_.Index) ($($_.DeviceID))" }) -join '; '
                }
                else { 'Unknown (no partition association; may be optical, network, or stale)' }
                Write-Host -ForegroundColor Yellow "[$(Get-Date -format s)] Drive-letter conflict $($logicalDisk.DeviceID): Owner=$owner; DriveType=$($logicalDisk.DriveType); Label=$($logicalDisk.VolumeName); FileSystem=$($logicalDisk.FileSystem)"
                [pscustomobject]@{
                    DriveLetter = $logicalDisk.DeviceID
                    DriveType = $logicalDisk.DriveType
                    VolumeName = $logicalDisk.VolumeName
                    FileSystem = $logicalDisk.FileSystem
                    Owner = $owner
                    Partitions = @($partitions | Select-Object DeviceID, DiskIndex, Index, Size, Type)
                }
            }
        )
        $diagnosticPath = Join-Path $env:TEMP "osdcloud-logs\disk-conflict-$([guid]::NewGuid().ToString('N')).json"
        $snapshot = [ordered]@{
            CapturedAt = [datetime]::UtcNow.ToString('o')
            DiskNumber = $DiskNumber
            ClearedDisk = $clearedDisk
            TargetDisk = @($matches | Select-Object Number, PNPDeviceID, SerialNumber, Size, Eligible, Reason, Partitions)
            ReservedLetters = $reservedLetters
            Conflicts = $owners
            LogicalDisks = @($logicalDisks | Select-Object DeviceID, DriveType, VolumeName, FileSystem, Size)
            USBPartitions = $global:OSDCloudWorkflowInvoke.USBPartitions
        }
        try {
            [void][System.IO.Directory]::CreateDirectory((Split-Path -Parent $diagnosticPath))
            [System.IO.File]::WriteAllText($diagnosticPath, ($snapshot | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($true, $true))
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Drive-letter conflict diagnostics: $diagnosticPath"
        }
        catch {
            Write-Warning "Could not save drive-letter conflict diagnostics to $diagnosticPath : $($_.Exception.Message)"
        }
        $usedLetters = @($logicalDisks | Select-Object -ExpandProperty DeviceID)
        $usedLetters += @(Get-PSDrive -PSProvider FileSystem | ForEach-Object { "$($_.Name):" })
        $availableLetters = @(72..90 | ForEach-Object { "$([char]$_):" } |
            Where-Object { $_ -notin $usedLetters -and $_ -notin @('C:', 'S:', 'R:', $env:SystemDrive) })
        if ($availableLetters.Count -lt $conflicts.Count) {
            throw "Not enough unused drive letters in H: through Z: to reassign $($occupied -join ', '); partitioning is stopped."
        }
        $moves = @(
            for ($index = 0; $index -lt $conflicts.Count; $index++) {
                $letter = [string]$conflicts[$index].DeviceID
                $volumeIds = @(Invoke-OSDCloudPreinstallMountVol -Arguments @("$letter\", '/L') |
                    ForEach-Object { ([string]$_).Trim() } |
                    Where-Object { $_ -match '^\\\\\?\\Volume\{[0-9a-fA-F-]{36}\}\\$' })
                if ($volumeIds.Count -ne 1) {
                    throw "Cannot resolve a stable volume identity for $letter; no conflicting drive letters were reassigned."
                }
                [pscustomobject]@{
                    OriginalDriveLetter = $letter
                    DriveLetter = $availableLetters[$index]
                    VolumeId = $volumeIds[0]
                    Released = $false
                }
            }
        )
        $global:OSDCloudWorkflowInvoke.PreinstallDriveLetterReassignments = @(
            $global:OSDCloudWorkflowInvoke.PreinstallDriveLetterReassignments | Where-Object { $null -ne $_ }
        ) + $moves
        $snapshot['Reassignments'] = $moves
        try {
            $bootInfo = Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control' -ErrorAction Stop
            $bootSource = [string]$bootInfo.PEBootRamdiskSourceDrive
            if ([string]::IsNullOrWhiteSpace($bootSource)) {
                if ($bootInfo.PEBootType -notin @('Ramdisk:OpticalDrive', 'Remote', 'RemoteV6')) {
                    throw 'Cannot identify the WinPE boot source drive before drive-letter reassignment.'
                }
            }
            elseif ($bootSource -notmatch '^([A-Za-z]:)\\?$' -or $Matches[1] -eq $env:SystemDrive) {
                throw "Cannot identify the WinPE boot source drive from '$bootSource' before drive-letter reassignment."
            }
            else {
                $bootSource = $Matches[1]
            }
            foreach ($move in $moves) {
                $currentLetters = @(Get-CimInstance -ClassName Win32_LogicalDisk -ErrorAction Stop | Select-Object -ExpandProperty DeviceID)
                $currentLetters += @(Get-PSDrive -PSProvider FileSystem | ForEach-Object { "$($_.Name):" })
                if ($move.DriveLetter -in $currentLetters) {
                    throw "Replacement drive letter $($move.DriveLetter) became occupied; partitioning is stopped."
                }
                $currentIds = @(Invoke-OSDCloudPreinstallMountVol -Arguments @("$($move.OriginalDriveLetter)\", '/L') |
                    ForEach-Object { ([string]$_).Trim() } |
                    Where-Object { $_ -match '^\\\\\?\\Volume\{[0-9a-fA-F-]{36}\}\\$' })
                if ($currentIds.Count -ne 1 -or $currentIds[0] -ne $move.VolumeId) {
                    throw "Volume identity for $($move.OriginalDriveLetter) changed before reassignment; partitioning is stopped."
                }
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Reassigning $($move.OriginalDriveLetter) to $($move.DriveLetter) for $($move.VolumeId)"
                $null = Invoke-OSDCloudPreinstallMountVol -Arguments @("$($move.DriveLetter)\", $move.VolumeId)
                $mountedIds = @(Invoke-OSDCloudPreinstallMountVol -Arguments @("$($move.DriveLetter)\", '/L') |
                    ForEach-Object { ([string]$_).Trim() } |
                    Where-Object { $_ -match '^\\\\\?\\Volume\{[0-9a-fA-F-]{36}\}\\$' })
                if ($mountedIds.Count -ne 1 -or $mountedIds[0] -ne $move.VolumeId) {
                    throw "Could not verify the replacement mount at $($move.DriveLetter); the original letter was not released."
                }
                if ($move.OriginalDriveLetter -eq $bootSource -and -not $global:OSDCloudPreinstallBootSourceReassignment) {
                    $global:OSDCloudPreinstallBootSourceReassignment = [pscustomobject]@{
                        OriginalDriveLetter = $move.OriginalDriveLetter
                        DriveLetter = $move.DriveLetter
                        VolumeId = $move.VolumeId
                        Released = $true
                    }
                }
                $null = Invoke-OSDCloudPreinstallMountVol -Arguments @("$($move.OriginalDriveLetter)\", '/D')
                $move.Released = $true
            }
            for ($attempt = 0; $attempt -lt 6; $attempt++) {
                $remaining = @(Get-CimInstance -ClassName Win32_LogicalDisk -ErrorAction Stop |
                    Where-Object { $_.DeviceID -in $reservedLetters } | Select-Object -ExpandProperty DeviceID)
                if ($remaining.Count -eq 0) { break }
                if ($attempt -lt 5) { Start-Sleep -Seconds 1 }
            }
            if ($remaining.Count -gt 0) {
                throw "Required deployment drive letters remain occupied after reassignment: $($remaining -join ', '); partitioning is stopped."
            }
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Conflicting volumes were reassigned; deployment drive letters are available."
        }
        finally {
            try {
                [System.IO.File]::WriteAllText($diagnosticPath, ($snapshot | ConvertTo-Json -Depth 8), [System.Text.UTF8Encoding]::new($true, $true))
            }
            catch {
                Write-Warning "Could not update drive-letter reassignment diagnostics at $diagnosticPath : $($_.Exception.Message)"
            }
        }
    }

    $commands = @(
        "select disk $DiskNumber"
        'convert gpt'
        "create partition efi size=$systemMB"
        'format quick fs=fat32 label="System"'
        'assign letter=S'
        'create partition msr size=16'
    )
    if ($diskParameters.ContainsKey('SizeWindows')) {
        $commands += "create partition primary size=$windowsMB"
    }
    else {
        $commands += 'create partition primary'
    }
    $commands += @(
        "format quick fs=ntfs label=`"$($diskParameters.LabelWindows)`""
        'assign letter=C'
    )
    if (-not $diskParameters.NoRecoveryPartition) {
        if ($diskParameters.ContainsKey('SizeWindows')) {
            $commands += "create partition primary size=$recoveryMB"
        }
        else {
            $commands += @("shrink desired=$recoveryMB minimum=$recoveryMB", 'create partition primary')
        }
        $commands += @(
            "format quick fs=ntfs label=`"$($diskParameters.LabelRecovery)`""
            'assign letter=R'
            'set id=de94bba4-06d1-4d40-a16a-bfd50179d6ac'
            'gpt attributes=0x8000000000000001'
        )
    }
    $commands += 'exit'
    $global:OSDCloudWorkflowInvoke.PreinstallClearedDisk = $null
    Invoke-OSDCloudPreinstallDiskPart -Commands $commands
    Start-Sleep -Seconds 5
    if (-not (Get-PSDrive -Name 'C' -ErrorAction SilentlyContinue)) {
        throw 'DiskPart completed, but the Windows partition is not available as C:.'
    }
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] PSDrive C is available after partitioning."
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
