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
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping firmware updates (-SkipFirmwareUpdate)"
            return
        }
        if ($PSVersionTable.PSVersion.Major -ne 5) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] PowerShell major version is $($PSVersionTable.PSVersion.Major)."
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping firmware updates. Windows PowerShell 5.1 is required."
            return
        }
        if ($IsVM -eq $true) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Virtual machine detected."
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping firmware updates on a virtual machine"
            return
        }
        if ($global:OSDCoreDevice.IsOnBattery -eq $true) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Device is on battery."
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping firmware updates on battery"
            return
        }
        #=================================================
        $Url = 'https://catalog.update.microsoft.com/Home.aspx'
        $ProgressPhase = 'Checking Microsoft Update Catalog availability'
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Testing Microsoft Update Catalog:"
        Write-Host -ForegroundColor DarkGray "  $Url"
        try {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Testing Microsoft Update Catalog with HEAD request: $Url"
            $WebRequest = Invoke-WebRequest -Uri $Url -UseBasicParsing -Method Head -ErrorAction Stop
            if ($WebRequest.StatusCode -ne 200) {
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping firmware updates. Catalog returned HTTP $($WebRequest.StatusCode)."
                return
            }
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Microsoft Update Catalog is available"
        }
        catch {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping firmware updates. Catalog is not reachable: $($_.Exception.Message)"
            return
        }
        #=================================================
        $DestinationDirectory = 'C:\Windows\Temp\osdcloud-drivers-firmware'
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Downloading firmware drivers to:"
        Write-Host -ForegroundColor DarkGray "  $DestinationDirectory"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Some systems require firmware updates to be enabled in BIOS settings"

        $SystemFirmwareHardwareId = $global:OSDCoreDevice.SystemFirmwareHardwareId
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DestinationDirectory: $DestinationDirectory; SystemFirmwareHardwareId: $SystemFirmwareHardwareId"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Searching for system firmware hardware ID:"
        Write-Host -ForegroundColor DarkGray "  $SystemFirmwareHardwareId"

        $ProgressPhase = 'Downloading firmware driver matches from Microsoft Update Catalog'
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Calling Save-MicrosoftUpdateCatalogDriver for firmware hardware ID."
        Save-MicrosoftUpdateCatalogDriver -DestinationDirectory $DestinationDirectory -HardwareID $SystemFirmwareHardwareId -ErrorAction Stop
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Firmware search complete"
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] Firmware update failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
