function Get-OSDCloudDriveMap {
    <#
    .SYNOPSIS
        Maps physical disks to their logical drive letters.
    .DESCRIPTION
        Uses CIM disk, partition, and logical disk inventory to identify USB
        drives and exclude empty or offline media from cache searches. Other
        unmapped volumes remain available; a failed CIM inventory disables cache searches.
    .EXAMPLE
        Get-OSDCloudDriveMap
    #>
    [CmdletBinding()]
    param ()

    try {
        $disks = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop)
        $partitions = @(Get-CimInstance -ClassName Win32_DiskPartition -ErrorAction Stop)
        $logicalDisks = @(Get-CimInstance -ClassName Win32_LogicalDisk -ErrorAction Stop)
        $storageDisks = @(Get-CimInstance -Namespace 'root/Microsoft/Windows/Storage' -ClassName MSFT_Disk -ErrorAction Stop)
        $logicalDisks = @(Get-CimInstance -ClassName Win32_LogicalDisk -ErrorAction Stop)

        $driveMap = @(foreach ($partition in $partitions) {
            $disk = @($disks | Where-Object { $_.Index -eq $partition.DiskIndex })
            if ($disk.Count -ne 1) { throw "Cannot identify disk for partition $($partition.DeviceID)." }
            $storageDisk = @($storageDisks | Where-Object { $_.Number -eq $disk[0].Index })
            $usable = $null -ne $disk[0].Size -and $disk[0].Size -gt 0 -and
                @($storageDisk | Where-Object { $_.IsOffline -eq $true }).Count -eq 0
            $usb = $disk[0].InterfaceType -eq 'USB' -or
                $disk[0].PNPDeviceID -match '^(USB|USBSTOR|UASPSTOR)\\' -or
                @($storageDisk | Where-Object { $_.BusType -eq 7 -or $_.BusType -eq 'USB' }).Count -gt 0
            foreach ($logicalDisk in @(Get-CimAssociatedInstance -InputObject $partition `
                -Association Win32_LogicalDiskToPartition -ResultClassName Win32_LogicalDisk -ErrorAction Stop)) {
                [pscustomobject]@{
                    DriveLetter = ([string]$logicalDisk.DeviceID).TrimEnd(':')
                    IsUsable    = [bool]$usable
                    IsUSB       = [bool]$usb
                }
            }
        })
        foreach ($logicalDisk in $logicalDisks) {
            $driveLetter = ([string]$logicalDisk.DeviceID).TrimEnd(':')
            if ($logicalDisk.DriveType -eq 2 -and ($null -eq $logicalDisk.Size -or $logicalDisk.Size -eq 0) -and
                $driveLetter -match '^[A-Za-z]$' -and -not @($driveMap | Where-Object { $_.DriveLetter -eq $driveLetter }).Count) {
                $driveMap += [pscustomobject]@{ DriveLetter = $driveLetter; IsUsable = $false; IsUSB = $false }
            }
        }
        $unmappedEmptyDrives = foreach ($logicalDisk in $logicalDisks) {
            $driveLetter = ([string]$logicalDisk.DeviceID).TrimEnd(':')
            if ($logicalDisk.DriveType -eq 2 -and
                ($null -eq $logicalDisk.Size -or $logicalDisk.Size -eq 0) -and
                -not @($driveMap | Where-Object { $_.DriveLetter -eq $driveLetter }).Count) {
                [pscustomobject]@{
                    DriveLetter = $driveLetter
                    IsUsable    = $false
                    IsUSB       = $false
                }
            }
        }
        return @($driveMap) + @($unmappedEmptyDrives)
    }
    catch {
        Write-Warning "[$($MyInvocation.MyCommand.Name)] Disk inventory unavailable; skipping local cache searches: $($_.Exception.Message)"
        return [pscustomobject]@{ DriveLetter = '*'; IsUsable = $false; IsUSB = $false }
    }
}
