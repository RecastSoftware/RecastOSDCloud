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

    Opens the console Wi-Fi selector when Wi-Fi is available and no network
    connection is detected. Invoke-OSDCloudWinPE uses it with -CLI or when
    the OSDCloud WinPE window cannot be shown. Wi-Fi profiles in the boot image are
    tried earlier, during Initialize network (Initialize-WinpeStartupWifi).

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
            if (-not (Test-WinpeStartupWifiAvailable -ShowReason)) {
                return
            }
            # Wi-Fi profiles in the boot image were already tried by Initialize-WinpeStartupWifi
            if (Test-WinpeStartupNetworkConnected) {
                Write-Host "[$(Get-Date -format s)] Wi-Fi: Network connected. Wi-Fi not started."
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
                $isConnected = Test-WinpeStartupNetworkConnected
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
