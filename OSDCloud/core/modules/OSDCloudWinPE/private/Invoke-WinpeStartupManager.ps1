<#
.SYNOPSIS
    Invokes a WinpeStartup utility action by Id.

.DESCRIPTION
    Routes WinpeStartup actions to the corresponding helper command.
    Actions include on-screen keyboard handling, hardware and error display,
    network utilities, and module update operations.

.PARAMETER Id
    Specifies the startup action to invoke.
    Valid values are OSK, DeviceErrors, DeviceHardware, Info, IPConfig,
    UpdateModule, and WiFi.

.PARAMETER Value
    Optional value used by specific actions.
    For UpdateModule, set this value to the module name to update.

.EXAMPLE
    Invoke-WinpeStartupManager -Id OSK

    Launches the on-screen keyboard when no physical keyboard is detected.

.EXAMPLE
    Invoke-WinpeStartupManager -Id DeviceErrors

    Displays non-OK Plug and Play device status details.

.EXAMPLE
    Invoke-WinpeStartupManager -Id DeviceHardware

    Displays Plug and Play device hardware details.

.EXAMPLE
    Invoke-WinpeStartupManager -Id Info

    Shows comprehensive device information.

.EXAMPLE
    Invoke-WinpeStartupManager -Id IPConfig

    Launches IP configuration display in a minimized window.

.EXAMPLE
    Invoke-WinpeStartupManager -Id WiFi

    Starts Wi-Fi connection workflow when network connectivity is not detected.
    Wi-Fi profiles in the boot image (X:\WinpeStartup\core\*\wifi-profiles) are
    added first, and profiles set to connect automatically are tried before the
    Wi-Fi selector opens.

.EXAMPLE
    Invoke-WinpeStartupManager -Id UpdateModule -Value OSDCloud

    Updates the OSDCloud module.

.OUTPUTS
    System.Void

.NOTES
    This function is intended for WinpeStartup workflows.
    The UpdateModule action requires Value to be set to a module name.

.LINK
    https://github.com/OSDeploy/OSDCloud
#>
function Invoke-WinpeStartupManager {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateSet(
            'OSK',
            'DeviceErrors',
            'DeviceHardware',
            'Info',
            'IPConfig',
            'UpdateModule',
            'WiFi'
        )]
        [System.String]
        $Id,

        [Parameter(Position = 1)]
        [System.String]
        $Value
    )
    #=================================================
    $Error.Clear()
    #=================================================
    switch ($Id) {
        'OSK' {
            # OSK should not be launched if a physical keyboard is detected
            if (Get-CimInstance -ClassName Win32_Keyboard -ErrorAction SilentlyContinue) {
                Write-Host "[$(Get-Date -format s)] OSK: Keyboard detected. On-Screen Keyboard not started."
            }
            else {
                # osk.exe is not present in all versions of WinPE, so check for it before trying to launch it
                if (Get-Command -Name 'osk.exe' -ErrorAction Ignore) {
                    Write-Host "[$(Get-Date -format s)] OSK: No keyboard detected. Starting On-Screen Keyboard."
                    Start-Process -FilePath 'osk.exe' -WindowStyle Minimized
                }
                else {
                    Write-Host -ForegroundColor DarkYellow "[$(Get-Date -format s)] [WARN] OSK: osk.exe not found. Use OSDWorkspace to create WinPE."
                }
            }
        }
        'DeviceErrors' {
            Invoke-PEStartupCommand Show-WinpeStartupDeviceErrors -NoExit -Wait
        }
        'DeviceHardware' {
            Invoke-PEStartupCommand Show-WinpeStartupDevices -WindowStyle Minimized -NoExit
        }
        'WiFi' {
            # Nothing for Wi-Fi to do without the wireless components or wireless hardware (e.g. a virtual machine)
            $missingWifiDlls = @('dmcmnutils.dll', 'mdmpostprocessevaluator.dll', 'mdmregistration.dll', 'raschap.dll', 'raschapext.dll', 'rastls.dll', 'rastlsext.dll') |
                Where-Object { -not (Test-Path -LiteralPath (Join-Path $env:SystemRoot "System32\$_")) }
            if ($missingWifiDlls) {
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Wi-Fi not started. Wireless components are not in this WinPE: $($missingWifiDlls -join ', ')"
                return
            }
            $wifiAdapters = @()
            $wifiQueried = $true
            try {
                $wifiAdapters = @(Get-CimInstance -ClassName Win32_NetworkAdapter -ErrorAction Stop | Where-Object { $_.PhysicalAdapter -and $_.Name -match 'Wireless|Wi-?Fi|WLAN|802\.11' })
            }
            catch { $wifiQueried = $false }  # Hardware could not be queried; do not block Wi-Fi
            if ($wifiQueried -and $wifiAdapters.Count -eq 0) {
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Wi-Fi not started. No wireless network adapter was found."
                return
            }

            # Wait a few seconds for the network stack to initialize before checking for connectivity
            Start-Sleep -Seconds 2

            # Primary check: raw TCP socket to 1.1.1.1:80 — Test-NetConnection is not available in WinPE
            $isConnected = try { $tcp = [System.Net.Sockets.TcpClient]::new('1.1.1.1', 80); $tcp.Close(); $true } catch { $false }
            # Secondary check: Microsoft NCSI endpoint — plain HTTP, no TLS, what Windows uses natively
            if (-not $isConnected) {
                $isConnected = Test-OSDCloudInternetConnection -Uri 'http://www.msftconnecttest.com/connecttest.txt'
            }
            # Final check: generic HTTP via Test-OSDCloudInternetConnection
            if (-not $isConnected) {
                $isConnected = Test-OSDCloudInternetConnection
            }
            if ($isConnected) {
                # Add the Wi-Fi profiles from the boot image so they are available later, without connecting
                $null = Import-WinpeStartupWifiProfiles
                Write-Host "[$(Get-Date -format s)] Wi-Fi: Network connected. Wi-Fi not started."
            }
            elseif ((Import-WinpeStartupWifiProfiles -Connect).Connected) {
                Write-Host "[$(Get-Date -format s)] Wi-Fi: Connected with a Wi-Fi profile from the boot image. Wi-Fi selector not started."
            }
            else {
                Write-Host "[$(Get-Date -format s)] Wi-Fi: No network connection. Starting Wi-Fi."
                Invoke-PEStartupCommand Show-WinpeStartupWifi -Wait
            }
        }
        'IPConfig' {
            Write-Host "[$(Get-Date -format s)] Starting IPConfig (minimized)"
            Invoke-PEStartupCommand Show-WinpeStartupIpconfig -Run Asynchronous -WindowStyle Minimized -NoExit
        }
        'UpdateModule' {
            # Value must be specified for this function to work
            if ($Value) {
                # Make sure we are online before attempting to update
                # Primary check: raw TCP socket to 1.1.1.1:80 — Test-NetConnection is not available in WinPE
                $isConnected = try { $tcp = [System.Net.Sockets.TcpClient]::new('1.1.1.1', 80); $tcp.Close(); $true } catch { $false }
                # Secondary check: Microsoft NCSI endpoint — plain HTTP, no TLS, what Windows uses natively
                if (-not $isConnected) {
                    $isConnected = Test-OSDCloudInternetConnection -Uri 'http://www.msftconnecttest.com/connecttest.txt'
                }
                # Final check: generic HTTP via Test-OSDCloudInternetConnection
                if (-not $isConnected) {
                    $isConnected = Test-OSDCloudInternetConnection
                }
                if (-not $isConnected) {
                    Write-Host -ForegroundColor DarkYellow "[$(Get-Date -format s)] [WARN] UpdateModule: No internet connection"
                    return
                }
                Invoke-PEStartupUpdateModule -Name $Value -Wait
            }
        }
        'Info' {
            Invoke-PEStartupCommand 'Import-Module -Name OSDCloud -DisableNameChecking -ErrorAction Stop; Show-OSDCloudDeviceInfo' -NoExit -Wait
        }
    }
    #=================================================
}
