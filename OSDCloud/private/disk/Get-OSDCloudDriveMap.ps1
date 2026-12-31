function Get-OSDCloudDriveMap {
    <#
    .SYNOPSIS
        Maps physical disks to their logical drive letters.
    .DESCRIPTION
        Uses CIM disk and partition associations to identify USB drives and
        exclude empty or offline physical media from cache searches. Unmapped
        volumes remain available; a failed CIM inventory disables cache searches.
    .EXAMPLE
        Get-OSDCloudDriveMap
    #>
    [CmdletBinding()]
    param ()

    try {
        $disks = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop)
        $partitions = @(Get-CimInstance -ClassName Win32_DiskPartition -ErrorAction Stop)
        $storageDisks = @(Get-CimInstance -Namespace 'root/Microsoft/Windows/Storage' -ClassName MSFT_Disk -ErrorAction SilentlyContinue)

        $driveMap = foreach ($partition in $partitions) {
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
        }
        return $driveMap
    }
    catch {
        Write-Warning "[$($MyInvocation.MyCommand.Name)] Disk inventory unavailable; skipping local cache searches: $($_.Exception.Message)"
        return [pscustomobject]@{ DriveLetter = '*'; IsUsable = $false; IsUSB = $false }
    }
}
