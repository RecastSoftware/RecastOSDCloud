function step-Save-WindowsDriver-MSUpdate {
    [CmdletBinding()]
    param ()
    #=================================================
    $Error.Clear()
    $ProgressPhase = 'Checking Microsoft Update driver prerequisites'

    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
        $Step = $global:OSDCloudCurrentStep
        $DriverPackName = $global:OSDCloudWorkflowInvoke.DriverPackName
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPackName: $DriverPackName; PowerShellVersion: $($PSVersionTable.PSVersion); IsVM: $IsVM; Manufacturer: $($global:OSDCoreDevice.OSDManufacturer)"

        if ($PSVersionTable.PSVersion.Major -ne 5) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] PowerShell 5.1 requirement was not met."
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping Microsoft Update drivers. Windows PowerShell 5.1 is required."
            return
        }
        if (($IsVM -eq $true) -and ($global:OSDCoreDevice.OSDManufacturer -match 'Microsoft')) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Microsoft Hyper-V virtual machine detected."
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping Microsoft Update drivers on a Hyper-V virtual machine"
            return
        }
        if ($DriverPackName -eq 'None') {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPackName is None."
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping Microsoft Update drivers. DriverPack is None."
            return
        }
        #=================================================
        # TODO: Resolve issue with Microsoft Update Catalog and re-enable this step
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Microsoft Update driver download branch is currently disabled by design."
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping Microsoft Update drivers. Temporarily disabled due to a catalog issue."
        return
        #=================================================
        $Url = 'https://catalog.update.microsoft.com/Home.aspx'
        $ProgressPhase = 'Checking Microsoft Update Catalog availability'
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Testing Microsoft Update Catalog:"
        Write-Host -ForegroundColor DarkGray "  $Url"
        try {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Testing Microsoft Update Catalog with HEAD request: $Url"
            $WebRequest = Invoke-WebRequest -Uri $Url -UseBasicParsing -Method Head -ErrorAction Stop
            if ($WebRequest.StatusCode -ne 200) {
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping Microsoft Update drivers. Catalog returned HTTP $($WebRequest.StatusCode)."
                return
            }
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Microsoft Update Catalog is available"
        }
        catch {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping Microsoft Update drivers. Catalog is not reachable: $($_.Exception.Message)"
            return
        }
        #=================================================
        if ($DriverPackName -eq 'Microsoft Update Catalog') {
            $DestinationDirectory = 'C:\Windows\Temp\osdcloud-drivers-msupdate'
            $ProgressPhase = 'Searching Microsoft Update Catalog for all device classes'
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Searching Microsoft Update for all device drivers"
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Saving to:"
            Write-Host -ForegroundColor DarkGray "  $DestinationDirectory"
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Calling Save-MicrosoftUpdateCatalogDriver for all device classes to $DestinationDirectory."
            Save-MicrosoftUpdateCatalogDriver -DestinationDirectory $DestinationDirectory -ErrorAction Stop
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Microsoft Update driver search complete"
            return
        }

        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Searching Microsoft Update for disk, network, and SCSI drivers"
        $DriverClasses = @(
            [pscustomobject]@{ Name = 'DiskDrive'; Path = 'C:\Windows\Temp\osdcloud-drivers-disk' }
            [pscustomobject]@{ Name = 'Net'; Path = 'C:\Windows\Temp\osdcloud-drivers-net' }
            [pscustomobject]@{ Name = 'SCSIAdapter'; Path = 'C:\Windows\Temp\osdcloud-drivers-scsi' }
        )
        foreach ($DriverClass in $DriverClasses) {
            $ProgressPhase = "Searching Microsoft Update Catalog for $($DriverClass.Name) drivers"
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Searching for $($DriverClass.Name) drivers. Saving to:"
            Write-Host -ForegroundColor DarkGray "  $($DriverClass.Path)"
            Save-MicrosoftUpdateCatalogDriver -DestinationDirectory $DriverClass.Path -PNPClass $DriverClass.Name -ErrorAction Stop
        }
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] Microsoft Update drivers failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
