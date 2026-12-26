<#
.SYNOPSIS
    Invokes a WinpeStartup utility action by Id.

.DESCRIPTION
    Routes WinpeStartup actions to the corresponding helper command.
    Actions include on-screen keyboard handling, hardware and error display,
    network utilities, and module update operations.

.PARAMETER Id
    Specifies the startup action to invoke.
    Valid values are OSK, DeviceErrors, DeviceHardware, Info, InstallModule,
    IPConfig, UpdateModule, and WiFi.

.PARAMETER Value
    Optional value used by specific actions.
    For InstallModule and UpdateModule, set this value to the module name.

.EXAMPLE
    Invoke-OSDCloudWinPEStartupManager -Id OSK

    Launches the on-screen keyboard when no physical keyboard is detected.

.EXAMPLE
    Invoke-OSDCloudWinPEStartupManager -Id DeviceErrors

    Displays non-OK Plug and Play device status details.

.EXAMPLE
    Invoke-OSDCloudWinPEStartupManager -Id DeviceHardware

    Displays Plug and Play device hardware details.

.EXAMPLE
    Invoke-OSDCloudWinPEStartupManager -Id Info

    Shows comprehensive device information.

.EXAMPLE
    Invoke-OSDCloudWinPEStartupManager -Id IPConfig

    Launches IP configuration display in a minimized window.

.EXAMPLE
    Invoke-OSDCloudWinPEStartupManager -Id WiFi

    Opens the console Wi-Fi selector when Wi-Fi is available and no network
    connection is detected. Invoke-OSDCloudWinPE uses it with -CLI or when
    the OSDCloud WinPE window cannot be shown. Wi-Fi profiles in the boot image are
    tried earlier, during Initialize network (Initialize-OSDCloudWinPEStartupWifi).

.EXAMPLE
    Invoke-OSDCloudWinPEStartupManager -Id UpdateModule -Value OSDCloud

    Updates the OSDCloud module.

.OUTPUTS
    System.Void

.NOTES
    This function is intended for WinpeStartup workflows.
    The InstallModule and UpdateModule actions require Value to be set to a module name.
    InstallModule installs the module only when no version is installed; UpdateModule
    installs or updates it to the latest PowerShell Gallery version.

.LINK
    https://github.com/OSDeploy/OSDCloud
#>
function Invoke-OSDCloudWinPEStartupManager {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, Position = 0)]
        [ValidateSet(
            'OSK',
            'DeviceErrors',
            'DeviceHardware',
            'Info',
            'InstallModule',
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
                Write-OSDCloudWinPEStartupStatus -Status SKIP -Stage 'OSK' -Message 'On-Screen Keyboard not needed: keyboard detected'
            }
            else {
                # osk.exe is not present in all versions of WinPE, so check for it before trying to launch it
                if (Get-Command -Name 'osk.exe' -ErrorAction Ignore) {
                    Start-Process -FilePath 'osk.exe' -WindowStyle Minimized
                    Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'OSK' -Message 'On-Screen Keyboard started: no keyboard detected'
                }
                else {
                    Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'OSK' -Message 'On-Screen Keyboard is not in this boot image' -Detail 'osk.exe not found. Use OSDWorkspace to create WinPE.'
                }
            }
        }
        'DeviceErrors' {
            Invoke-OSDCloudWinPEStartupCommand Show-OSDCloudWinPEStartupDeviceErrors -NoExit -Wait
        }
        'DeviceHardware' {
            Invoke-OSDCloudWinPEStartupCommand Show-OSDCloudWinPEStartupDevices -WindowStyle Minimized -NoExit
        }
        'WiFi' {
            # Nothing for Wi-Fi to do without the wireless components or wireless hardware (e.g. a virtual machine)
            if (-not (Test-OSDCloudWinPEStartupWifiAvailable -ShowReason)) {
                return
            }
            # Wi-Fi profiles in the boot image were already tried by Initialize-OSDCloudWinPEStartupWifi
            if (Test-OSDCloudWinPEStartupNetworkConnected) {
                Write-OSDCloudWinPEStartupStatus -Status SKIP -Stage 'Wi-Fi' -Message 'Wi-Fi not needed: network connected'
            }
            else {
                Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Wi-Fi' -Message 'Opening Wi-Fi: no network connection'
                Invoke-OSDCloudWinPEStartupCommand Show-OSDCloudWinPEStartupWifi -Wait
            }
        }
        'IPConfig' {
            Invoke-OSDCloudWinPEStartupCommand Show-OSDCloudWinPEStartupIpconfig -Run Asynchronous -WindowStyle Minimized -NoExit
            Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'IPConfig' -Message 'IP configuration opened (minimized)'
        }
        'InstallModule' {
            # Install only when no version is installed; an installed module is left as it is
            if ($Value) {
                if (Get-Module -Name $Value -ListAvailable -ErrorAction Ignore) {
                    Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'InstallModule' -Message "PowerShell module is installed: $Value"
                    return
                }
                if (-not (Test-OSDCloudWinPEStartupNetworkConnected)) {
                    Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'InstallModule' -Message "PowerShell module not installed: $Value (no internet)"
                    return
                }
                Invoke-OSDCloudWinPEStartupModuleUpdate -Name $Value -Wait
            }
        }
        'UpdateModule' {
            # Value must be specified for this function to work
            if ($Value) {
                # Make sure we are online before attempting to update
                $isConnected = Test-OSDCloudWinPEStartupNetworkConnected
                if (-not $isConnected) {
                    Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'UpdateModule' -Message "PowerShell module not updated: $Value (no internet)"
                    return
                }
                Invoke-OSDCloudWinPEStartupModuleUpdate -Name $Value -Wait
            }
        }
        'Info' {
            Invoke-OSDCloudWinPEStartupCommand 'Import-Module -Name OSDCloud -DisableNameChecking -ErrorAction Stop; Show-OSDCloudDeviceInfo' -NoExit -Wait
        }
    }
    #=================================================
}
