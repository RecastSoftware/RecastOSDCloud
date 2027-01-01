BeforeAll {
    . "$PSScriptRoot\OSDCloudPreinstallDisk.ps1"
    function diskpart.exe { param ($Mode, $Path) }
    function Invoke-CimMethod { [CmdletBinding()] param ($InputObject, $MethodName, $Arguments) }
    function Get-CimAssociatedInstance { [CmdletBinding()] param ($InputObject, $Association, $ResultClassName) }
}

Describe 'Preinstall CIM disk inventory' {
    BeforeAll {
        $originalDevice = $global:OSDCoreDevice
    }
    AfterAll {
        $global:OSDCoreDevice = $originalDevice
    }
    BeforeEach {
        $global:OSDCoreDevice = [pscustomobject]@{
            IsVM = $false; ComputerManufacturer = 'Contoso'; ComputerModel = 'Computer'
        }
        $script:disks = @(
            [pscustomobject]@{
                Index = 0; DeviceID = '\\.\PHYSICALDRIVE0'; PNPDeviceID = 'SCSI\DISK\0'
                Model = 'SSD'; SerialNumber = 'one'; Size = 128GB; InterfaceType = 'SCSI'
                ConfigManagerErrorCode = 0; Status = 'OK'; MediaLoaded = $true; Partitions = 0
            }
        )
        $script:partitions = @()
        $script:devices = @(
            [pscustomobject]@{ DeviceID = 'SCSI\DISK\0' }
            [pscustomobject]@{ DeviceID = 'PCI\CONTROLLER\0' }
            [pscustomobject]@{ DeviceID = 'HTREE\ROOT\0' }
        )
        $script:parents = @{
            'SCSI\DISK\0' = 'PCI\CONTROLLER\0'
            'PCI\CONTROLLER\0' = 'HTREE\ROOT\0'
            'HTREE\ROOT\0' = $null
        }
        Mock Get-CimInstance {
            switch ($ClassName) {
                'Win32_DiskDrive' { $script:disks }
                'Win32_DiskPartition' { $script:partitions }
                'Win32_PnPEntity' { $script:devices }
            }
        }
        Mock Invoke-CimMethod {
            [pscustomobject]@{ ReturnValue = 0; deviceProperties = @([pscustomobject]@{ Data = $script:parents[$InputObject.DeviceID] }) }
        }
        Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = [uint64]0; BusType = 17 } }
        Mock Get-OSDCloudPreinstallBootSourceDiskNumber { 1 }
    }

    It 'classifies a complete healthy physical ancestry as eligible' {
        $disk = @(Get-OSDCloudPreinstallDiskInventory)
        $disk.Count | Should -Be 1
        $disk[0].Number | Should -Be 0
        $disk[0].BusType | Should -Be 'Other'
        $disk[0].Eligible | Should -BeTrue
    }

    It 'excludes empty media with size <Size>' -TestCases @(
        @{ Size = $null }
        @{ Size = 0 }
    ) {
        param ($Size)
        $script:disks[0].Size = $Size
        @(Get-OSDCloudPreinstallDiskInventory)[0].Eligible | Should -BeFalse
    }

    It 'accepts a non-empty RAW disk without relying on MediaLoaded' {
        $script:disks[0].MediaLoaded = $false
        @(Get-OSDCloudPreinstallDiskInventory)[0].Eligible | Should -BeTrue
    }

    It 'fails closed for <Scenario>' -TestCases @(
        @{ Scenario = 'invalid identity' }
        @{ Scenario = 'missing ancestor' }
        @{ Scenario = 'truncated ancestry' }
        @{ Scenario = 'unknown controller' }
        @{ Scenario = 'cyclic ancestry' }
        @{ Scenario = 'USB ancestor' }
        @{ Scenario = 'virtual ancestor' }
        @{ Scenario = 'WinPE source disk' }
        @{ Scenario = 'incomplete partitions' }
        @{ Scenario = 'unhealthy disk' }
        @{ Scenario = 'offline disk' }
        @{ Scenario = 'read-only disk' }
        @{ Scenario = 'native USB bus' }
        @{ Scenario = 'native virtual bus' }
        @{ Scenario = 'unknown native bus' }
        @{ Scenario = 'unavailable disk attributes' }
    ) {
        param ($Scenario)
        switch ($Scenario) {
            'invalid identity' { $script:disks[0].DeviceID = '\\.\PHYSICALDRIVE1' }
            'missing ancestor' { $script:parents['SCSI\DISK\0'] = 'MISSING\DEVICE' }
            'truncated ancestry' { $script:parents['SCSI\DISK\0'] = $null }
            'unknown controller' { $script:parents['SCSI\DISK\0'] = 'HTREE\ROOT\0' }
            'cyclic ancestry' { $script:parents['PCI\CONTROLLER\0'] = 'SCSI\DISK\0' }
            'USB ancestor' {
                $script:devices += [pscustomobject]@{ DeviceID = 'USB\STORAGE\0' }
                $script:parents['SCSI\DISK\0'] = 'USB\STORAGE\0'
                $script:parents['USB\STORAGE\0'] = 'HTREE\ROOT\0'
            }
            'virtual ancestor' {
                $script:devices += [pscustomobject]@{ DeviceID = 'VMBUS\DEVICE\0' }
                $script:parents['SCSI\DISK\0'] = 'VMBUS\DEVICE\0'
                $script:parents['VMBUS\DEVICE\0'] = 'HTREE\ROOT\0'
            }
            'WinPE source disk' { Mock Get-OSDCloudPreinstallBootSourceDiskNumber { 0 } }
            'incomplete partitions' { $script:disks[0].Partitions = 1 }
            'unhealthy disk' { $script:disks[0].ConfigManagerErrorCode = 10 }
            'offline disk' { Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = [uint64]1; BusType = 17 } } }
            'read-only disk' { Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = [uint64]2; BusType = 17 } } }
            'native USB bus' { Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = [uint64]0; BusType = 7 } } }
            'native virtual bus' { Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = [uint64]0; BusType = 14 } } }
            'unknown native bus' { Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = [uint64]0; BusType = 0 } } }
            'unavailable disk attributes' { Mock Get-OSDCloudPreinstallDiskAttributes { throw 'Synthetic native failure' }; Mock Write-Warning {} }
        }
        $disk = @(Get-OSDCloudPreinstallDiskInventory)
        $disk.Count | Should -Be 1
        $disk[0].Eligible | Should -BeFalse
        $disk[0].Reason | Should -Not -BeNullOrEmpty
    }

    It 'allows an existing partition with boot flag <BootState> on a non-source disk' -TestCases @(
        @{ BootState = $true }
        @{ BootState = $null }
    ) {
        param ($BootState)
        $script:disks[0].Partitions = 1
        $script:partitions = @([pscustomobject]@{ DiskIndex = 0; BootPartition = $BootState })
        $disk = @(Get-OSDCloudPreinstallDiskInventory)
        $disk[0].Eligible | Should -BeTrue
    }

    Context 'QEMU guest disk' {
        BeforeEach {
            $global:OSDCoreDevice = [pscustomobject]@{
                IsVM = $true; ComputerManufacturer = 'QEMU'; ComputerModel = 'Standard PC (Q35 + ICH9, 2009)'
            }
            $qemuId = 'SCSI\DISK&VEN_QEMU&PROD_QEMU_HARDDISK\0'
            $script:disks[0].PNPDeviceID = $qemuId
            $script:disks[0].Model = 'QEMU QEMU HARDDISK'
            $script:devices += [pscustomobject]@{ DeviceID = $qemuId }
            $script:parents[$qemuId] = 'PCI\CONTROLLER\0'
            Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = [uint64]0; BusType = 11 } }
        }

        It 'admits a healthy guest disk and checks its native attributes' {
            $disk = @(Get-OSDCloudPreinstallDiskInventory)[0]
            $disk.Reason | Should -BeNullOrEmpty
            $disk.BusType | Should -Be 'VM Guest'
            $disk.Eligible | Should -BeTrue
            Should -Invoke Get-OSDCloudPreinstallDiskAttributes -Times 1 -Exactly
        }

        It 'fails closed for guest disk <Scenario>' -TestCases @(
            @{ Scenario = 'non-VM host' }
            @{ Scenario = 'USB ancestor' }
            @{ Scenario = 'VHD ancestor' }
            @{ Scenario = 'mounted VHD model' }
            @{ Scenario = 'source disk' }
            @{ Scenario = 'file-backed bus' }
            @{ Scenario = 'USB bus' }
            @{ Scenario = 'offline' }
        ) {
            param ($Scenario)
            $qemuId = $script:disks[0].PNPDeviceID
            switch ($Scenario) {
                'non-VM host' { $global:OSDCoreDevice.IsVM = $false }
                'USB ancestor' {
                    $script:devices += [pscustomobject]@{ DeviceID = 'USB\STORAGE\0' }
                    $script:parents[$qemuId] = 'USB\STORAGE\0'
                    $script:parents['USB\STORAGE\0'] = 'PCI\CONTROLLER\0'
                }
                'VHD ancestor' {
                    $script:devices += [pscustomobject]@{ DeviceID = 'ROOT\VHD\0' }
                    $script:parents[$qemuId] = 'ROOT\VHD\0'
                    $script:parents['ROOT\VHD\0'] = 'PCI\CONTROLLER\0'
                }
                'mounted VHD model' {
                    $script:disks[0].PNPDeviceID = 'SCSI\DISK\0'
                    $script:disks[0].Model = 'Microsoft Virtual Disk'
                }
                'source disk' { Mock Get-OSDCloudPreinstallBootSourceDiskNumber { 0 } }
                'file-backed bus' { Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = 0; BusType = 15 } } }
                'USB bus' { Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = 0; BusType = 7 } } }
                'offline' { Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = 1; BusType = 11 } } }
            }
            $disk = @(Get-OSDCloudPreinstallDiskInventory)[0]
            $disk.Eligible | Should -BeFalse
            $disk.Reason | Should -Not -BeNullOrEmpty
        }
    }

    Context 'Hyper-V guest disk' {
        BeforeEach {
            $global:OSDCoreDevice = [pscustomobject]@{
                IsVM = $true; ComputerManufacturer = 'Microsoft Corporation'; ComputerModel = 'Virtual Machine'
            }
            $script:disks[0].Model = 'Msft Virtual Disk'
            $script:devices += [pscustomobject]@{ DeviceID = 'VMBUS\CONTROLLER\0' }
            $script:parents['SCSI\DISK\0'] = 'VMBUS\CONTROLLER\0'
            $script:parents['VMBUS\CONTROLLER\0'] = 'HTREE\ROOT\0'
            Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = [uint64]0; BusType = 1 } }
        }

        It 'admits a healthy VMBUS disk and checks its native attributes' {
            $disk = @(Get-OSDCloudPreinstallDiskInventory)[0]
            $disk.BusType | Should -Be 'Hyper-V'
            $disk.Eligible | Should -BeTrue
            Should -Invoke Get-OSDCloudPreinstallDiskAttributes -Times 1 -Exactly
        }

        It 'fails closed for Hyper-V disk <Scenario>' -TestCases @(
            @{ Scenario = 'non-Hyper-V host' }
            @{ Scenario = 'non-VM host' }
            @{ Scenario = 'USB ancestor' }
            @{ Scenario = 'VHD ancestor' }
            @{ Scenario = 'other virtual model' }
            @{ Scenario = 'incomplete ancestry' }
            @{ Scenario = 'source disk' }
            @{ Scenario = 'file-backed bus' }
            @{ Scenario = 'storage spaces bus' }
            @{ Scenario = 'USB bus' }
            @{ Scenario = 'offline' }
            @{ Scenario = 'read-only' }
            @{ Scenario = 'unhealthy' }
            @{ Scenario = 'unavailable attributes' }
        ) {
            param ($Scenario)
            switch ($Scenario) {
                'non-Hyper-V host' { $global:OSDCoreDevice.ComputerManufacturer = 'Contoso' }
                'non-VM host' { $global:OSDCoreDevice.IsVM = $false }
                'USB ancestor' {
                    $script:devices += [pscustomobject]@{ DeviceID = 'USB\STORAGE\0' }
                    $script:parents['SCSI\DISK\0'] = 'USB\STORAGE\0'
                    $script:parents['USB\STORAGE\0'] = 'VMBUS\CONTROLLER\0'
                }
                'VHD ancestor' {
                    $script:devices += [pscustomobject]@{ DeviceID = 'ROOT\VHD\0' }
                    $script:parents['SCSI\DISK\0'] = 'ROOT\VHD\0'
                    $script:parents['ROOT\VHD\0'] = 'VMBUS\CONTROLLER\0'
                }
                'other virtual model' { $script:disks[0].Model = 'VMware Virtual Disk' }
                'incomplete ancestry' { $script:parents['VMBUS\CONTROLLER\0'] = 'MISSING\DEVICE' }
                'source disk' { Mock Get-OSDCloudPreinstallBootSourceDiskNumber { 0 } }
                'file-backed bus' { Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = 0; BusType = 15 } } }
                'storage spaces bus' { Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = 0; BusType = 16 } } }
                'USB bus' { Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = 0; BusType = 7 } } }
                'offline' { Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = 1; BusType = 1 } } }
                'read-only' { Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = 2; BusType = 1 } } }
                'unhealthy' { $script:disks[0].Status = 'Error' }
                'unavailable attributes' { Mock Get-OSDCloudPreinstallDiskAttributes { throw 'Synthetic failure' }; Mock Write-Warning {} }
            }
            $disk = @(Get-OSDCloudPreinstallDiskInventory)[0]
            $disk.Eligible | Should -BeFalse
            $disk.Reason | Should -Not -BeNullOrEmpty
        }
    }
}

Describe 'WinPE boot source disk identification' {
    BeforeAll {
        $originalInvoke = $global:OSDCloudWorkflowInvoke
        $originalSourceReassignment = $global:OSDCloudPreinstallBootSourceReassignment
        $originalSystemDrive = $env:SystemDrive
    }
    BeforeEach {
        $env:SystemDrive = 'X:'
        $global:OSDCloudPreinstallBootSourceReassignment = $null
        $global:OSDCloudWorkflowInvoke = [ordered]@{ USBPartitions = @() }
        $script:sourceDisks = @(
            [pscustomobject]@{ Index = 0; PNPDeviceID = 'PCI\TARGET'; SerialNumber = 'target'; Size = 128GB }
            [pscustomobject]@{ Index = 1; PNPDeviceID = 'USB\SOURCE'; SerialNumber = 'source'; Size = 64GB }
        )
        Mock Get-ItemProperty { [pscustomobject]@{ PEBootRamdiskSourceDrive = 'E:' } }
        Mock Get-CimInstance { [pscustomobject]@{ DeviceID = 'E:' } }
        Mock Get-CimAssociatedInstance { [pscustomobject]@{ DiskIndex = 1 } }
    }
    AfterAll {
        $global:OSDCloudWorkflowInvoke = $originalInvoke
        $global:OSDCloudPreinstallBootSourceReassignment = $originalSourceReassignment
        $env:SystemDrive = $originalSystemDrive
    }

    It 'maps the source drive to its physical disk without Storage cmdlets' {
        Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks | Should -Be 1
        Should -Invoke Get-CimAssociatedInstance -Times 1 -Exactly -ParameterFilter {
            $Association -eq 'Win32_LogicalDiskToPartition' -and $ResultClassName -eq 'Win32_DiskPartition'
        }
    }

    It 'reports a local boot-source mapping without overriding its protection' {
        Mock Write-Host {}
        Mock Get-ItemProperty {
            [pscustomobject]@{ PEBootType = 'Ramdisk:SourceIdentified'; PEBootRamdiskSourceDrive = 'C:' }
        }
        Mock Get-CimInstance {
            [pscustomobject]@{ DeviceID = 'C:'; DriveType = 3; VolumeName = 'OS'; FileSystem = 'NTFS' }
        }
        Mock Get-CimAssociatedInstance {
            [pscustomobject]@{ DiskIndex = 0; DeviceID = 'Disk #0, Partition #2' }
        }
        Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks | Should -Be 0
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter {
            $Object -like '*PEBootType=Ramdisk:SourceIdentified; PEBootRamdiskSourceDrive=C:*'
        }
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter {
            $Object -like '*WinPE source C: maps to disk 0, partition Disk #0, Partition #2*protected from clearing*'
        }
    }

    It 'accepts an explicitly identified optical boot without a source drive letter' {
        Mock Get-ItemProperty { [pscustomobject]@{ PEBootType = 'Ramdisk:OpticalDrive' } }
        @(Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks).Count | Should -Be 0
        Should -Invoke Get-CimAssociatedInstance -Times 0 -Exactly
    }

    It 'accepts a <BootType> network boot without a source drive letter' -TestCases @(
        @{ BootType = 'Remote' }
        @{ BootType = 'RemoteV6' }
    ) {
        param ($BootType)
        $script:bootType = $BootType
        Mock Get-ItemProperty { [pscustomobject]@{ PEBootType = $script:bootType } }
        @(Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks).Count | Should -Be 0
        Should -Invoke Get-CimAssociatedInstance -Times 0 -Exactly
    }

    It 'reports the boot type when the source is not recorded' {
        Mock Get-ItemProperty { [pscustomobject]@{ PEBootType = 'Ramdisk:SourceUnidentified' } }
        { Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks } |
            Should -Throw '*not recorded (PEBootType=Ramdisk:SourceUnidentified)*'
    }

    It 'resolves a reassigned boot-source volume rather than its reused original letter' {
        $script:sourceVolumeId = '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\'
        $global:OSDCloudWorkflowInvoke.PreinstallDriveLetterReassignments = @([pscustomobject]@{
            OriginalDriveLetter = 'E:'; DriveLetter = 'H:'; VolumeId = $script:sourceVolumeId; Released = $true
        })
        Mock Invoke-OSDCloudPreinstallMountVol { $script:sourceVolumeId }
        Mock Get-CimInstance { [pscustomobject]@{ DeviceID = 'H:' } } -ParameterFilter { $Filter -eq "DeviceID = 'H:'" }
        Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks | Should -Be 1
        Should -Invoke Get-CimInstance -Times 1 -Exactly -ParameterFilter { $Filter -eq "DeviceID = 'H:'" }
        Should -Invoke Get-CimInstance -Times 0 -Exactly -ParameterFilter { $Filter -eq "DeviceID = 'E:'" }
    }

    It 'fails closed when a reassigned boot-source volume has changed' {
        $global:OSDCloudWorkflowInvoke.PreinstallDriveLetterReassignments = @([pscustomobject]@{
            OriginalDriveLetter = 'E:'; DriveLetter = 'H:'
            VolumeId = '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\'; Released = $true
        })
        Mock Invoke-OSDCloudPreinstallMountVol { '\\?\Volume{fedcba98-7654-3210-fedc-ba9876543210}\' }
        { Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks } | Should -Throw '*reassigned volume identity*'
        Should -Invoke Get-CimInstance -Times 0 -Exactly
    }

    It 'protects the session source after a workflow reset even when saved USB state is ignored' {
        $script:sourceVolumeId = '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\'
        $global:OSDCloudPreinstallBootSourceReassignment = [pscustomobject]@{
            OriginalDriveLetter = 'E:'; DriveLetter = 'H:'; VolumeId = $script:sourceVolumeId; Released = $true
        }
        $global:OSDCloudWorkflowInvoke = [ordered]@{ USBPartitions = @(); PreinstallDriveLetterReassignments = @() }
        Mock Invoke-OSDCloudPreinstallMountVol { $script:sourceVolumeId }
        Mock Get-CimInstance { [pscustomobject]@{ DeviceID = 'H:' } } -ParameterFilter { $Filter -eq "DeviceID = 'H:'" }
        Mock Get-CimAssociatedInstance { [pscustomobject]@{ DiskIndex = 0 } } -ParameterFilter { $InputObject.DeviceID -eq 'E:' }
        Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks -IgnoreSavedUsb | Should -Be 1
        Should -Invoke Get-CimInstance -Times 0 -Exactly -ParameterFilter { $Filter -eq "DeviceID = 'E:'" }
    }

    It 'fails closed when the session source volume is no longer mounted at its verified letter' {
        $global:OSDCloudPreinstallBootSourceReassignment = [pscustomobject]@{
            OriginalDriveLetter = 'E:'; DriveLetter = 'H:'
            VolumeId = '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\'; Released = $true
        }
        Mock Invoke-OSDCloudPreinstallMountVol { '\\?\Volume{fedcba98-7654-3210-fedc-ba9876543210}\' }
        { Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks -IgnoreSavedUsb } | Should -Throw '*reassigned volume identity*'
        Should -Invoke Get-CimInstance -Times 0 -Exactly
    }

    It 'fails closed if the recorded source disappears after a session reassignment' {
        $global:OSDCloudPreinstallBootSourceReassignment = [pscustomobject]@{
            OriginalDriveLetter = 'E:'; DriveLetter = 'H:'
            VolumeId = '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\'; Released = $true
        }
        Mock Get-ItemProperty { [pscustomobject]@{ PEBootType = 'Remote' } }
        { Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks -IgnoreSavedUsb } | Should -Throw '*saved session reassignment*'
    }

    It 'accepts optical boot when the source drive property is empty' {
        Mock Get-ItemProperty { [pscustomobject]@{ PEBootType = 'Ramdisk:OpticalDrive'; PEBootRamdiskSourceDrive = '' } }
        @(Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks).Count | Should -Be 0
    }

    It 'accepts a source letter only when its optical drive and boot type agree' {
        Mock Get-ItemProperty { [pscustomobject]@{ PEBootType = 'Ramdisk:OpticalDrive'; PEBootRamdiskSourceDrive = 'E:' } }
        Mock Get-CimInstance { [pscustomobject]@{ DeviceID = 'E:'; DriveType = 5 } }
        @(Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks).Count | Should -Be 0
        Should -Invoke Get-CimAssociatedInstance -Times 0 -Exactly
    }

    It 'retains the source disk identity after its USB letter is removed' {
        $global:OSDCloudWorkflowInvoke.USBPartitions = @([pscustomobject]@{
            DriveLetter = 'E:'; Removed = $true; DiskNumber = 1
            PNPDeviceID = 'USB\SOURCE'; SerialNumber = 'source'; Size = 64GB
        })
        Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks | Should -Be 1
        Should -Invoke Get-CimInstance -Times 0 -Exactly
    }

    It 'ignores stale saved USB state when resolving a newly mounted GUI source' {
        $global:OSDCloudWorkflowInvoke.USBPartitions = @([pscustomobject]@{
            DriveLetter = 'E:'; Removed = $true; DiskNumber = 0
            PNPDeviceID = 'PCI\OLD'; SerialNumber = 'old'; Size = 128GB
        })
        Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks -IgnoreSavedUsb | Should -Be 1
        Should -Invoke Get-CimInstance -Times 1 -Exactly
    }

    It 'fails closed for <Scenario>' -TestCases @(
        @{ Scenario = 'missing registry value' }
        @{ Scenario = 'unidentified boot type' }
        @{ Scenario = 'contradictory optical source' }
        @{ Scenario = 'invalid source drive' }
        @{ Scenario = 'RAM drive source' }
        @{ Scenario = 'missing logical drive' }
        @{ Scenario = 'ambiguous source partition' }
        @{ Scenario = 'missing physical disk' }
        @{ Scenario = 'replaced USB source' }
    ) {
        param ($Scenario)
        switch ($Scenario) {
            'missing registry value' { Mock Get-ItemProperty { throw 'not found' } }
            'unidentified boot type' {
                Mock Get-ItemProperty { [pscustomobject]@{ PEBootType = 'Ramdisk:SourceUnidentified' } }
            }
            'contradictory optical source' {
                Mock Get-CimInstance { [pscustomobject]@{ DeviceID = 'E:'; DriveType = 5 } }
                Mock Get-ItemProperty { [pscustomobject]@{ PEBootType = 'Ramdisk:SourceIdentified'; PEBootRamdiskSourceDrive = 'E:' } }
            }
            'invalid source drive' { Mock Get-ItemProperty { [pscustomobject]@{ PEBootRamdiskSourceDrive = '' } } }
            'RAM drive source' { Mock Get-ItemProperty { [pscustomobject]@{ PEBootRamdiskSourceDrive = 'X:' } } }
            'missing logical drive' { Mock Get-CimInstance {} }
            'ambiguous source partition' {
                Mock Get-CimAssociatedInstance { [pscustomobject]@{ DiskIndex = 0 }; [pscustomobject]@{ DiskIndex = 1 } }
            }
            'missing physical disk' { Mock Get-CimAssociatedInstance { [pscustomobject]@{ DiskIndex = 2 } } }
            'replaced USB source' {
                $global:OSDCloudWorkflowInvoke.USBPartitions = @([pscustomobject]@{
                    DriveLetter = 'E:'; Removed = $true; DiskNumber = 1
                    PNPDeviceID = 'USB\OLD'; SerialNumber = 'source'; Size = 64GB
                })
            }
        }
        { Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks } | Should -Throw '*WinPE boot source*'
    }
}

Describe 'Preinstall DiskPart script runner' {
    BeforeEach {
        $script:originalTemp = $env:TEMP
        $env:TEMP = $TestDrive
    }

    AfterEach {
        $env:TEMP = $script:originalTemp
    }

    It 'retains the UTF-8 script in the deployment logs on success' {
        $script:capturedPath = $null
        $script:capturedCommands = $null
        $script:capturedBytes = $null
        Mock diskpart.exe {
            $script:capturedPath = $Path
            $script:capturedBytes = [System.IO.File]::ReadAllBytes($Path)
            $script:capturedCommands = @(Get-Content -LiteralPath $Path)
            $global:LASTEXITCODE = 0
        }
        Invoke-OSDCloudPreinstallDiskPart -Commands @('select disk 4', 'clean', 'exit')
        @($script:capturedBytes[0..2]) | Should -Be @(0xEF, 0xBB, 0xBF)
        [System.Text.Encoding]::UTF8.GetString($script:capturedBytes, 3, $script:capturedBytes.Length - 3) |
            Should -Be "select disk 4`r`nclean`r`nexit`r`n"
        $script:capturedCommands | Should -Be @('select disk 4', 'clean', 'exit')
        (Split-Path -Parent $script:capturedPath) | Should -Be (Join-Path $TestDrive 'osdcloud-logs')
        Test-Path -LiteralPath $script:capturedPath | Should -BeTrue
    }

    It 'retains the script and reports its path on native failure' {
        $script:capturedPath = $null
        Mock diskpart.exe {
            $script:capturedPath = $Path
            $global:LASTEXITCODE = 5
            'Synthetic DiskPart failure'
        }
        try {
            Invoke-OSDCloudPreinstallDiskPart -Commands @('select disk 4', 'clean')
            throw 'DiskPart failure was not reported.'
        }
        catch {
            $_.Exception.Message | Should -Match 'exit code 5'
            $_.Exception.Message | Should -Match ([regex]::Escape($script:capturedPath))
        }
        Test-Path -LiteralPath $script:capturedPath | Should -BeTrue
        Get-Content -LiteralPath ([System.IO.Path]::ChangeExtension($script:capturedPath, '.log')) -Raw |
            Should -Match 'Synthetic DiskPart failure'
    }

    It 'retains and displays native output even when DiskPart exits zero' {
        $script:capturedPath = $null
        Mock Write-Host {}
        Mock diskpart.exe {
            $script:capturedPath = $Path
            $global:LASTEXITCODE = 0
            'Synthetic native output'
        }
        @(Invoke-OSDCloudPreinstallDiskPart -Commands @('list disk', 'exit')).Count | Should -Be 0
        $logPath = [System.IO.Path]::ChangeExtension($script:capturedPath, '.log')
        $log = Get-Content -LiteralPath $logPath -Raw
        $log | Should -Match 'list disk'
        $log | Should -Match 'Synthetic native output'
        $log | Should -Match 'Exit code: 0'
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { $Object -eq 'Synthetic native output' }
    }

    It 'surfaces a log write failure without masking the native failure' {
        Mock Write-Warning {}
        Mock diskpart.exe {
            [void][System.IO.Directory]::CreateDirectory([System.IO.Path]::ChangeExtension($Path, '.log'))
            $global:LASTEXITCODE = 5
            'Synthetic native failure'
        }
        { Invoke-OSDCloudPreinstallDiskPart -Commands @('list disk') } | Should -Throw '*exit code 5*'
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like 'Could not save DiskPart output*' }
    }

    It 'retains separate scripts for successive DiskPart invocations' {
        $script:capturedPaths = @()
        Mock diskpart.exe {
            $script:capturedPaths += $Path
            $global:LASTEXITCODE = 0
        }
        Invoke-OSDCloudPreinstallDiskPart -Commands @('select disk 4', 'clean', 'exit')
        Invoke-OSDCloudPreinstallDiskPart -Commands @('select disk 4', 'convert gpt', 'exit')
        $script:capturedPaths.Count | Should -Be 2
        $script:capturedPaths[0] | Should -Not -Be $script:capturedPaths[1]
        @(Get-Content -LiteralPath $script:capturedPaths[0]) | Should -Be @('select disk 4', 'clean', 'exit')
        @(Get-Content -LiteralPath $script:capturedPaths[1]) | Should -Be @('select disk 4', 'convert gpt', 'exit')
    }

    It 'does not invoke DiskPart when the script cannot be written' {
        $blockedPath = Join-Path $TestDrive 'not-a-directory'
        Set-Content -LiteralPath $blockedPath -Value 'test'
        $env:TEMP = $blockedPath
        Mock diskpart.exe { throw 'DiskPart must not be invoked.' }
        { Invoke-OSDCloudPreinstallDiskPart -Commands @('list disk') } | Should -Throw
        Should -Invoke diskpart.exe -Times 0 -Exactly
    }

    It 'preserves non-ASCII text in the encoded script' {
        $script:capturedBytes = $null
        $command = 'format quick fs=ntfs label="Donn' + [char]0x00E9 + 'es"'
        Mock diskpart.exe {
            $script:capturedBytes = [System.IO.File]::ReadAllBytes($Path)
            $global:LASTEXITCODE = 0
        }
        Invoke-OSDCloudPreinstallDiskPart -Commands @($command, 'exit')
        [System.Text.Encoding]::UTF8.GetString($script:capturedBytes, 3, $script:capturedBytes.Length - 3) |
            Should -Be "$command`r`nexit`r`n"
    }
}
