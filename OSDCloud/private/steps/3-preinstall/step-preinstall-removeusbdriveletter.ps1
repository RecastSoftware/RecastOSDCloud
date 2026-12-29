function step-preinstall-removeusbdriveletter {
    [CmdletBinding()]
    param ()
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
    #=================================================
    if ($env:SystemDrive -ne 'X:') {
        throw 'Removing USB drive letters is only supported in WinPE.'
    }
    if (@($global:OSDCloudWorkflowInvoke.USBPartitions | Where-Object { $_.Removed -eq $true }).Count -gt 0) {
        throw 'USB drive letters are already pending restoration; restore them before removing letters again.'
    }
    $inventory = @(Get-OSDCloudPreinstallDiskInventory)
    $unknown = @($inventory | Where-Object { $_.BusType -eq 'Unknown' })
    if ($unknown.Count -gt 0) {
        throw 'Cannot identify all disk buses; USB drive letters were not changed.'
    }
    $volumes = @()
    foreach ($disk in @($inventory | Where-Object { $_.BusType -eq 'USB' })) {
        foreach ($partition in $disk.Partitions) {
            $logicalDisks = @(Get-CimAssociatedInstance -InputObject $partition `
                -Association Win32_LogicalDiskToPartition -ResultClassName Win32_LogicalDisk -ErrorAction Stop)
            foreach ($logicalDisk in $logicalDisks) {
                $letter = [string]$logicalDisk.DeviceID
                if ($letter -notmatch '^[A-Za-z]:$') {
                    throw "Invalid USB drive letter '$letter'; no USB drive letters were changed."
                }
                if ($letter -eq $env:SystemDrive) {
                    throw "USB drive $letter is the current system drive; no USB drive letters were changed."
                }
                $volumeIds = @(Invoke-OSDCloudPreinstallMountVol -Arguments @("$letter\", '/L') |
                    ForEach-Object { $_.Trim() } |
                    Where-Object { $_ -match '^\\\\\?\\Volume\{[0-9a-fA-F-]{36}\}\\$' })
                if ($volumeIds.Count -ne 1 -or @($volumes | Where-Object { $_.VolumeId -eq $volumeIds[0] -or $_.DriveLetter -eq $letter }).Count -gt 0) {
                    throw "USB volume identity for $letter is unavailable or ambiguous; no USB drive letters were changed."
                }
                $volumes += [pscustomobject]@{
                    DiskNumber = $disk.Number
                    PNPDeviceID = $disk.PNPDeviceID
                    SerialNumber = $disk.SerialNumber
                    Size = $disk.Size
                    DriveLetter = $letter
                    VolumeId = $volumeIds[0]
                    Removed = $false
                }
            }
        }
    }
    $global:OSDCloudWorkflowInvoke.USBPartitions = $volumes
    try {
        foreach ($volume in $volumes) {
            Write-Verbose "[$($MyInvocation.MyCommand.Name)] Removing $($volume.DriveLetter) from USB disk $($volume.DiskNumber)."
            $null = Invoke-OSDCloudPreinstallMountVol -Arguments @("$($volume.DriveLetter)\", '/D')
            $volume.Removed = $true
        }
    }
    catch {
        $removeError = $_
        try {
            step-preinstall-restoreusbdriveletter
        }
        catch {
            Write-OSDCloudStatus -Status WARN -Message "USB drive-letter rollback failed: $($_.Exception.Message)"
        }
        throw $removeError
    }
    if ($volumes.Count -gt 0) {
        Write-OSDCloudStatus -Status PASS -Message "USB drive letters removed temporarily: $($volumes.DriveLetter -join ', ')"
    }
    else {
        Write-OSDCloudStatus -Status INFO -Message 'No USB drive letters to remove'
    }
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
