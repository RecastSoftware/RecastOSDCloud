BeforeAll {
    function Invoke-CimMethod { [CmdletBinding()] param ($InputObject, $MethodName, $Arguments) }
    . "$PSScriptRoot\OSDCloudTargetDiskSelection.ps1"
    . "$PSScriptRoot\OSDCloudPreinstallDisk.ps1"
    . "$PSScriptRoot\Get-OSDCloudDiskParameters.ps1"
    . "$PSScriptRoot\Test-OSDCloudDiskLayout.ps1"
    $script:realInventory = (Get-Item Function:\Get-OSDCloudPreinstallDiskInventory).ScriptBlock
    $originalDevice = $global:OSDCoreDevice
    $originalDeploy = $global:OSDCloudDeploy
    $originalSettings = $global:OSDCloudWorkflowSettingsUser
    $originalDrive = $env:SystemDrive
}

AfterAll {
    $global:OSDCoreDevice = $originalDevice
    $global:OSDCloudDeploy = $originalDeploy
    $global:OSDCloudWorkflowSettingsUser = $originalSettings
    $env:SystemDrive = $originalDrive
}

Describe 'GUI target disk candidates' {
    BeforeEach {
        $env:SystemDrive = 'X:'
        $global:OSDCloudDeploy = [pscustomobject]@{ DiskSizeOS = $null }
        $global:OSDCloudWorkflowSettingsUser = [pscustomobject]@{
            RecoveryPartition = [pscustomobject]@{ Force = $false; Skip = $false }
        }
        $script:disks = @(
            [pscustomobject]@{ Number = 0; Eligible = $true; PNPDeviceID = 'PCI\DISK0'; SerialNumber = 'zero'; Size = 100GB; DeviceID = '\\.\PHYSICALDRIVE0'; FriendlyName = 'First SSD' }
            [pscustomobject]@{ Number = 1; Eligible = $true; PNPDeviceID = 'PCI\DISK1'; SerialNumber = 'one'; Size = 200GB; DeviceID = '\\.\PHYSICALDRIVE1'; FriendlyName = 'Second SSD' }
            [pscustomobject]@{ Number = 2; Eligible = $false; PNPDeviceID = 'USB\DISK2'; SerialNumber = 'two'; Size = 64GB; DeviceID = '\\.\PHYSICALDRIVE2'; FriendlyName = 'USB' }
        )
        $global:OSDCoreDevice = [pscustomobject]@{
            IsVM = $false
            LocalDisk = @([pscustomobject]@{ Number = 0; DiskNumber = 0; Size = 100GB; FriendlyName = 'First SSD' })
            DiskDrives = @(
                [pscustomobject]@{ Index = 0; PNPDeviceID = 'PCI\DISK0'; SerialNumber = 'zero'; Size = 100GB }
                [pscustomobject]@{ Index = 1; PNPDeviceID = 'PCI\DISK1'; SerialNumber = 'one'; Size = 200GB }
                [pscustomobject]@{ Index = 2; PNPDeviceID = 'USB\DISK2'; SerialNumber = 'two'; Size = 64GB }
            )
        }
        $script:task = [pscustomobject]@{ steps = @(
            [pscustomobject]@{ command = 'step-preinstall-partitiontargetdisk'; parameters = [pscustomobject]@{} }
        ) }
        Mock Get-OSDCloudPreinstallDiskInventory { $script:disks }
    }

    It 'lists eligible startup identities including disk zero, without Storage cmdlets' {
        $choices = @(Get-OSDCloudTargetDiskCandidates -Task $script:task)
        @($choices.Number) | Should -Be @(0, 1)
        $choices[0].DisplayName | Should -Match 'Disk 0.*First SSD.*100 GB'
        $choices[1].Disk.Number | Should -Be 1
        Should -Invoke Get-OSDCloudPreinstallDiskInventory -Times 1 -Exactly -ParameterFilter { $IgnoreSavedUsb }
    }

    It 'excludes unsafe, duplicate, changed and insufficient disks' {
        $script:disks[0].SerialNumber = 'changed'
        $global:OSDCloudDeploy.DiskSizeOS = 201GB
        @(Get-OSDCloudTargetDiskCandidates -Task $script:task).Count | Should -Be 0
        $global:OSDCloudDeploy.DiskSizeOS = $null
        $script:disks += $script:disks[1]
        @(Get-OSDCloudTargetDiskCandidates -Task $script:task).Count | Should -Be 0
    }

    It 'uses the selected task recovery settings when filtering capacity' {
        $global:OSDCloudDeploy.DiskSizeOS = 99GB
        $script:task.steps[0].parameters | Add-Member RecoveryPartitionSkip $true
        @(Get-OSDCloudTargetDiskCandidates -Task $script:task).Count | Should -Be 2
        $script:task.steps[0].parameters.RecoveryPartitionSkip = $false
        @(Get-OSDCloudTargetDiskCandidates -Task $script:task).Number | Should -Be 1
    }

    It 'rejects a selection whose current identity changed' {
        $selection = @(Get-OSDCloudTargetDiskCandidates -Task $script:task)[0]
        $script:disks[0].PNPDeviceID = 'PCI\OTHER'
        { Confirm-OSDCloudTargetDiskSelection -Selection $selection -Task $script:task } | Should -Throw '*no longer eligible*'
    }

    It 'surfaces an unavailable WinPE source instead of choosing a disk' {
        Mock Get-OSDCloudPreinstallDiskInventory { throw 'WinPE source unavailable' }
        { Get-OSDCloudTargetDiskCandidates -Task $script:task } | Should -Throw '*WinPE source unavailable*'
    }

    It 'rejects a standard disk step with a script block instead of offering a target' {
        $script:task.steps[0] | Add-Member scriptblock 'Write-Output "unexpected"'
        { Get-OSDCloudTargetDiskCandidates -Task $script:task } | Should -Throw '*script block*'
    }

    It 'offers and revalidates an optical-boot Hyper-V target through the real inventory' {
        $hyperVDisk = [pscustomobject]@{
            Index = 0; DeviceID = '\\.\PHYSICALDRIVE0'; PNPDeviceID = 'SCSI\DISK\0'
            Model = 'Msft Virtual Disk'; SerialNumber = ''; Size = 50GB; InterfaceType = 'SCSI'
            ConfigManagerErrorCode = 0; Status = 'OK'; MediaLoaded = $true; Partitions = 0
        }
        $global:OSDCoreDevice = [pscustomobject]@{
            IsVM = $true; ComputerManufacturer = 'Microsoft Corporation'; ComputerModel = 'Virtual Machine'
            DiskDrives = @($hyperVDisk)
            LocalDisk = @([pscustomobject]@{ Number = 0; DiskNumber = 0; Size = 50GB; FriendlyName = 'Msft Virtual Disk' })
        }
        $script:hyperVDisk = $hyperVDisk
        $script:hyperVParents = @{ 'SCSI\DISK\0' = 'VMBUS\CONTROLLER\0'; 'VMBUS\CONTROLLER\0' = 'HTREE\ROOT\0'; 'HTREE\ROOT\0' = $null }
        Mock Get-OSDCloudPreinstallDiskInventory { & $script:realInventory -IgnoreSavedUsb:$IgnoreSavedUsb }
        Mock Get-ItemProperty { [pscustomobject]@{ PEBootType = 'Ramdisk:OpticalDrive' } }
        Mock Get-CimInstance {
            switch ($ClassName) {
                'Win32_DiskDrive' { $script:hyperVDisk }
                'Win32_PnPEntity' {
                    [pscustomobject]@{ DeviceID = 'SCSI\DISK\0' }
                    [pscustomobject]@{ DeviceID = 'VMBUS\CONTROLLER\0' }
                    [pscustomobject]@{ DeviceID = 'HTREE\ROOT\0' }
                }
            }
        }
        Mock Invoke-CimMethod {
            [pscustomobject]@{ ReturnValue = 0; deviceProperties = @([pscustomobject]@{ Data = $script:hyperVParents[$InputObject.DeviceID] }) }
        }
        Mock Get-OSDCloudPreinstallDiskAttributes { [pscustomobject]@{ Attributes = 0; BusType = 1 } }

        $choices = @(Get-OSDCloudTargetDiskCandidates -Task $script:task)
        $choices.Count | Should -Be 1
        $choices[0].Number | Should -Be 0
        (Confirm-OSDCloudTargetDiskSelection -Selection $choices[0] -Task $script:task).Number | Should -Be 0
        $script:hyperVParents['VMBUS\CONTROLLER\0'] = 'MISSING\DEVICE'
        { Confirm-OSDCloudTargetDiskSelection -Selection $choices[0] -Task $script:task } | Should -Throw '*no longer eligible*'
    }

    Context 'in full Windows' {
        BeforeEach {
            $env:SystemDrive = 'C:'
            $global:OSDCoreDevice.LocalDisk += [pscustomobject]@{ Number = 1; DiskNumber = 1; Size = 200GB; FriendlyName = 'Second SSD' }
            foreach ($disk in $global:OSDCoreDevice.DiskDrives) {
                $disk | Add-Member DeviceID "\\.\PHYSICALDRIVE$($disk.Index)"
            }
            $script:currentDisks = @($global:OSDCoreDevice.DiskDrives | ForEach-Object { $_.PSObject.Copy() })
            Mock Get-CimInstance { $script:currentDisks }
        }

        It 'offers initialized local disks without WinPE inventory or layout restrictions' {
            $global:OSDCloudDeploy.DiskSizeOS = 300GB
            $global:OSDCoreDevice.LocalDisk[0].Size = 100GB + 2MB
            $choices = @(Get-OSDCloudTargetDiskCandidates -Task $script:task)
            @($choices.Number) | Should -Be @(0, 1)
            $choices[0].Disk | Should -Be $global:OSDCoreDevice.LocalDisk[0]
            $choices[0].DisplayName | Should -Match 'Disk 0.*First SSD'
            Should -Invoke Get-OSDCloudPreinstallDiskInventory -Times 0 -Exactly
            Should -Invoke Get-CimInstance -Times 1 -Exactly -ParameterFilter { $ClassName -eq 'Win32_DiskDrive' }
        }

        It 'excludes changed, missing, or ambiguous disk identities' {
            $script:currentDisks[0].SerialNumber = 'changed'
            $script:currentDisks += $script:currentDisks[1]
            @(Get-OSDCloudTargetDiskCandidates -Task $script:task).Count | Should -Be 0
        }

        It 'revalidates the selected disk against current Windows inventory' {
            $selection = @(Get-OSDCloudTargetDiskCandidates -Task $script:task)[0]
            $script:currentDisks[0].PNPDeviceID = 'PCI\OTHER'
            { Confirm-OSDCloudTargetDiskSelection -Selection $selection -Task $script:task } | Should -Throw '*no longer eligible*'
        }

        It 'reports Windows disk inventory failures' {
            Mock Get-CimInstance { throw 'Synthetic disk inventory failure' }
            { Get-OSDCloudTargetDiskCandidates -Task $script:task } | Should -Throw '*Synthetic disk inventory failure*'
        }

        It 'rejects ambiguous standard disk steps' {
            $script:task.steps[0] | Add-Member scriptblock 'Write-Output "unexpected"'
            { Get-OSDCloudTargetDiskCandidates -Task $script:task } | Should -Throw '*script block*'
        }
    }
}

Describe 'Target disk picker workflow resolution' {
    BeforeEach {
        $root = Join-Path $TestDrive 'workflow'
        New-Item -ItemType Directory -Force -Path "$root\default\ux", "$root\recast\ui", "$root\custom\ui", "$root\fallback" | Out-Null
        Set-Content -Path "$root\default\ux\MainWindow.ps1", "$root\recast\ui\MainWindow.ps1", "$root\custom\ui\MainWindow.ps1" -Value '# test'
    }
    It 'recognizes the default, recast, and fallback UI but not a custom override' {
        Test-OSDCloudTargetDiskPickerWorkflow -WorkflowName 'default' -WorkflowsRootPath $root | Should -BeTrue
        Test-OSDCloudTargetDiskPickerWorkflow -WorkflowName 'recast' -WorkflowsRootPath $root | Should -BeTrue
        Test-OSDCloudTargetDiskPickerWorkflow -WorkflowName 'fallback' -WorkflowsRootPath $root | Should -BeTrue
        Test-OSDCloudTargetDiskPickerWorkflow -WorkflowName 'custom' -WorkflowsRootPath $root | Should -BeFalse
    }
}

Describe 'Startup disk report' {
    BeforeEach {
        $env:SystemDrive = 'C:'
        $script:lines = @()
        Mock Write-Host { $script:lines += [string]$Object }
        Mock Get-OSDCloudPreinstallDiskInventory { throw 'Unexpected WinPE inventory' }
        $global:OSDCoreDevice = [pscustomobject]@{
            LocalDisk = @(
                [pscustomobject]@{ Number = 0; FriendlyName = 'First SSD'; Size = 100GB }
                [pscustomobject]@{ Number = 1; FriendlyName = 'Second SSD'; Size = 200GB }
            )
            DiskDrives = @(
                [pscustomobject]@{ Index = 2; Model = 'USB stick'; Size = 64GB }
                [pscustomobject]@{ Index = 0; Model = 'First SSD'; Size = 100GB }
                [pscustomobject]@{ Index = 1; Model = 'Second SSD'; Size = 200GB }
            )
            DiskExclusion = @([pscustomobject]@{ Number = 2; Reason = 'Disk is a USB disk.' })
        }
    }

    It 'lists all disks in order with a reason for each disk that is not selected' {
        Write-OSDCloudStartupDiskReport -SelectedNumber 0
        $script:lines.Count | Should -Be 3
        $script:lines[0] | Should -BeLike '*Disk 0 `[First SSD`] 100 GB'
        $script:lines[1] | Should -BeLike '*Disk 1 `[Second SSD`] 200 GB - Not selected: Disk 0 is the first local disk.'
        $script:lines[2] | Should -BeLike '*Disk 2 `[USB stick`] 64 GB - Not selected: Disk is a USB disk.'
    }

    It 'explains an explicit disk number' {
        Write-OSDCloudStartupDiskReport -SelectedNumber 1 -RequestedNumber 1
        $script:lines[0] | Should -BeLike '*Not selected: Disk 1 was requested with -DiskNumber.'
        $script:lines[1] | Should -Not -BeLike '*Not selected*'
    }

    It 'uses picker reasons in WinPE and warns about an ineligible initial target' {
        $env:SystemDrive = 'X:'
        Mock Get-OSDCloudPreinstallDiskInventory {
            [pscustomobject]@{ Number = 0; Eligible = $false; Reason = 'Disk contains the WinPE boot source.' }
            [pscustomobject]@{ Number = 1; Eligible = $false; Reason = 'Disk is offline or read-only.' }
        }
        Write-OSDCloudStartupDiskReport -SelectedNumber 0 -WarningVariable warnings -WarningAction SilentlyContinue
        "$warnings" | Should -BeLike '*Disk 0*not eligible: Disk contains the WinPE boot source.'
        $script:lines[1] | Should -BeLike '*Not selected: Disk is offline or read-only.'
        $script:lines[2] | Should -BeLike '*Not selected: Disk is a USB disk.'
    }

    It 'reports an eligible inventory disk missing from local disks without a stale exclusion' {
        $env:SystemDrive = 'X:'
        $global:OSDCoreDevice.LocalDisk = @($global:OSDCoreDevice.LocalDisk[0])
        Mock Get-OSDCloudPreinstallDiskInventory {
            [pscustomobject]@{ Number = 1; Eligible = $true }
        }

        Write-OSDCloudStartupDiskReport -SelectedNumber 0
        $script:lines[1] | Should -BeLike '*Not selected: Disk 0 is the first local disk.'

        $script:lines = @()
        $global:OSDCoreDevice.DiskExclusion += [pscustomobject]@{ Number = 1; Reason = 'Stale exclusion.' }
        Write-OSDCloudStartupDiskReport -SelectedNumber 0 -RequestedNumber 0
        $script:lines[1] | Should -BeLike '*Not selected: Disk 0 was requested with -DiskNumber.'
    }

    It 'still lists disks when WinPE eligibility cannot be verified' {
        $env:SystemDrive = 'X:'
        Mock Get-OSDCloudPreinstallDiskInventory { throw 'source unavailable' }
        Write-OSDCloudStartupDiskReport -SelectedNumber 0 -WarningVariable warnings -WarningAction SilentlyContinue
        "$warnings" | Should -BeLike '*source unavailable*'
        $script:lines.Count | Should -Be 3
    }
}
