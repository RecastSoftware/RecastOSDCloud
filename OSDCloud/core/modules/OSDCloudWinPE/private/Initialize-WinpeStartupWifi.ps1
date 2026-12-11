#requires -Version 5.1

function Initialize-WinpeStartupWifi {
    <#
    .SYNOPSIS
        Connects to Wi-Fi with the boot image Wi-Fi profiles before the BootMenu opens.

    .DESCRIPTION
        Runs during the Initialize network phase, after wpeinit and the DHCP renew.
        Does nothing when the boot image has no Wi-Fi profiles
        (X:\WinpeStartup\core\*\wifi-profiles\*.xml) or when Wi-Fi is not
        available (WinPE without the WinRE wireless components, or no wireless
        adapter). When the device is already online, the profiles are only added
        so they are available later. Otherwise each profile set to connect
        automatically is tried for up to 30 seconds; Esc cancels the wait.

        When no profile connects, the BootMenu shows its Wi-Fi page so a network
        can be selected there.

    .EXAMPLE
        PS> Initialize-WinpeStartupWifi

        Connects with the Wi-Fi profiles in the boot image when the device is offline.

    .INPUTS
        None. This function does not accept pipeline input.

    .OUTPUTS
        None. Progress is written to the console.

    .NOTES
        Author:  David Segura
        Company: Recast Software
        Module:  OSDCloudWinPE
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param ()

    $profileFiles = @(Get-ChildItem -Path 'X:\WinpeStartup\core\*\wifi-profiles\*.xml' -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer })
    if ($profileFiles.Count -eq 0) {
        Write-Verbose 'Initialize-WinpeStartupWifi: No Wi-Fi profiles in the boot image.'
        return
    }
    if (-not (Test-WinpeStartupWifiAvailable -ShowReason)) {
        return
    }

    try {
        if (Test-WinpeStartupNetworkConnected) {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Network connected. Adding Wi-Fi profiles"
            $null = Import-WinpeStartupWifiProfiles
            return
        }

        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Initialize Wi-Fi"
        $wifi = Import-WinpeStartupWifiProfiles -Connect -TimeoutSeconds 30
        if (-not $wifi.Connected -and $wifi.Imported.Count -gt 0) {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Wi-Fi not connected. Select a network in the BootMenu Wi-Fi page"
        }
    }
    catch {
        Write-Warning "Initialize-WinpeStartupWifi: $($_.Exception.Message)"
    }
}
