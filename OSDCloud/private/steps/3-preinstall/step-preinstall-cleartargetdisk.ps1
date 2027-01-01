function step-preinstall-cleartargetdisk {
    [CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'High')]
    param (
        [System.Nullable[System.Int32]]
        $DiskNumber = $global:OSDCloudWorkflowInvoke.DeploymentDiskNumber
    )
    $Error.Clear()
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Force: $($global:OSDCloudWorkflowInvoke.Force)"
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DiskNumber: $DiskNumber"

    if ($global:OSDCloudWorkflowInvoke.Force -eq $true) {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Force is enabled; disk-clearing confirmation will be disabled."
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] -Force: Disk clearing will not prompt for confirmation"
        if (-not $PSBoundParameters.ContainsKey('Confirm')) {
            $ConfirmPreference = 'None'
        }
    }

    $global:OSDCloudWorkflowInvoke.PreinstallClearedDisk = $null
    if ($env:SystemDrive -ne 'X:') {
        Write-Warning "[$($MyInvocation.MyCommand.Name)] Disk clearing is only supported in WinPE; no disks were cleared."
        return
    }

    $inventory = @(Get-OSDCloudPreinstallDiskInventory)
    foreach ($item in $inventory) {
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Disk $($item.Number): Model=$($item.FriendlyName); Bus=$($item.BusType); Size=$($item.Size); Eligible=$($item.Eligible); Partitions=$(@($item.Partitions).Count); Reason=$($item.Reason)"
    }
    $LocalDisks = @($inventory | Where-Object { $_.Eligible } | Sort-Object -Property Number)

    if ($null -ne $DiskNumber) {
        $matches = @($inventory | Where-Object { $_.Number -eq $DiskNumber })
        if ($matches.Count -ne 1 -or -not $matches[0].Eligible) {
            $reason = if ($matches.Count -eq 1) { $matches[0].Reason } else { 'Disk identity is missing or ambiguous.' }
            throw "Disk $DiskNumber is not an eligible non-boot local disk: $reason No disk was cleared."
        }
        $TargetDisks = $matches
    }
    elseif ($LocalDisks.Count -eq 1) {
        $TargetDisks = @($LocalDisks)
    }
    elseif ($LocalDisks.Count -gt 1) {
        throw 'Multiple eligible local disks were detected. Specify DiskNumber; no disks were cleared.'
    }
    else {
        throw 'No eligible non-boot local disks were detected; no disks were cleared.'
    }

    foreach ($Disk in $TargetDisks) {
        if (@($inventory | Where-Object { $_.Number -eq $Disk.Number }).Count -ne 1) {
            throw "Disk $($Disk.Number) has an ambiguous identity; no disk was cleared."
        }
        $originalDisks = @($global:OSDCoreDevice.DiskDrives | Where-Object { $_.Index -eq $Disk.Number })
        if ($originalDisks.Count -ne 1 -or $originalDisks[0].PNPDeviceID -ne $Disk.PNPDeviceID -or
            [string]$originalDisks[0].SerialNumber -ne $Disk.SerialNumber -or
            [uint64]$originalDisks[0].Size -ne $Disk.Size) {
            throw "Disk $($Disk.Number) no longer matches the startup disk inventory; no disk was cleared."
        }
        $TargetDescription = "Disk $($Disk.Number) $($Disk.BusType) $([int]($Disk.Size / 1000000000))GB $($Disk.FriendlyName)"
        $deploymentCmdlet = $PSCmdlet
        $clearConfirmed = Invoke-OSDCloudTimedOperation -Name stepClearDisk -Action {
            $deploymentCmdlet.ShouldProcess($TargetDescription, 'Clean disk with DiskPart')
        }
        if ($clearConfirmed) {
            $current = @(Get-OSDCloudPreinstallDiskInventory | Where-Object { $_.Number -eq $Disk.Number })
            if ($current.Count -ne 1 -or -not $current[0].Eligible -or
                $current[0].PNPDeviceID -ne $Disk.PNPDeviceID -or
                $current[0].SerialNumber -ne $Disk.SerialNumber -or $current[0].Size -ne $Disk.Size) {
                throw "Disk $($Disk.Number) changed or became ineligible before clearing; no disk was cleared."
            }
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Cleaning Disk $($Disk.Number) with DiskPart."
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Cleaning disk $($Disk.Number): PNPDeviceID=$($Disk.PNPDeviceID); SerialNumber=$($Disk.SerialNumber); Size=$($Disk.Size)"
            Invoke-OSDCloudPreinstallDiskPart -Commands @("select disk $($Disk.Number)", 'clean', 'exit')
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DiskPart clean returned without a native error; the partition step will verify that disk $($Disk.Number) is empty."
            $global:OSDCloudWorkflowInvoke.PreinstallClearedDisk = [pscustomobject]@{
                Number       = $Disk.Number
                PNPDeviceID  = $Disk.PNPDeviceID
                SerialNumber = $Disk.SerialNumber
                Size         = $Disk.Size
                ClearedAt    = [datetime]::UtcNow
            }
        }
    }
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
