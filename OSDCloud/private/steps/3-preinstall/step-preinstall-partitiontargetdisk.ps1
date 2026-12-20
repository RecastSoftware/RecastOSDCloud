function step-preinstall-partitiontargetdisk {
    [CmdletBinding()]
    param (
        [System.Boolean]
        $RecoveryPartitionForce = $global:OSDCloudWorkflowInvoke.RecoveryPartition.Force,

        [System.Boolean]
        $RecoveryPartitionSkip = $global:OSDCloudWorkflowInvoke.RecoveryPartition.Skip,

        [System.Nullable[System.Int32]]
        $DiskNumber = $global:OSDCloudWorkflowInvoke.DeploymentDiskNumber
    )
    #=================================================
    $Error.Clear()
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DiskNumber: $DiskNumber"
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] RecoveryPartitionForce: $RecoveryPartitionForce; RecoveryPartitionSkip: $RecoveryPartitionSkip; IsVM: $IsVM"

    if ($env:SystemDrive -ne 'X:') {
        throw 'Disk partitioning is only supported in WinPE.'
    }
    $clearedDisk = $global:OSDCloudWorkflowInvoke.PreinstallClearedDisk
    if ($null -eq $clearedDisk -or $null -eq $DiskNumber -or $clearedDisk.Number -ne $DiskNumber) {
        throw 'The target disk was not successfully cleared and confirmed in this workflow; partitioning is stopped.'
    }
    $remainingWait = 15 - ([datetime]::UtcNow - $clearedDisk.ClearedAt).TotalSeconds
    if ($remainingWait -gt 0) {
        Start-Sleep -Seconds ([int][math]::Ceiling($remainingWait))
    }
    $matches = @(Get-OSDCloudPreinstallDiskInventory | Where-Object { $_.Number -eq $DiskNumber })
    if ($matches.Count -ne 1 -or -not $matches[0].Eligible -or
        $matches[0].PNPDeviceID -ne $clearedDisk.PNPDeviceID -or
        $matches[0].SerialNumber -ne $clearedDisk.SerialNumber -or
        $matches[0].Size -ne $clearedDisk.Size -or @($matches[0].Partitions).Count -ne 0) {
        throw "Disk $DiskNumber changed, became ineligible, or is not empty; partitioning is stopped."
    }

    $diskParameters = Get-OSDCloudDiskParameters -Settings $global:OSDCloudWorkflowInvoke `
        -RecoveryPartitionForce $RecoveryPartitionForce -RecoveryPartitionSkip $RecoveryPartitionSkip
    $systemMB = [uint64][math]::Ceiling([decimal]$diskParameters.SizeSystemGpt / 1MB)
    $recoveryMB = [uint64][math]::Ceiling([decimal]$diskParameters.SizeRecovery / 1MB)
    $layout = $diskParameters.Clone()
    $layout.SizeSystemGpt = $systemMB * 1MB
    $layout.SizeRecovery = $recoveryMB * 1MB
    if ($diskParameters.ContainsKey('SizeWindows')) {
        $windowsMB = [uint64][math]::Ceiling([decimal]$diskParameters.SizeWindows / 1MB)
        $layout.SizeWindows = $windowsMB * 1MB
    }
    Test-OSDCloudDiskLayout -DiskSize $matches[0].Size @layout
    $reservedLetters = if ($diskParameters.NoRecoveryPartition) { @('C:', 'S:') } else { @('C:', 'S:', 'R:') }
    $occupied = @(Get-CimInstance -ClassName Win32_LogicalDisk -ErrorAction Stop |
        Where-Object { $_.DeviceID -in $reservedLetters } |
        Select-Object -ExpandProperty DeviceID)
    if ($occupied.Count -gt 0) {
        throw "Required deployment drive letters are already in use: $($occupied -join ', '). Release them before partitioning."
    }

    $commands = @(
        "select disk $DiskNumber"
        'convert gpt'
        "create partition efi size=$systemMB"
        'format quick fs=fat32 label="System"'
        'assign letter=S'
        'create partition msr size=16'
    )
    if ($diskParameters.ContainsKey('SizeWindows')) {
        $commands += "create partition primary size=$windowsMB"
    }
    else {
        $commands += 'create partition primary'
    }
    $commands += @(
        "format quick fs=ntfs label=`"$($diskParameters.LabelWindows)`""
        'assign letter=C'
    )
    if (-not $diskParameters.NoRecoveryPartition) {
        if ($diskParameters.ContainsKey('SizeWindows')) {
            $commands += "create partition primary size=$recoveryMB"
        }
        else {
            $commands += @("shrink desired=$recoveryMB minimum=$recoveryMB", 'create partition primary')
        }
        $commands += @(
            "format quick fs=ntfs label=`"$($diskParameters.LabelRecovery)`""
            'assign letter=R'
            'set id=de94bba4-06d1-4d40-a16a-bfd50179d6ac'
            'gpt attributes=0x8000000000000001'
        )
    }
    $commands += 'exit'
    $global:OSDCloudWorkflowInvoke.PreinstallClearedDisk = $null
    Invoke-OSDCloudPreinstallDiskPart -Commands $commands
    Start-Sleep -Seconds 5
    if (-not (Get-PSDrive -Name 'C' -ErrorAction SilentlyContinue)) {
        throw 'DiskPart completed, but the Windows partition is not available as C:.'
    }
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] PSDrive C is available after partitioning."
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
