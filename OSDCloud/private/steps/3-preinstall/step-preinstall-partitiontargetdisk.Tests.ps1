BeforeAll {
    . "$PSScriptRoot\step-preinstall-partitiontargetdisk.ps1"
    . "$PSScriptRoot\..\..\disk\OSDCloudPreinstallDisk.ps1"
    . "$PSScriptRoot\..\..\disk\Get-OSDCloudDiskParameters.ps1"
    . "$PSScriptRoot\..\..\disk\Test-OSDCloudDiskLayout.ps1"
    $originalInvoke = $global:OSDCloudWorkflowInvoke
    $originalDevice = $global:OSDCoreDevice
    $originalIsVM = Get-Variable IsVM -Scope Global -ErrorAction SilentlyContinue
    $originalSystemDrive = $env:SystemDrive
}

AfterAll {
    $global:OSDCloudWorkflowInvoke = $originalInvoke
    $global:OSDCoreDevice = $originalDevice
    $env:SystemDrive = $originalSystemDrive
    if ($originalIsVM) { $global:IsVM = $originalIsVM.Value }
    else { Remove-Variable IsVM -Scope Global -ErrorAction SilentlyContinue }
}

Describe 'Storage-free partition step' {
    BeforeEach {
        $env:SystemDrive = 'X:'
        $global:OSDCoreDevice = [pscustomobject]@{ IsVM = $false }
        $global:IsVM = $false
        $global:OSDCloudWorkflowInvoke = [ordered]@{
            DeploymentDiskNumber = 0
            RecoveryPartition = [pscustomobject]@{ Force = $false; Skip = $false }
            PreinstallClearedDisk = [pscustomobject]@{
                Number = 0; PNPDeviceID = 'PCI\DISK'; SerialNumber = 'serial'; Size = 128GB
                ClearedAt = [datetime]::UtcNow.AddSeconds(-20)
            }
        }
        $script:disk = [pscustomobject]@{
            Number = 0; Eligible = $true; PNPDeviceID = 'PCI\DISK'
            SerialNumber = 'serial'; Size = 128GB; Partitions = @()
        }
        Mock Get-OSDCloudPreinstallDiskInventory { $script:disk }
        Mock Invoke-OSDCloudPreinstallDiskPart {}
        Mock Get-CimInstance {}
        Mock Get-PSDrive { [pscustomobject]@{ Name = 'C' } }
        Mock Start-Sleep {}
        Mock Write-Host {}
    }

    It 'creates the default GPT layout with automatically sized Windows and recovery' {
        step-preinstall-partitiontargetdisk
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 1 -Exactly -ParameterFilter {
            $Commands -contains 'select disk 0' -and $Commands -contains 'convert gpt' -and
            $Commands -contains 'create partition efi size=500' -and
            $Commands -contains 'create partition msr size=16' -and
            $Commands -contains 'shrink desired=2000 minimum=2000' -and
            $Commands -contains 'format quick fs=ntfs label="OS"' -and
            $Commands -contains 'format quick fs=ntfs label="Recovery"' -and
            $Commands -contains 'gpt attributes=0x8000000000000001'
        }
        $global:OSDCloudWorkflowInvoke.PreinstallClearedDisk | Should -BeNullOrEmpty
    }

    It 'does not partition disks in full Windows even with a cleared-disk record' {
        $env:SystemDrive = 'C:'
        { step-preinstall-partitiontargetdisk } | Should -Throw '*only supported in WinPE*'
        Should -Invoke Get-OSDCloudPreinstallDiskInventory -Times 0 -Exactly
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 0 -Exactly
    }

    It 'forwards fixed sizes, custom labels, and recovery policy' {
        $global:OSDCloudWorkflowInvoke.DiskLabelOS = 'Windows OS'
        $global:OSDCloudWorkflowInvoke.DiskLabelRecovery = 'WinRE'
        $global:OSDCloudWorkflowInvoke.DiskSizeSystem = 1GB
        $global:OSDCloudWorkflowInvoke.DiskSizeOS = 32GB
        $global:OSDCloudWorkflowInvoke.DiskSizeRecovery = 3GB
        step-preinstall-partitiontargetdisk
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 1 -Exactly -ParameterFilter {
            $Commands -contains 'create partition efi size=1024' -and
            $Commands -contains 'create partition primary size=32768' -and
            $Commands -contains 'create partition primary size=3072' -and
            $Commands -contains 'format quick fs=ntfs label="Windows OS"' -and
            $Commands -contains 'format quick fs=ntfs label="WinRE"' -and
            -not ($Commands -like 'shrink *')
        }
    }

    It 'omits recovery for a skip or virtual machine unless forced' -TestCases @(
        @{ Skip = $true; IsVM = $false; Force = $false; ExpectedRecovery = $false }
        @{ Skip = $false; IsVM = $true; Force = $false; ExpectedRecovery = $false }
        @{ Skip = $true; IsVM = $true; Force = $true; ExpectedRecovery = $true }
    ) {
        param ($Skip, $IsVM, $Force, $ExpectedRecovery)
        $global:OSDCoreDevice.IsVM = $IsVM
        step-preinstall-partitiontargetdisk -RecoveryPartitionSkip $Skip -RecoveryPartitionForce $Force
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 1 -Exactly -ParameterFilter {
            [bool]($Commands -contains 'assign letter=R') -eq $ExpectedRecovery
        }
    }

    It 'fails before DiskPart for <Scenario>' -TestCases @(
        @{ Scenario = 'missing confirmation' }
        @{ Scenario = 'different disk' }
        @{ Scenario = 'changed identity' }
        @{ Scenario = 'disk has partitions' }
        @{ Scenario = 'occupied drive letter' }
        @{ Scenario = 'insufficient capacity' }
    ) {
        param ($Scenario)
        switch ($Scenario) {
            'missing confirmation' { $global:OSDCloudWorkflowInvoke.PreinstallClearedDisk = $null }
            'different disk' { $global:OSDCloudWorkflowInvoke.DeploymentDiskNumber = 1 }
            'changed identity' { $script:disk.PNPDeviceID = 'PCI\OTHER' }
            'disk has partitions' { $script:disk.Partitions = @([pscustomobject]@{}) }
            'occupied drive letter' { Mock Get-CimInstance { [pscustomobject]@{ DeviceID = 'C:' } } }
            'insufficient capacity' { $global:OSDCloudWorkflowInvoke.DiskSizeOS = 128GB }
        }
        { step-preinstall-partitiontargetdisk } | Should -Throw
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 0 -Exactly
    }

    It 'does not reuse a clear confirmation after a failed DiskPart operation' {
        Mock Invoke-OSDCloudPreinstallDiskPart { throw 'DiskPart failed' }
        { step-preinstall-partitiontargetdisk } | Should -Throw '*DiskPart failed*'
        $global:OSDCloudWorkflowInvoke.PreinstallClearedDisk | Should -BeNullOrEmpty
    }
}
