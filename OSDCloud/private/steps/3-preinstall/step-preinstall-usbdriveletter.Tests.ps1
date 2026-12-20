BeforeAll {
    . "$PSScriptRoot\..\..\disk\OSDCloudPreinstallDisk.ps1"
    . "$PSScriptRoot\step-preinstall-removeusbdriveletter.ps1"
    . "$PSScriptRoot\step-preinstall-restoreusbdriveletter.ps1"
    . "$PSScriptRoot\step-preinstall-cleartargetdisk.ps1"
    . "$PSScriptRoot\step-preinstall-partitiontargetdisk.ps1"
    . "$PSScriptRoot\..\..\Invoke-OSDCloudTimedOperation.ps1"
    . "$PSScriptRoot\..\..\disk\Get-OSDCloudDiskParameters.ps1"
    . "$PSScriptRoot\..\..\disk\Test-OSDCloudDiskLayout.ps1"
    function Get-CimAssociatedInstance {
        [CmdletBinding()] param ($InputObject, $Association, $ResultClassName)
    }
    $originalDrive = $env:SystemDrive
    $originalInvoke = $global:OSDCloudWorkflowInvoke
    $originalDevice = $global:OSDCoreDevice
}

AfterAll {
    $env:SystemDrive = $originalDrive
    $global:OSDCloudWorkflowInvoke = $originalInvoke
    $global:OSDCoreDevice = $originalDevice
}

Describe 'Storage-free USB drive letter handling' {
    BeforeEach {
        $env:SystemDrive = 'X:'
        $global:OSDCloudWorkflowInvoke = [ordered]@{ USBPartitions = $null }
        $script:volumeId = '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\'
        $script:disk = [pscustomobject]@{ Number = 1; BusType = 'USB'; Partitions = @([pscustomobject]@{ DiskIndex = 1 }) }
        Mock Get-OSDCloudPreinstallDiskInventory { $script:disk }
        Mock Get-CimAssociatedInstance { [pscustomobject]@{ DeviceID = 'E:' } }
        Mock Get-CimInstance {}
        Mock Get-PSDrive {}
        Mock Invoke-OSDCloudPreinstallMountVol {
            if ($Arguments[-1] -eq '/L') { $script:volumeId }
        }

    }

    It 'removes and restores the original letter by stable volume identifier' {
        step-preinstall-removeusbdriveletter
        $global:OSDCloudWorkflowInvoke.USBPartitions[0].Removed | Should -BeTrue
        Should -Invoke Invoke-OSDCloudPreinstallMountVol -Times 1 -Exactly -ParameterFilter { $Arguments[0] -eq 'E:\' -and $Arguments[1] -eq '/D' }
        step-preinstall-restoreusbdriveletter
        $global:OSDCloudWorkflowInvoke.USBPartitions[0].Removed | Should -BeFalse
        Should -Invoke Invoke-OSDCloudPreinstallMountVol -Times 1 -Exactly -ParameterFilter { $Arguments[0] -eq 'E:\' -and $Arguments[1] -eq $script:volumeId }
    }

    It 'uses an available replacement letter when the original is occupied' {
        step-preinstall-removeusbdriveletter
        Mock Get-CimInstance { [pscustomobject]@{ DeviceID = 'E:' }; [pscustomobject]@{ DeviceID = 'C:' } }
        step-preinstall-restoreusbdriveletter
        Should -Invoke Invoke-OSDCloudPreinstallMountVol -Times 1 -Exactly -ParameterFilter { $Arguments[0] -eq 'D:\' -and $Arguments[1] -eq $script:volumeId }
    }

    It 'does not remove any letters when disk ancestry is unknown' {
        $script:disk.BusType = 'Unknown'
        { step-preinstall-removeusbdriveletter } | Should -Throw '*Cannot identify all disk buses*'
        Should -Invoke Invoke-OSDCloudPreinstallMountVol -Times 0 -Exactly
    }

    It 'does not remove a letter when its volume identity is ambiguous' {
        Mock Invoke-OSDCloudPreinstallMountVol { 'not a volume ID' }
        { step-preinstall-removeusbdriveletter } | Should -Throw '*volume identity*' 
        Should -Invoke Invoke-OSDCloudPreinstallMountVol -Times 0 -Exactly -ParameterFilter { $Arguments[-1] -eq '/D' }
    }

    It 'retains a pending restoration if MountVol fails' {
        step-preinstall-removeusbdriveletter
        Mock Invoke-OSDCloudPreinstallMountVol { throw 'MountVol failed' }
        { step-preinstall-restoreusbdriveletter } | Should -Throw '*MountVol failed*'
        $global:OSDCloudWorkflowInvoke.USBPartitions[0].Removed | Should -BeTrue
    }

    It 'refuses a second removal while a volume is awaiting restoration' {
        step-preinstall-removeusbdriveletter
        { step-preinstall-removeusbdriveletter } | Should -Throw '*pending restoration*'
        $global:OSDCloudWorkflowInvoke.USBPartitions[0].Removed | Should -BeTrue
    }

    It 'restores earlier USB letters when a later removal fails' {
        $script:disk.Partitions = @([pscustomobject]@{ Tag = 1 }, [pscustomobject]@{ Tag = 2 })
        Mock Get-CimAssociatedInstance {
            if ($InputObject.Tag -eq 1) { [pscustomobject]@{ DeviceID = 'E:' } }
            else { [pscustomobject]@{ DeviceID = 'F:' } }
        }
        Mock Invoke-OSDCloudPreinstallMountVol {
            if ($Arguments[1] -eq '/L') {
                if ($Arguments[0] -eq 'E:\') { $script:volumeId }
                else { '\\?\Volume{fedcba98-7654-3210-fedc-ba9876543210}\' }
            }
            elseif ($Arguments[0] -eq 'F:\' -and $Arguments[1] -eq '/D') {
                throw 'Synthetic removal failure'
            }
        }
        { step-preinstall-removeusbdriveletter } | Should -Throw '*Synthetic removal failure*'
        Should -Invoke Invoke-OSDCloudPreinstallMountVol -Times 1 -Exactly -ParameterFilter {
            $Arguments[0] -eq 'E:\' -and $Arguments[1] -eq $script:volumeId
        }
        $global:OSDCloudWorkflowInvoke.USBPartitions[0].Removed | Should -BeFalse
    }

    It 'runs all four preinstall steps without Storage cmdlets' {
        $global:OSDCloudWorkflowInvoke = [ordered]@{
            USBPartitions = $null; Force = $true; DeploymentDiskNumber = 0; Durations = @{}
            RecoveryPartition = [pscustomobject]@{ Force = $false; Skip = $false }
        }
        $global:OSDCoreDevice = [pscustomobject]@{
            IsVM = $false
            DiskDrives = @([pscustomobject]@{ Index = 0; PNPDeviceID = 'PCI\DISK'; SerialNumber = 'serial'; Size = 128GB })
        }
        $script:targetDisk = [pscustomobject]@{
            Number = 0; Eligible = $true; BusType = 'Other'; PNPDeviceID = 'PCI\DISK'
            SerialNumber = 'serial'; Size = 128GB; FriendlyName = 'SSD'; Partitions = @()
        }
        Mock Get-OSDCloudPreinstallDiskInventory { $script:targetDisk; $script:disk }
        Mock Invoke-OSDCloudPreinstallDiskPart {}
        Mock Get-PSDrive { [pscustomobject]@{ Name = 'C' } }
        Mock Start-Sleep {}
        Mock Write-Host {}
        step-preinstall-removeusbdriveletter
        step-preinstall-cleartargetdisk -Confirm:$false
        step-preinstall-partitiontargetdisk
        step-preinstall-restoreusbdriveletter
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 1 -Exactly -ParameterFilter { $Commands -contains 'clean' }
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 1 -Exactly -ParameterFilter { $Commands -contains 'convert gpt' }
        $global:OSDCloudWorkflowInvoke.USBPartitions[0].Removed | Should -BeFalse
    }
}

Describe 'Preinstall command dependencies' {
    It 'does not invoke Storage cmdlets in the preinstall call path' {
        $paths = @(
            "$PSScriptRoot\step-preinstall-cleartargetdisk.ps1"
            "$PSScriptRoot\step-preinstall-partitiontargetdisk.ps1"
            "$PSScriptRoot\step-preinstall-removeusbdriveletter.ps1"
            "$PSScriptRoot\step-preinstall-restoreusbdriveletter.ps1"
            "$PSScriptRoot\step-preinstall-enablehighperformance.ps1"
            "$PSScriptRoot\..\..\disk\OSDCloudPreinstallDisk.ps1"
            "$PSScriptRoot\..\..\disk\Get-OSDCloudDiskParameters.ps1"
            "$PSScriptRoot\..\..\disk\Test-OSDCloudDiskLayout.ps1"
            "$PSScriptRoot\..\..\Invoke-OSDCloudTimedOperation.ps1"
        )
        $storageCommands = foreach ($path in $paths) {
            $tokens = $null
            $parseErrors = $null
            $ast = [System.Management.Automation.Language.Parser]::ParseFile($path, [ref]$tokens, [ref]$parseErrors)
            if ($parseErrors.Count -gt 0) { throw ($parseErrors -join "`n") }
            $ast.FindAll({
                param ($node)
                $node -is [System.Management.Automation.Language.CommandAst] -and
                $node.GetCommandName() -match '^(Get|Set|New|Clear|Initialize|Format|Remove|Resize|Add)-(Disk|Partition|Volume)(AccessPath)?$'
            }, $true) | ForEach-Object { $_.Extent.Text }
        }
        @($storageCommands).Count | Should -Be 0
    }
}
