<#
.SYNOPSIS
    Establishes and validates Wi-Fi connectivity in WinPE.

.DESCRIPTION
    Performs Wi-Fi startup operations for WinPE. If internet access is not
    detected, it validates required wireless components and attempts to connect
    by using configured options or interactive Wi-Fi flow. It then validates
    local IP assignment and renews DHCP leases when needed.

.EXAMPLE
    Show-OSDCloudWinPEStartupWifi

    Attempts to establish Wi-Fi connectivity and validates network initialization.

.OUTPUTS
    System.Void

.NOTES
    This function is intended for WinpeStartup workflows.
    If required wireless components are missing, Wi-Fi start is skipped.
#>
function Show-OSDCloudWinPEStartupWifi {
    [CmdletBinding()]
    param ()
    #=================================================
    $Error.Clear()
    $host.ui.RawUI.WindowTitle = "[$(Get-Date -format s)] OSDCloud - WinpeStartup Wi-Fi"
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
    # Invoke-OSDCloudWinPEWifi
    if ($StartOSDCloudWifi) {
        if ($WirelessConnect) {
            #TODO - Enable functionality for WirelessConnect.exe
            Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Wi-Fi' -Message 'Starting WirelessConnect.exe'
            $childCommand = New-OSDCloudWinPEChildCommand -Command 'Invoke-OSDCloudWinPEWifi -WirelessConnect' -Private
            $encodedCommand = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($childCommand))
            Start-Process -FilePath powershell.exe -ArgumentList @('-NoProfile', '-EncodedCommand', $encodedCommand) -Wait
        }
        elseif ($WifiProfile) {
            #TODO - Enable functionality for Wi-Fi profile connection
            Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Wi-Fi' -Message 'Starting Wi-Fi profile'
            $Global:WifiProfile = Get-PSDrive -PSProvider FileSystem | Where-Object { $_.Name -ne 'C' } | ForEach-Object {
                Get-ChildItem "$($_.Root)OSDCloud\Config\Scripts" -Include "WiFiProfile.xml" -File -Recurse -Force -ErrorAction Ignore
            }
            $escapedProfile = ([string]$Global:WifiProfile).Replace("'", "''")
            $childCommand = New-OSDCloudWinPEChildCommand -Command "Invoke-OSDCloudWinPEWifi -WifiProfile '$escapedProfile'" -Private
            $encodedCommand = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($childCommand))
            Start-Process -FilePath powershell.exe -ArgumentList @('-NoProfile', '-EncodedCommand', $encodedCommand) -Wait
        }
        else {
            Write-Verbose "[$($MyInvocation.MyCommand.Name)] Starting Wi-Fi"
            # Start-Process PowerShell Invoke-OSDCloudWinPEWifi -Wait
            Invoke-OSDCloudWinPEWifi
            Start-Sleep -Seconds 2
        }
    }
    #=================================================
    # Initialize Network Connections
    Write-OSDCloudWinPEStartupStatus -Status HEADING -Stage 'Network' -Message 'Checking the network connection'
    $timeout = 0
    while ($timeout -lt 20) {
        Start-Sleep -Seconds $timeout
        $timeout = $timeout + 5

        $IP = Test-Connection -ComputerName $(HOSTNAME) -Count 1 | Select-Object -ExpandProperty IPV4Address
        if ($null -eq $IP) {
            Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Network' -Message 'No network address found'
            Start-Sleep -Seconds 2
        }
        elseif ($IP.IPAddressToString.StartsWith('169.254') -or $IP.IPAddressToString.Equals('127.0.0.1')) {
            Write-OSDCloudWinPEStartupStatus -Status WAIT -Stage 'Network' -Message 'No IP address from DHCP; renewing the lease'
            ipconfig /release | Out-Null
            ipconfig /renew | Out-Null
            Start-Sleep -Seconds 2
        }
        else {
            Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Network' -Message "Network connected: $($IP.IPAddressToString)"
            Start-Sleep -Seconds 2
            break
        }
    }
    Start-Sleep -Seconds 2
    #=================================================
    Write-Verbose "[$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
