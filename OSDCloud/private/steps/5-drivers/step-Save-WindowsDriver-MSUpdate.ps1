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
            Write-OSDCloudStatus -Status INFO -Message 'Microsoft Update drivers skipped: Windows PowerShell 5.1 is required'
            return
        }
        if (($IsVM -eq $true) -and ($global:OSDCoreDevice.OSDManufacturer -match 'Microsoft')) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Microsoft Hyper-V virtual machine detected."
            Write-OSDCloudStatus -Status INFO -Message 'Microsoft Update drivers skipped on a Hyper-V virtual machine'
            return
        }
        if ($DriverPackName -eq 'None') {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPackName is None."
            Write-OSDCloudStatus -Status INFO -Message 'Microsoft Update drivers skipped: driver pack is None'
            return
        }
        #=================================================
        # TODO: Resolve issue with Microsoft Update Catalog and re-enable this step
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Microsoft Update driver download branch is currently disabled by design."
        Write-OSDCloudStatus -Status INFO -Message 'Microsoft Update drivers skipped: temporarily disabled due to a catalog issue'
        return
        #=================================================
        $Url = 'https://catalog.update.microsoft.com/Home.aspx'
        $ProgressPhase = 'Checking Microsoft Update Catalog availability'
        Write-OSDCloudStatus -Status INFO -Message "Testing Microsoft Update Catalog: $Url" -LogOnly
        try {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Testing Microsoft Update Catalog with HEAD request: $Url"
            $WebRequest = Invoke-WebRequest -Uri $Url -UseBasicParsing -Method Head -ErrorAction Stop
            if ($WebRequest.StatusCode -ne 200) {
                Write-OSDCloudStatus -Status INFO -Message "Microsoft Update drivers skipped: catalog returned HTTP $($WebRequest.StatusCode)"
                return
            }
            Write-OSDCloudStatus -Status PASS -Message 'Microsoft Update Catalog is available'
        }
        catch {
            Write-OSDCloudStatus -Status INFO -Message "Microsoft Update drivers skipped: catalog is not reachable: $($_.Exception.Message)"
            return
        }
        #=================================================
        if ($DriverPackName -eq 'Microsoft Update Catalog') {
            $DestinationDirectory = 'C:\Windows\Temp\osdcloud-drivers-msupdate'
            $ProgressPhase = 'Searching Microsoft Update Catalog for all device classes'
            Write-OSDCloudStatus -Status INFO -Message 'Searching Microsoft Update for all device drivers'
            Write-OSDCloudStatus -Status INFO -Message 'Driver folder' -LogOnly -Detail $DestinationDirectory
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Calling Save-MicrosoftUpdateCatalogDriver for all device classes to $DestinationDirectory."
            Save-MicrosoftUpdateCatalogDriver -DestinationDirectory $DestinationDirectory -ErrorAction Stop
            Write-OSDCloudStatus -Status PASS -Message 'Microsoft Update driver search finished'
            return
        }

        Write-OSDCloudStatus -Status INFO -Message 'Searching Microsoft Update for disk, network, and SCSI drivers'
        $DriverClasses = @(
            [pscustomobject]@{ Name = 'DiskDrive'; Path = 'C:\Windows\Temp\osdcloud-drivers-disk' }
            [pscustomobject]@{ Name = 'Net'; Path = 'C:\Windows\Temp\osdcloud-drivers-net' }
            [pscustomobject]@{ Name = 'SCSIAdapter'; Path = 'C:\Windows\Temp\osdcloud-drivers-scsi' }
        )
        foreach ($DriverClass in $DriverClasses) {
            $ProgressPhase = "Searching Microsoft Update Catalog for $($DriverClass.Name) drivers"
            Write-OSDCloudStatus -Status INFO -Message "Searching for $($DriverClass.Name) drivers" -Detail "$($DriverClass.Path)"
            Save-MicrosoftUpdateCatalogDriver -DestinationDirectory $DriverClass.Path -PNPClass $DriverClass.Name -ErrorAction Stop
        }
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-OSDCloudStatus -Status FAIL -Message "Microsoft Update drivers failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
