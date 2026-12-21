function Test-OSDCloudTargetDiskPickerWorkflow {
    [CmdletBinding()]
    param (
        [string]$WorkflowName,
        [string]$WorkflowsRootPath
    )

    $defaultFolder = if (Test-Path (Join-Path $WorkflowsRootPath 'default\ui') -PathType Container) { 'ui' } else { 'ux' }
    $workflowFolder = if (Test-Path (Join-Path $WorkflowsRootPath "$WorkflowName\ui") -PathType Container) { 'ui' } else { 'ux' }
    $defaultPath = Join-Path $WorkflowsRootPath "default\$defaultFolder\MainWindow.ps1"
    $workflowPath = Join-Path $WorkflowsRootPath "$WorkflowName\$workflowFolder\MainWindow.ps1"
    $selectedPath = if (Test-Path $workflowPath -PathType Leaf) { $workflowPath } elseif (Test-Path $defaultPath -PathType Leaf) { $defaultPath } else { return $false }
    $selectedPath = [System.IO.Path]::GetFullPath($selectedPath)
    return $selectedPath -in @(
        [System.IO.Path]::GetFullPath((Join-Path $WorkflowsRootPath 'default\ux\MainWindow.ps1'))
        [System.IO.Path]::GetFullPath((Join-Path $WorkflowsRootPath 'recast\ui\MainWindow.ps1'))
    )
}

function Test-OSDCloudTargetDiskTask {
    [CmdletBinding()]
    param ($Task)

    foreach ($step in @($Task.steps | Where-Object { $_.skip -ne $true -and $_.disable -ne $true })) {
        if ($step.command -match '^\s*step-preinstall-(clear|partition)targetdisk\s+' -or
            (($step.command -in @('step-preinstall-cleartargetdisk', 'step-preinstall-partitiontargetdisk')) -and
                ($step.scriptblock -or @($step.args | Where-Object { $_ -is [string] -and -not [string]::IsNullOrWhiteSpace($_) }).Count -gt 0))) {
            throw "Task step '$($step.name)' uses disk arguments or a script block that cannot be safely reconciled with the selected target disk."
        }
    }
}

function Test-OSDCloudTargetDiskLayout {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]$Disk,
        $Task
    )

    $steps = @($Task.steps | Where-Object {
        $_.command -in @('step-preinstall-cleartargetdisk', 'step-preinstall-partitiontargetdisk') -and
        $_.skip -ne $true -and $_.disable -ne $true
    })
    $partitionSteps = @($steps | Where-Object { $_.command -eq 'step-preinstall-partitiontargetdisk' })
    if ($partitionSteps.Count -gt 0) { $steps = $partitionSteps }
    if ($steps.Count -eq 0) {
        $parameters = Get-OSDCloudDiskParameters -Settings $global:OSDCloudDeploy -RecoveryPartitionSkip $true
        Test-OSDCloudDiskLayout -DiskSize $Disk.Size @parameters
        return
    }

    foreach ($step in $steps) {
        $resolve = @{
            Settings = $global:OSDCloudDeploy
            RecoveryPartitionForce = [bool]$global:OSDCloudWorkflowSettingsUser.RecoveryPartition.Force
            RecoveryPartitionSkip = [bool]$global:OSDCloudWorkflowSettingsUser.RecoveryPartition.Skip
        }
        if ($step.command -eq 'step-preinstall-partitiontargetdisk' -and $step.parameters) {
            foreach ($name in 'RecoveryPartitionForce', 'RecoveryPartitionSkip') {
                if ($step.parameters.PSObject.Properties[$name]) { $resolve[$name] = $step.parameters.$name }
            }
        }
        $parameters = Get-OSDCloudDiskParameters @resolve
        Test-OSDCloudDiskLayout -DiskSize $Disk.Size @parameters
    }
}

function Get-OSDCloudTargetDiskCandidates {
    [CmdletBinding()]
    param ($Task)

    Test-OSDCloudTargetDiskTask -Task $Task
    if ($env:SystemDrive -ne 'X:') {
        $currentDisks = @(Get-CimInstance -ClassName Win32_DiskDrive -ErrorAction Stop)
        $localDisks = @($global:OSDCoreDevice.LocalDisk)
        foreach ($local in $localDisks) {
            $numberValue = if ($local.PSObject.Properties['Number']) { $local.Number } else { $local.DiskNumber }
            $number = 0
            if (-not [int]::TryParse([string]$numberValue, [ref]$number) -or $number -lt 0) { continue }
            $localMatches = @($localDisks | Where-Object { $_.Number -eq $number -or $_.DiskNumber -eq $number })
            $startup = @($global:OSDCoreDevice.DiskDrives | Where-Object { $_.Index -eq $number })
            $current = @($currentDisks | Where-Object { $_.Index -eq $number })
            if ($localMatches.Count -ne 1 -or $startup.Count -ne 1 -or $current.Count -ne 1 -or
                [string]$startup[0].DeviceID -ne "\\.\PHYSICALDRIVE$number" -or
                [string]$startup[0].DeviceID -ne [string]$current[0].DeviceID -or
                [string]$startup[0].PNPDeviceID -ne [string]$current[0].PNPDeviceID -or
                [string]$startup[0].SerialNumber -ne [string]$current[0].SerialNumber -or
                [uint64]$startup[0].Size -eq 0 -or [uint64]$startup[0].Size -ne [uint64]$current[0].Size) { continue }

            [pscustomobject]@{
                Number = $number
                PNPDeviceID = [string]$startup[0].PNPDeviceID
                SerialNumber = [string]$startup[0].SerialNumber
                Size = [uint64]$startup[0].Size
                DisplayName = "Disk $number - $($local.FriendlyName) - $([math]::Round($local.Size / 1GB, 2)) GB"
                Disk = $local
            }
        }
        return
    }
    $inventory = @(Get-OSDCloudPreinstallDiskInventory -IgnoreSavedUsb)
    foreach ($disk in @($inventory | Where-Object { $_.Eligible } | Sort-Object Number)) {
        if (@($inventory | Where-Object { $_.Number -eq $disk.Number }).Count -ne 1) { continue }
        $startup = @($global:OSDCoreDevice.DiskDrives | Where-Object { $_.Index -eq $disk.Number })
        if ($startup.Count -ne 1 -or [string]::IsNullOrWhiteSpace($disk.PNPDeviceID) -or
            [string]$startup[0].PNPDeviceID -ne [string]$disk.PNPDeviceID -or
            [string]$startup[0].SerialNumber -ne [string]$disk.SerialNumber -or
            [uint64]$startup[0].Size -ne [uint64]$disk.Size) { continue }
        try {
            Test-OSDCloudTargetDiskLayout -Disk $disk -Task $Task
        }
        catch {
            if ($_.Exception.Message -like '*target disk capacity*') { continue }
            throw
        }
        $local = @($global:OSDCoreDevice.LocalDisk | Where-Object {
            ($_.Number -eq $disk.Number -or $_.DiskNumber -eq $disk.Number) -and [uint64]$_.Size -eq $disk.Size
        })
        if ($local.Count -gt 1) { continue }
        $deploymentDisk = if ($local.Count -eq 1) { $local[0] } else {
            [pscustomobject]@{
                Number = $disk.Number; DiskNumber = $disk.Number; FriendlyName = $disk.FriendlyName
                Size = $disk.Size; DeviceID = $disk.DeviceID; PNPDeviceID = $disk.PNPDeviceID
            }
        }
        [pscustomobject]@{
            Number = $disk.Number
            PNPDeviceID = $disk.PNPDeviceID
            SerialNumber = $disk.SerialNumber
            Size = $disk.Size
            DisplayName = "Disk $($disk.Number) - $($disk.FriendlyName) - $([math]::Round($disk.Size / 1GB, 2)) GB"
            Disk = $deploymentDisk
        }
    }
}

function Confirm-OSDCloudTargetDiskSelection {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]$Selection,
        $Task
    )

    $current = @(Get-OSDCloudTargetDiskCandidates -Task $Task | Where-Object {
        $_.Number -eq $Selection.Number -and $_.PNPDeviceID -eq $Selection.PNPDeviceID -and
        $_.SerialNumber -eq $Selection.SerialNumber -and $_.Size -eq $Selection.Size
    })
    if ($current.Count -ne 1) {
        throw 'The selected target disk is no longer eligible or its identity changed. Select an eligible disk again.'
    }
    return $current[0]
}
