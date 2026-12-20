BeforeAll {
    . "$PSScriptRoot\OSDCloudPreinstallDisk.ps1"
    function diskpart.exe { param ($Mode, $Path) }
    function Invoke-CimMethod { [CmdletBinding()] param ($InputObject, $MethodName, $Arguments) }
    function Get-CimAssociatedInstance { [CmdletBinding()] param ($InputObject, $Association, $ResultClassName) }
}

Describe 'Preinstall CIM disk inventory' {
    BeforeEach {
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
}

Describe 'WinPE boot source disk identification' {
    BeforeAll {
        $originalInvoke = $global:OSDCloudWorkflowInvoke
        $originalSystemDrive = $env:SystemDrive
    }
    BeforeEach {
        $env:SystemDrive = 'X:'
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
        $env:SystemDrive = $originalSystemDrive
    }

    It 'maps the source drive to its physical disk without Storage cmdlets' {
        Get-OSDCloudPreinstallBootSourceDiskNumber -Disks $script:sourceDisks | Should -Be 1
        Should -Invoke Get-CimAssociatedInstance -Times 1 -Exactly -ParameterFilter {
            $Association -eq 'Win32_LogicalDiskToPartition' -and $ResultClassName -eq 'Win32_DiskPartition'
        }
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
    It 'passes commands in a script and removes the temporary file' {
        $script:capturedPath = $null
        $script:capturedCommands = $null
        Mock diskpart.exe {
            $script:capturedPath = $Path
            $script:capturedCommands = @(Get-Content -LiteralPath $Path)
            $global:LASTEXITCODE = 0
        }
        Invoke-OSDCloudPreinstallDiskPart -Commands @('select disk 4', 'clean', 'exit')
        $script:capturedCommands | Should -Be @('select disk 4', 'clean', 'exit')
        Test-Path -LiteralPath $script:capturedPath | Should -BeFalse
    }

    It 'throws on native failure and removes the temporary file' {
        $script:capturedPath = $null
        Mock diskpart.exe {
            $script:capturedPath = $Path
            $global:LASTEXITCODE = 5
            'Synthetic DiskPart failure'
        }
        { Invoke-OSDCloudPreinstallDiskPart -Commands @('select disk 4', 'clean') } | Should -Throw '*exit code 5*'
        Test-Path -LiteralPath $script:capturedPath | Should -BeFalse
    }
}
