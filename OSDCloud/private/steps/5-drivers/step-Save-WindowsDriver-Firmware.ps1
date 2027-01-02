function step-Save-WindowsDriver-Firmware {
    [CmdletBinding()]
    param ()
    #=================================================
    $Error.Clear()
    $ProgressPhase = 'Checking firmware update prerequisites'

    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"

        if ($global:OSDCloudWorkflowInvoke.SkipFirmwareUpdate -eq $true) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] SkipFirmwareUpdate is true."
            Write-OSDCloudStatus -Status INFO -Message 'Firmware updates skipped (-SkipFirmwareUpdate)'
            return
        }
        if ($PSVersionTable.PSVersion.Major -ne 5) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] PowerShell major version is $($PSVersionTable.PSVersion.Major)."
            Write-OSDCloudStatus -Status INFO -Message 'Firmware updates skipped: Windows PowerShell 5.1 is required'
            return
        }
        if ($IsVM -eq $true) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Virtual machine detected."
            Write-OSDCloudStatus -Status INFO -Message 'Firmware updates skipped on a virtual machine'
            return
        }
        if ($global:OSDCoreDevice.IsOnBattery -eq $true) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Device is on battery."
            Write-OSDCloudStatus -Status INFO -Message 'Firmware updates skipped on battery'
            return
        }
        #=================================================
        $Url = 'https://catalog.update.microsoft.com/Home.aspx'
        $ProgressPhase = 'Checking Microsoft Update Catalog availability'
        Write-OSDCloudStatus -Status INFO -Message "Testing Microsoft Update Catalog: $Url" -LogOnly
        try {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Testing Microsoft Update Catalog with HEAD request: $Url"
            $WebRequest = Invoke-WebRequest -Uri $Url -UseBasicParsing -Method Head -ErrorAction Stop
            if ($WebRequest.StatusCode -ne 200) {
                Write-OSDCloudStatus -Status INFO -Message "Firmware updates skipped: catalog returned HTTP $($WebRequest.StatusCode)"
                return
            }
            Write-OSDCloudStatus -Status PASS -Message 'Microsoft Update Catalog is available'
        }
        catch {
            Write-OSDCloudStatus -Status INFO -Message "Firmware updates skipped: catalog is not reachable: $($_.Exception.Message)"
            return
        }
        #=================================================
        $DestinationDirectory = 'C:\Windows\Temp\osdcloud-drivers-firmware'
        Write-OSDCloudStatus -Status INFO -Message 'Searching for a system firmware update' -Detail $DestinationDirectory
        Write-OSDCloudStatus -Status INFO -Message 'Some systems require firmware updates to be enabled in BIOS settings'

        $SystemFirmwareHardwareId = $global:OSDCoreDevice.SystemFirmwareHardwareId
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DestinationDirectory: $DestinationDirectory; SystemFirmwareHardwareId: $SystemFirmwareHardwareId"
        Write-OSDCloudStatus -Status INFO -Message 'System firmware hardware ID' -LogOnly -Detail $SystemFirmwareHardwareId

        $ProgressPhase = 'Downloading firmware driver matches from Microsoft Update Catalog'
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Calling Save-MicrosoftUpdateCatalogDriver for firmware hardware ID."
        Save-MicrosoftUpdateCatalogDriver -DestinationDirectory $DestinationDirectory -HardwareID $SystemFirmwareHardwareId -ErrorAction Stop
        Write-OSDCloudStatus -Status PASS -Message 'Firmware search finished'
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-OSDCloudStatus -Status FAIL -Message "Firmware update failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
