BeforeAll {
    . "$PSScriptRoot\Get-OSDCloudDriveMap.ps1"
    . "$PSScriptRoot\disk-osdcloud-v2.ps1"
    . "$PSScriptRoot\..\core-cache\Get-OSDCoreCacheDrive.ps1"
    function Get-CimInstance { [CmdletBinding()] param ($ClassName, $Namespace) }
    function Get-CimAssociatedInstance { [CmdletBinding()] param ($InputObject, $Association, $ResultClassName) }
    function Get-Volume { [CmdletBinding()] param ($DriveLetter) }
}

Describe 'CIM disk to logical drive mapping' {
    BeforeEach {
        $script:disks = @(
            [pscustomobject]@{ Index = 0; Size = 128GB; InterfaceType = 'SCSI'; PNPDeviceID = 'SCSI\SSD' }
            [pscustomobject]@{ Index = 1; Size = 32GB; InterfaceType = 'USB'; PNPDeviceID = 'USBSTOR\CARD' }
            [pscustomobject]@{ Index = 2; Size = 0; InterfaceType = 'USB'; PNPDeviceID = 'USBSTOR\EMPTY' }
            [pscustomobject]@{ Index = 3; Size = $null; InterfaceType = 'USB'; PNPDeviceID = 'USBSTOR\EMPTY2' }
            [pscustomobject]@{ Index = 4; Size = 32GB; InterfaceType = 'USB'; PNPDeviceID = 'USBSTOR\OFFLINE' }
        )
        $script:partitions = @(0..4 | ForEach-Object { [pscustomobject]@{ DiskIndex = $_ } })
        $script:logicalDisks = @()
        Mock Get-CimInstance {
            switch ($ClassName) {
                'Win32_DiskDrive' { $script:disks }
                'Win32_DiskPartition' { $script:partitions }
                'Win32_LogicalDisk' { $script:logicalDisks }
                'MSFT_Disk' { [pscustomobject]@{ Number = 4; IsOffline = $true; BusType = 7 } }
            }
        }
        Mock Get-CimAssociatedInstance {
            [pscustomobject]@{ DeviceID = "$([char](67 + $InputObject.DiskIndex)):" }
        }
    }

    It 'marks null and zero sized media and offline disks unusable while retaining populated USB media' {
        $map = @(Get-OSDCloudDriveMap)
        @($map | Where-Object IsUsable).DriveLetter | Should -Be @('C', 'D')
        @($map | Where-Object { -not $_.IsUsable }).DriveLetter | Should -Be @('E', 'F', 'G')
        ($map | Where-Object DriveLetter -eq 'D').IsUSB | Should -BeTrue
        ($map | Where-Object DriveLetter -eq 'C').IsUSB | Should -BeFalse
    }

    It 'excludes partitionless empty readers without excluding usable or unmapped volumes' {
        $script:partitions = @($script:partitions | Where-Object DiskIndex -lt 2)
        $script:logicalDisks = @(
            [pscustomobject]@{ DeviceID = 'D:'; DriveType = 2; Size = $null }
            [pscustomobject]@{ DeviceID = 'E:'; DriveType = 2; Size = 0 }
            [pscustomobject]@{ DeviceID = 'F:'; DriveType = 2; Size = $null }
            [pscustomobject]@{ DeviceID = 'X:'; DriveType = 3; Size = $null }
            [pscustomobject]@{ DeviceID = 'Y:'; DriveType = 2; Size = 8GB }
        )
        $map = @(Get-OSDCloudDriveMap)
        $map.Count | Should -Be 4
        @($map | Where-Object IsUsable).DriveLetter | Should -Be @('C', 'D')
        @($map | Where-Object { -not $_.IsUsable }).DriveLetter | Should -Be @('E', 'F')
        ($map | Where-Object DriveLetter -eq 'D').IsUSB | Should -BeTrue
        $map.DriveLetter | Should -Not -Contain 'X'
        $map.DriveLetter | Should -Not -Contain 'Y'
        Should -Invoke Get-CimAssociatedInstance -Times 2 -Exactly

        Mock Get-PSDrive {
            'D', 'E', 'F', 'X', 'Y' | ForEach-Object { [pscustomobject]@{ Root = "$($_):\" } }
        }
        Mock Join-Path { "$Path$ChildPath" }
        Mock Test-Path { $true }
        Mock Get-Volume { [pscustomobject]@{ FileSystemLabel = 'Cache'; UniqueId = 'volume' } }
        $drives = @(Get-OSDCoreCacheDrive)
        $drives.DriveRoot | Should -Be @('D:\', 'X:\', 'Y:\')
        $drives[0].USB | Should -BeTrue
        Should -Invoke Test-Path -ParameterFilter { $LiteralPath -match '^[EF]:' } -Times 0 -Exactly
    }

    It 'disables cache discovery when the CIM inventory fails' {
        Mock Get-CimAssociatedInstance { throw 'CIM unavailable' }
        $map = @(Get-OSDCloudDriveMap -WarningAction SilentlyContinue)
        $map.Count | Should -Be 1
        $map[0].DriveLetter | Should -Be '*'
        $map[0].IsUsable | Should -BeFalse
    }

    It 'disables cache discovery for an inconsistent partition inventory' {
        $script:partitions += [pscustomobject]@{ DiskIndex = 99; DeviceID = 'missing disk' }
        $map = @(Get-OSDCloudDriveMap -WarningAction SilentlyContinue)
        $map.Count | Should -Be 1
        $map[0].DriveLetter | Should -Be '*'
    }

    It 'disables cache discovery when logical disk inventory fails' {
        Mock Get-CimInstance { throw 'Logical disk inventory unavailable' } -ParameterFilter { $ClassName -eq 'Win32_LogicalDisk' }
        $map = @(Get-OSDCloudDriveMap -WarningAction SilentlyContinue)
        $map.Count | Should -Be 1
        $map[0].DriveLetter | Should -Be '*'
        $map[0].IsUsable | Should -BeFalse
    }
}

Describe 'Get-OSDCloudVolume' {
    It 'retains usable USB volumes and excludes unusable media without Storage partition commands' {
        Mock Get-OSDCloudDriveMap {
            [pscustomobject]@{ DriveLetter = 'D'; IsUSB = $true; IsUsable = $true }
            [pscustomobject]@{ DriveLetter = 'E'; IsUSB = $true; IsUsable = $false }
        }
        Mock Get-Volume {
            [pscustomobject]@{ DriveLetter = 'C'; Size = 128GB; SizeRemaining = 64GB }
            [pscustomobject]@{ DriveLetter = 'D'; Size = 32GB; SizeRemaining = 20GB }
            [pscustomobject]@{ DriveLetter = 'E'; Size = 0; SizeRemaining = 0 }
        }
        $volumes = @(Get-OSDCloudVolume)
        $volumes.DriveLetter | Should -Be @('C', 'D')
        $volumes[1].IsUSB | Should -BeTrue
    }

    It 'does not select a USB cache volume when disk inventory is unavailable' {
        Mock Get-OSDCloudDriveMap { [pscustomobject]@{ DriveLetter = '*'; IsUSB = $false; IsUsable = $false } }
        Mock Get-Volume { [pscustomobject]@{ DriveLetter = 'D'; Size = 32GB } }
        @(Get-OSDCloudVolume).Count | Should -Be 0
    }
}
