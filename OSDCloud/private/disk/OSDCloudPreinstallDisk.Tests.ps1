BeforeAll {
    . "$PSScriptRoot\OSDCloudPreinstallDisk.ps1"
    function diskpart.exe { param ($Mode, $Path) }
    function Invoke-CimMethod { [CmdletBinding()] param ($InputObject, $MethodName, $Arguments) }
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
        @{ Scenario = 'boot partition' }
        @{ Scenario = 'unknown boot state' }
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
            'boot partition' { $script:disks[0].Partitions = 1; $script:partitions = @([pscustomobject]@{ DiskIndex = 0; BootPartition = $true }) }
            'unknown boot state' { $script:disks[0].Partitions = 1; $script:partitions = @([pscustomobject]@{ DiskIndex = 0; BootPartition = $null }) }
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
