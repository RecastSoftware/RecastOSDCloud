BeforeAll {
    . "$PSScriptRoot\step-preinstall-partitiontargetdisk.ps1"
    . "$PSScriptRoot\..\..\disk\OSDCloudPreinstallDisk.ps1"
    . "$PSScriptRoot\..\..\disk\Get-OSDCloudDiskParameters.ps1"
    . "$PSScriptRoot\..\..\disk\Test-OSDCloudDiskLayout.ps1"
    function Get-CimAssociatedInstance { [CmdletBinding()] param ($InputObject, $Association, $ResultClassName) }
    $originalInvoke = $global:OSDCloudWorkflowInvoke
    $originalSourceReassignment = $global:OSDCloudPreinstallBootSourceReassignment
    $originalDevice = $global:OSDCoreDevice
    $originalIsVM = Get-Variable IsVM -Scope Global -ErrorAction SilentlyContinue
    $originalSystemDrive = $env:SystemDrive
    $originalTemp = $env:TEMP
}

AfterAll {
    $global:OSDCloudWorkflowInvoke = $originalInvoke
    $global:OSDCloudPreinstallBootSourceReassignment = $originalSourceReassignment
    $global:OSDCoreDevice = $originalDevice
    $env:SystemDrive = $originalSystemDrive
    $env:TEMP = $originalTemp
    if ($originalIsVM) { $global:IsVM = $originalIsVM.Value }
    else { Remove-Variable IsVM -Scope Global -ErrorAction SilentlyContinue }
}

Describe 'Storage-free partition step' {
    BeforeEach {
        $env:SystemDrive = 'X:'
        $env:TEMP = $TestDrive
        $global:OSDCloudPreinstallBootSourceReassignment = $null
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
        $script:logicalDisks = @()
        $script:volumeIds = @{}
        Mock Get-CimInstance { $script:logicalDisks }
        Mock Invoke-OSDCloudPreinstallMountVol {
            $letter = $Arguments[0].TrimEnd('\')
            if ($Arguments[1] -eq '/L') { $script:volumeIds[$letter] }
            elseif ($Arguments[1] -eq '/D') {
                $script:logicalDisks = @($script:logicalDisks | Where-Object { $_.DeviceID -ne $letter })
                $script:volumeIds.Remove($letter)
            }
            else {
                $script:volumeIds[$letter] = $Arguments[1]
                $script:logicalDisks += [pscustomobject]@{ DeviceID = $letter }
            }
        }
        Mock Get-CimAssociatedInstance {}
        Mock Get-ItemProperty { [pscustomobject]@{ PEBootRamdiskSourceDrive = 'E:' } }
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

    It 'reports and saves the owner and reassignment of a conflicting drive' {
        $script:logicalDisks = @(
            [pscustomobject]@{ DeviceID = 'S:'; DriveType = 3; VolumeName = 'Existing'; FileSystem = 'FAT32' }
        )
        $script:volumeIds['S:'] = '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\'
        Mock Get-CimAssociatedInstance {
            [pscustomobject]@{ DeviceID = 'Disk #1, Partition #0'; DiskIndex = 1; Index = 0; Size = 500MB; Type = 'EFI' }
        }
        step-preinstall-partitiontargetdisk
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 1 -Exactly
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter {
            $Object -like '*Drive-letter conflict S:*Owner=Disk 1, partition 0*'
        }
        $path = Get-ChildItem -LiteralPath (Join-Path $TestDrive 'osdcloud-logs') -Filter 'disk-conflict-*.json' |
            Sort-Object LastWriteTime -Descending | Select-Object -First 1
        $snapshot = Get-Content -LiteralPath $path.FullName -Raw | ConvertFrom-Json
        $snapshot.DiskNumber | Should -Be 0
        $snapshot.Conflicts[0].Partitions[0].DiskIndex | Should -Be 1
        $snapshot.Conflicts[0].VolumeName | Should -Be 'Existing'
        $snapshot.Reassignments[0].DriveLetter | Should -Be 'H:'
        $snapshot.Reassignments[0].Released | Should -BeTrue
        $script:volumeIds['H:'] | Should -Be '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\'
        $script:volumeIds.ContainsKey('S:') | Should -BeFalse
    }

    It 'retains a verified boot-source reassignment independently of the workflow' {
        $script:logicalDisks = @([pscustomobject]@{ DeviceID = 'C:' })
        $script:volumeIds['C:'] = '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\'
        Mock Get-ItemProperty { [pscustomobject]@{ PEBootRamdiskSourceDrive = 'C:' } }
        step-preinstall-partitiontargetdisk
        $global:OSDCloudWorkflowInvoke = [ordered]@{}
        $global:OSDCloudPreinstallBootSourceReassignment.OriginalDriveLetter | Should -Be 'C:'
        $global:OSDCloudPreinstallBootSourceReassignment.DriveLetter | Should -Be 'H:'
        $global:OSDCloudPreinstallBootSourceReassignment.VolumeId | Should -Be $script:volumeIds['H:']
    }

    It 'does not replace the source identity when its original letter is reused' {
        $originalMove = [pscustomobject]@{
            OriginalDriveLetter = 'C:'; DriveLetter = 'I:'
            VolumeId = '\\?\Volume{fedcba98-7654-3210-fedc-ba9876543210}\'; Released = $true
        }
        $global:OSDCloudPreinstallBootSourceReassignment = $originalMove
        $script:logicalDisks = @([pscustomobject]@{ DeviceID = 'C:' })
        $script:volumeIds['C:'] = '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\'
        Mock Get-ItemProperty { [pscustomobject]@{ PEBootRamdiskSourceDrive = 'C:' } }
        step-preinstall-partitiontargetdisk
        $global:OSDCloudPreinstallBootSourceReassignment | Should -Be $originalMove
    }

    It 'does not move any letters when the boot source becomes unidentified' {
        $script:logicalDisks = @([pscustomobject]@{ DeviceID = 'C:' })
        $script:volumeIds['C:'] = '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\'
        Mock Get-ItemProperty { [pscustomobject]@{ PEBootType = 'Ramdisk:SourceUnidentified' } }
        { step-preinstall-partitiontargetdisk } | Should -Throw '*Cannot identify the WinPE boot source drive*'
        Should -Invoke Invoke-OSDCloudPreinstallMountVol -Times 0 -Exactly -ParameterFilter { $Arguments[1] -eq '/D' }
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 0 -Exactly
    }

    It 'preserves the conflict error when its owner cannot be queried' {
        Mock Get-CimInstance { [pscustomobject]@{ DeviceID = 'C:'; DriveType = 5 } }
        Mock Get-CimAssociatedInstance { throw 'Synthetic association failure' }
        Mock Write-Warning {}
        { step-preinstall-partitiontargetdisk } | Should -Throw '*stable volume identity for C:*'
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*Synthetic association failure*' }
        Should -Invoke Write-Host -Times 1 -Exactly -ParameterFilter { $Object -like '*Drive-letter conflict C:*Owner=Unknown*' }
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 0 -Exactly
    }

    It 'moves C S and R to distinct free letters without touching other volumes' {
        $script:logicalDisks = @('C:', 'S:', 'R:', 'H:', 'X:') | ForEach-Object { [pscustomobject]@{ DeviceID = $_ } }
        foreach ($letter in @('C:', 'S:', 'R:')) { $script:volumeIds[$letter] = "\\?\Volume{$([guid]::NewGuid())}\" }
        $originalIds = $script:volumeIds.Clone()
        Mock Get-PSDrive { [pscustomobject]@{ Name = 'I' }; [pscustomobject]@{ Name = 'C' } }
        step-preinstall-partitiontargetdisk
        $moves = $global:OSDCloudWorkflowInvoke.PreinstallDriveLetterReassignments
        @($moves.DriveLetter) | Should -Be @('J:', 'K:', 'L:')
        foreach ($move in $moves) {
            $move.Released | Should -BeTrue
            $script:volumeIds[$move.DriveLetter] | Should -Be $originalIds[$move.OriginalDriveLetter]
        }
        Should -Invoke Invoke-OSDCloudPreinstallMountVol -Times 3 -Exactly -ParameterFilter { $Arguments[1] -eq '/D' }
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 1 -Exactly
    }

    It 'also frees R when recovery is skipped' {
        $script:logicalDisks = @([pscustomobject]@{ DeviceID = 'R:' })
        $script:volumeIds['R:'] = '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\'
        step-preinstall-partitiontargetdisk -RecoveryPartitionSkip $true
        Should -Invoke Invoke-OSDCloudPreinstallMountVol -Times 1 -Exactly -ParameterFilter { $Arguments[0] -eq 'R:\' -and $Arguments[1] -eq '/D' }
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 1 -Exactly
    }

    It 'stops without changing mounts when there are insufficient free letters' {
        $script:logicalDisks = @([pscustomobject]@{ DeviceID = 'C:' })
        Mock Get-PSDrive { 72..90 | ForEach-Object { [pscustomobject]@{ Name = [string][char]$_ } } }
        { step-preinstall-partitiontargetdisk } | Should -Throw '*Not enough unused drive letters*'
        Should -Invoke Invoke-OSDCloudPreinstallMountVol -Times 0 -Exactly
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 0 -Exactly
    }

    It 'does not release the original letter when the replacement cannot be verified' {
        $script:logicalDisks = @([pscustomobject]@{ DeviceID = 'C:' })
        $script:volumeIds['C:'] = '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\'
        Mock Invoke-OSDCloudPreinstallMountVol {} -ParameterFilter { $Arguments[0] -eq 'H:\' -and $Arguments[1] -eq '/L' }
        { step-preinstall-partitiontargetdisk } | Should -Throw '*Could not verify the replacement mount*'
        Should -Invoke Invoke-OSDCloudPreinstallMountVol -Times 0 -Exactly -ParameterFilter { $Arguments[1] -eq '/D' }
        $global:OSDCloudWorkflowInvoke.PreinstallDriveLetterReassignments[0].Released | Should -BeFalse
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 0 -Exactly
    }

    It 'stops partitioning and retains the replacement mount when release fails' {
        $script:logicalDisks = @([pscustomobject]@{ DeviceID = 'C:' })
        $script:volumeIds['C:'] = '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\'
        Mock Invoke-OSDCloudPreinstallMountVol { throw 'Synthetic release failure' } -ParameterFilter { $Arguments[1] -eq '/D' }
        { step-preinstall-partitiontargetdisk } | Should -Throw '*Synthetic release failure*'
        $script:volumeIds['H:'] | Should -Be $script:volumeIds['C:']
        $global:OSDCloudWorkflowInvoke.PreinstallDriveLetterReassignments[0].Released | Should -BeFalse
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 0 -Exactly
    }

    It 'does not partition if a reserved letter remains occupied after reassignment' {
        $script:logicalDisks = @([pscustomobject]@{ DeviceID = 'C:' })
        $script:volumeIds['C:'] = '\\?\Volume{01234567-89ab-cdef-0123-456789abcdef}\'
        Mock Invoke-OSDCloudPreinstallMountVol {} -ParameterFilter { $Arguments[1] -eq '/D' }
        { step-preinstall-partitiontargetdisk } | Should -Throw '*remain occupied after reassignment*C:*'
        Should -Invoke Invoke-OSDCloudPreinstallDiskPart -Times 0 -Exactly
    }
}
