function step-preinstall-restoreusbdriveletter {
    [CmdletBinding()]
    param ()
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] USB partition count: $(@($global:OSDCloudWorkflowInvoke.USBPartitions).Count)"

    $volumes = @($global:OSDCloudWorkflowInvoke.USBPartitions | Where-Object { $_.Removed -eq $true })
    if ($volumes.Count -gt 0 -and $env:SystemDrive -ne 'X:') {
        throw 'Restoring USB drive letters is only supported in WinPE.'
    }
    foreach ($volume in $volumes) {
        if ($volume.VolumeId -notmatch '^\\\\\?\\Volume\{[0-9a-fA-F-]{36}\}\\$' -or
            $volume.DriveLetter -notmatch '^[A-Za-z]:$') {
            throw 'Cannot restore a USB drive letter because the saved volume identity is invalid.'
        }
        $usedLetters = @(Get-CimInstance -ClassName Win32_LogicalDisk -ErrorAction Stop | Select-Object -ExpandProperty DeviceID)
        $usedLetters += @(Get-PSDrive -PSProvider FileSystem | ForEach-Object { "$($_.Name):" })
        $letter = $volume.DriveLetter
        if ($letter -in $usedLetters -or $letter -eq $env:SystemDrive) {
            $letter = @(67..90 | ForEach-Object { "$([char]$_):" } |
                Where-Object { $_ -notin $usedLetters -and $_ -ne $env:SystemDrive } |
                Select-Object -First 1)[0]
        }
        if (-not $letter) {
            throw "No drive letter is available for USB volume $($volume.VolumeId)."
        }
        Write-Verbose "[$($MyInvocation.MyCommand.Name)] Restoring USB disk $($volume.DiskNumber) as $letter."
        $null = Invoke-OSDCloudPreinstallMountVol -Arguments @("$letter\", $volume.VolumeId)
        $volume.Removed = $false
        Write-OSDCloudStatus -Status PASS -Message "USB drive letter restored: $letter" -Detail "Original letter: $($volume.DriveLetter); $($volume.VolumeId)"
    }
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
