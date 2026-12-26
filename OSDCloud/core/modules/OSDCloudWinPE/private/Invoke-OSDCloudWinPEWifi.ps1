<#
.SYNOPSIS
Establishes Wi-Fi connectivity in WinPE environment during OS deployment.

.DESCRIPTION
Manages Wi-Fi connection in Windows PE by testing for adapter availability, configuring wireless services, and connecting to available networks. Supports both automated connection via saved Wi-Fi profiles and interactive Wi-Fi network selection. Includes comprehensive checks for required WinPE components, wireless adapter detection, and connection validation with retry logic.

.PARAMETER WifiProfile
Specifies the path to a Wi-Fi profile XML file for unattended Wi-Fi connection. If provided and valid, the function attempts to connect using this profile without user interaction. If not provided or invalid, the function presents an interactive Wi-Fi network selection menu.

.PARAMETER WirelessConnect
Switch parameter to use the built-in WirelessConnect.exe utility for interactive Wi-Fi connection when available in WinPE. If not specified or unavailable, uses the Get-OSDCloudWinPEWifi menu for network selection.

.EXAMPLE
Invoke-OSDCloudWinPEWifi
Starts the Wi-Fi connection process interactively, displaying available Wi-Fi networks for selection.

.EXAMPLE
Invoke-OSDCloudWinPEWifi -WifiProfile 'C:\Temp\WifiProfile.xml'
Attempts to connect to Wi-Fi using the specified profile XML file without user interaction.

.EXAMPLE
Invoke-OSDCloudWinPEWifi -WirelessConnect
Uses the WirelessConnect.exe utility for interactive Wi-Fi connection if it exists in the WinPE environment.

.OUTPUTS
None. This function performs Wi-Fi connection setup and writes status messages to the host but does not return objects.

.NOTES
This function is designed specifically for Windows PE environments during OS deployment. It performs the following operations:

- Tests internet connectivity via Google.com
- Validates WinPE required components (DLL files for wireless support)
- Starts WlanSvc (Wireless LAN Service)
- Detects wireless network adapters
- Attempts to retrieve Wi-Fi profile from HP UEFI firmware if available
- Connects to networks either via stored profile or interactive selection
- Waits for IP configuration and network availability
- Creates transcript logs in $env:Temp\transcript-OSDCloudWifi.txt

Required WinPE Components:
  - dmcmnutils.dll
  - mdmpostprocessevaluator.dll
  - mdmregistration.dll
  - raschap.dll
  - raschapext.dll
  - rastls.dll
  - rastlsext.dll

If wireless adapters are not detected or drivers are missing, the function will report which devices have errors and may require driver additions to WinPE.
#>
function Invoke-OSDCloudWinPEWifi {
    [CmdletBinding()]
    param (
        [System.String]
        $WifiProfile,

        [System.Management.Automation.SwitchParameter]
        $WirelessConnect
    )
    #=================================================
    $Error.Clear()
    #=================================================
    # Start-Transcript
    $LogsPath = "$env:TEMP\osdcloud-logs"

    $Params = @{
        Path        = $LogsPath
        ItemType    = 'Directory'
        Force       = $true
        ErrorAction = 'SilentlyContinue'
    }

    if (-not (Test-Path $Params.Path)) {
        New-Item @Params | Out-Null
    }

    $TranscriptFullName = Join-Path $LogsPath "OSDCloudWifi-$((Get-Date).ToString('yyyy-MM-dd-HHmmss')).log"
    $null = Start-Transcript -Path $TranscriptFullName -ErrorAction SilentlyContinue
    #=================================================
    # Test-OSDCloudWinPEInternetConnection
    if (Test-OSDCloudWinPEInternetConnection -Uri 'google.com') {
        $StartOSDCloudWifi = $false
    }
    else {
        $StartOSDCloudWifi = $true
    }
    #=================================================
    # Test WinPE Required Components
    if ($StartOSDCloudWifi) {
        $RequiredDlls = @(
            'dmcmnutils.dll',
            'mdmpostprocessevaluator.dll',
            'mdmregistration.dll',
            'raschap.dll',
            'raschapext.dll',
            'rastls.dll',
            'rastlsext.dll'
        )

        $MissingDlls = @()
        foreach ($Dll in $RequiredDlls) {
            $DllPath = "$ENV:SystemRoot\System32\$Dll"
            if (!(Test-Path -Path $DllPath)) {
                $MissingDlls += $Dll
                $StartOSDCloudWifi = $false
            }
        }

        if (!$StartOSDCloudWifi) {
            Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Wi-Fi' -Message 'Wi-Fi is not available: WinPE has no wireless components' -Detail "Missing: $($MissingDlls -join ', ')"
        }
    }
    #=================================================
    # Start-Service WlanSvc
    if ($StartOSDCloudWifi) {
        try {
            $WlanService = Get-Service -Name 'WlanSvc' -ErrorAction Stop

            if ($WlanService.Status -eq [System.ServiceProcess.ServiceControllerStatus]::Running) {
                Write-Verbose "[$($MyInvocation.MyCommand.Name)] WlanSvc service is already running"
            }
            else {
                Write-OSDCloudWinPEStartupStatus -Status WAIT -Stage 'Wi-Fi' -Message 'Starting the wireless service (up to 30s)' -Detail "WlanSvc state: $($WlanService.Status)"
                Start-Service -Name 'WlanSvc' -ErrorAction Stop

                $WlanService.WaitForStatus([System.ServiceProcess.ServiceControllerStatus]::Running, [TimeSpan]::FromSeconds(30))
                $WlanService.Refresh()

                if ($WlanService.Status -ne [System.ServiceProcess.ServiceControllerStatus]::Running) {
                    throw "WlanSvc did not reach the Running state within the timeout period."
                }

                Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Wi-Fi' -Message 'Wireless service started'
            }
        }
        catch [System.TimeoutException] {
            Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Wi-Fi' -Message 'Wireless service did not start within 30s'
            $StartOSDCloudWifi = $false
        }
        catch {
            Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Wi-Fi' -Message "Wireless service did not start: $($_.Exception.Message)"
            $StartOSDCloudWifi = $false
        }
    }
    #=================================================
    # Test Wi-Fi Adapter
    if ($StartOSDCloudWifi) {
        # Do we have a Wireless Interface? We have to search for different names as this will vary depending on the WinPE Language
        $SmbClientNetworkInterface = $null
        try {
            $SmbClientNetworkInterface = Get-SmbClientNetworkInterface -ErrorAction Stop |
                Where-Object { $_.FriendlyName -match 'WiFi|Wi-Fi|Wireless|WLAN' } |
                Sort-Object -Property InterfaceIndex |
                Select-Object -First 1
        }
        catch {
            Write-Verbose "[$($MyInvocation.MyCommand.Name)] SMB client network interfaces are unavailable: $($_.Exception.Message)"
        }

        # Pair a Wireless Network Adapter based on the InterfaceIndex
        if ($SmbClientNetworkInterface) {
            $WirelessNetworkAdapter = Get-CimInstance -ClassName Win32_NetworkAdapter |
                Where-Object { $_.InterfaceIndex -eq $SmbClientNetworkInterface.InterfaceIndex }
        }
        else {
            # Get-SmbClientNetworkInterface can fail with error 1231 in WinPE before
            # networking is initialized. Identify the adapter directly through CIM.
            $WirelessNetworkAdapter = Get-CimInstance -ClassName Win32_NetworkAdapter |
                Where-Object {
                    $_.PhysicalAdapter -eq $true -and
                    ($_.AdapterType -match 'Wireless|802\.11' -or $_.Name -match 'WiFi|Wi-Fi|Wireless|WLAN')
                } |
                Sort-Object -Property InterfaceIndex |
                Select-Object -First 1
        }

        if ($WirelessNetworkAdapter) {
            $StartOSDCloudWifi = $true
            $adapterDetail = $WirelessNetworkAdapter | Select-Object * -ExcludeProperty Availability, Status, StatusInfo, Caption, Description, InstallDate, *Error*, *Power*, CIM*, System*, PS*, AutoSense, MaxSpeed, Index, TimeOfLastReset, MaxNumberControlled, Installed, NetworkAddresses,ConfigManager* | Format-List | Out-String -Stream
            Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Wi-Fi' -Message "Wireless adapter: $($WirelessNetworkAdapter.Name)" -Detail $adapterDetail
        }
        else {
            # Get Network Devices with Error Status
            $PnPEntity = Get-WmiObject -ClassName Win32_PnPEntity | Where-Object { $_.Status -eq 'Error' } |  Where-Object { $_.Name -match 'Net' }
            Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Wi-Fi' -Message 'No wireless adapter found'
            if ($PnPEntity) {
                Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Wi-Fi' -Message 'These devices may need a driver in the boot image:'
                foreach ($Item in $PnPEntity) {
                    Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Wi-Fi' -Message "$($Item.Name)" -Detail $Item.DeviceID
                }
                Start-Sleep -Seconds 10
            }
            else {
                Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Wi-Fi' -Message 'The boot image may need a wireless driver'
            }
            $StartOSDCloudWifi = $false
        }
    }
    #=================================================
    # Test UEFI Wi-Fi Profile
    if ($StartOSDCloudWifi){
        $Module = Import-Module UEFIv2 -PassThru -ErrorAction SilentlyContinue
        if ($Module) {
            $UEFIWifiProfile = Get-UEFIVariable -Namespace "{43B9C282-A6F5-4C36-B8DE-C8738F979C65}" -VariableName PrebootWifiProfile
            if ($UEFIWifiProfile) {
                Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Wi-Fi' -Message 'Wi-Fi profile found in HP UEFI'
                $UEFIWifiProfile = $UEFIWifiProfile -Replace "`0",""

                $SSIDString = $UEFIWifiProfile.Split(",") | Where-Object {$_ -match "SSID"}
                $SSID = ($SSIDString.Split(":") | Where-Object {$_ -notmatch "SSID"}).Replace("`"","")

                $KeyString = $UEFIWifiProfile.Split(",") | Where-Object {$_ -match "Password"}
                $Key = ($KeyString.Split(":") | Where-Object {$_ -notmatch "Password"}).Replace("`"","")
                if ($SSID) {
                    Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Wi-Fi' -Message "Creating Wi-Fi profile from UEFI: $SSID"
                    Set-OSDCloudWinPEWifi -WLanName $SSID -Passwd $Key -outfile "$env:TEMP\UEFIWifiProfile.XML"
                    if (!($WifiProfile)) {
                        Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Wi-Fi' -Message 'Using the UEFI Wi-Fi profile' -Detail "$env:TEMP\UEFIWifiProfile.XML"
                        $WifiProfile = "$env:TEMP\UEFIWifiProfile.XML"
                    }
                }
            }
        }
    }
    #=================================================
    # Test Wi-Fi Connection
    #TODO Test on ARM64
    if ($StartOSDCloudWifi) {
        if ($WirelessNetworkAdapter.NetEnabled -eq $true) {
            Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Wi-Fi' -Message 'Disconnecting the current Wi-Fi connection'
            (Get-WmiObject -ClassName Win32_NetworkAdapter | Where-Object { $_.InterfaceIndex -eq $WirelessNetworkAdapter.InterfaceIndex }).disable() | Out-Null
            Start-Sleep -Seconds 5
            (Get-WmiObject -ClassName Win32_NetworkAdapter | Where-Object { $_.InterfaceIndex -eq $WirelessNetworkAdapter.InterfaceIndex }).enable() | Out-Null
            Start-Sleep -Seconds 5
            $StartOSDCloudWifi = $true
        }
    }
    #=================================================
    # Connect
    if ($StartOSDCloudWifi) {
            if ($WifiProfile -and (Test-Path $WifiProfile)) {
                Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Wi-Fi' -Message 'Connecting with a saved Wi-Fi profile'
            }
            else {
                Write-Verbose "[$($MyInvocation.MyCommand.Name)] Starting Wi-Fi Network Menu "
            }

            # Use the Win32_NetworkAdapterConfiguration to check if the Wi-Fi adapter is IPEnabled
            while (((Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration | Where-Object { $_.Index -eq $($WirelessNetworkAdapter.DeviceID) }).IPEnabled -eq $false)) {
            Start-Sleep -Seconds 3

            $StartOSDCloudWifi = 0
            # make checks on start of evert cycle because in case of failure, profile will be deleted
            if ($WifiProfile -and (Test-Path $WifiProfile)) { ++$StartOSDCloudWifi }

            if ($StartOSDCloudWifi) {
                # use saved wi-fi profile to make the unattended connection
                try {
                    Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Wi-Fi' -Message 'Connecting with the Wi-Fi profile' -Detail $WifiProfile -LogOnly
                    Connect-OSDCloudWinPEWifiByXMLProfile $WifiProfile -ErrorAction Stop
                    Start-Sleep -Seconds 10
                }
                catch {
                    Write-Warning $_
                    # to avoid infinite loop of tries
                    Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Wi-Fi' -Message 'Removing the Wi-Fi profile that did not connect' -Detail $WifiProfile
                    if (Test-Path -LiteralPath $WifiProfile) {
                        Remove-Item -LiteralPath $WifiProfile -Force
                    }
                    continue
                }
            }
            else {
                # show list of available SSID to make interactive connection
                if (($WirelessConnect) -and (Test-Path -path $ENV:SystemRoot\WirelessConnect.exe)) {
                    Start-Process -FilePath  $ENV:SystemRoot\WirelessConnect.exe -Wait
                }
                else {
                    $SSIDList = Get-OSDCloudWinPEWifi
                    if ($SSIDList) {
                        #show list of available SSID
                        $SSIDList | Sort-Object Index | Select-Object Signal, Index, SSID, Authentication, Encryption, NetworkType | Format-Table

                        $SSIDListIndex = $SSIDList.index
                        $SSIDIndex = ""
                        while ($SSIDIndex -notin $SSIDListIndex) {
                            $SSIDIndex = Read-Host "Select the Index of Wi-Fi Network to connect or CTRL+C to quit"
                        }

                        $SSID = $SSIDList | Where-Object { $_.index -eq $SSIDIndex } | Select-Object -exp SSID

                        # connect to selected Wi-Fi
                        Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Wi-Fi' -Message "Connecting to $SSID"
                        try {
                            Connect-OSDCloudWinPEWifi $SSID -ErrorAction Stop
                        } catch {
                            Write-Warning $_
                            continue
                        }
                    } else {
                        Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Wi-Fi' -Message 'No Wi-Fi network found; move closer or use a network cable'
                    }
                }
            }

            Write-OSDCloudWinPEStartupStatus -Status WAIT -Stage 'Wi-Fi' -Message 'Waiting for the Wi-Fi connection (up to 45s)'
            Start-Sleep -Seconds 15

            $i = 30
            #TODO Resolve issue with WirelessNetworkAdapter
            while (((Get-CimInstance -ClassName Win32_NetworkAdapterConfiguration | Where-Object { $_.Index -eq $($WirelessNetworkAdapter.DeviceID) }).IPEnabled -eq $false) -and $i -gt 0) {
                --$i
                Write-OSDCloudWinPEStartupStatus -Status WAIT -Stage 'Wi-Fi' -Message "Waiting for the Wi-Fi connection ($i)" -LogOnly
                Start-Sleep -Seconds 1
            }
        }
        try {
            $interfaceDetail = Get-SmbClientNetworkInterface -ErrorAction Stop |
                Where-Object { $_.FriendlyName -match 'WiFi|Wi-Fi|Wireless|WLAN' } |
                Format-List | Out-String -Stream
            Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Wi-Fi' -Message 'Wireless network interfaces' -Detail $interfaceDetail -LogOnly
        }
        catch {
            Write-Verbose "[$($MyInvocation.MyCommand.Name)] Unable to display SMB client network interfaces: $($_.Exception.Message)"
        }
    }
    $null = Stop-Transcript -ErrorAction Ignore
    if ($StartOSDCloudWifi) {
        Start-Sleep -Seconds 5
    }
}
