#requires -Version 5.1

function Initialize-OSDCloudWinPEStartupWifi {
    <#
    .SYNOPSIS
        Connects to Wi-Fi with the boot image Wi-Fi profiles before the OSDCloud WinPE opens.

    .DESCRIPTION
        Runs during the Initialize network phase, after wpeinit and the DHCP renew.
        Does nothing when the boot image has no Wi-Fi profiles
        (X:\WinpeStartup\core\*\wlan-profiles\*.xml) or when Wi-Fi is not
        available (WinPE without the WinRE wireless components, or no wireless
        adapter). When the device is already online, the profiles are only added
        so they are available later. Otherwise each profile set to connect
        automatically is tried for up to 30 seconds; Esc cancels the wait.

        When no profile connects, the OSDCloud WinPE shows its Wi-Fi page so a network
        can be selected there.

    .EXAMPLE
        PS> Initialize-OSDCloudWinPEStartupWifi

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

    $profileFiles = @(Get-ChildItem -Path 'X:\WinpeStartup\core\*\wlan-profiles\*.xml' -ErrorAction SilentlyContinue | Where-Object { -not $_.PSIsContainer })
    if ($profileFiles.Count -eq 0) {
        Write-OSDCloudWinPEStartupStatus -Status SKIP -Stage 'Wi-Fi' -Message 'No saved profiles'
        Write-Verbose '[Initialize-OSDCloudWinPEStartupWifi] No Wi-Fi profiles in the boot image.'
        return
    }
    if (-not (Test-OSDCloudWinPEStartupWifiAvailable -ShowReason)) {
        return
    }

    $wifiTimer = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        if (Test-OSDCloudWinPEStartupNetworkConnected) {
            Write-OSDCloudWinPEStartupStatus -Status START -Stage 'Wi-Fi' -Message 'Adding profiles to connected network'
            $null = Import-OSDCloudWinPEStartupWifiProfiles
            Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Wi-Fi' -Message 'Saved profiles added'
            return
        }

        Write-OSDCloudWinPEStartupStatus -Status WAIT -Stage 'Wi-Fi' -Message 'Waiting for internet (30s each; Esc cancels)'
        $wifi = Import-OSDCloudWinPEStartupWifiProfiles -Connect -TimeoutSeconds 30
        if (-not $wifi.Connected -and $wifi.Imported.Count -gt 0) {
            Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Wi-Fi' -Message 'No internet via saved profiles; check Wi-Fi or CLI'
        }
        elseif (-not $wifi.Connected) {
            Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Wi-Fi' -Message 'No saved profile was added'
        }
    }
    catch {
        Write-Warning "Initialize-OSDCloudWinPEStartupWifi: $($_.Exception.Message)"
        Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Wi-Fi' -Message 'Profile setup failed; continuing'
    }
    finally {
        $wifiTimer.Stop()
        Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Wi-Fi' -Message ('Setup elapsed {0:N1}s' -f $wifiTimer.Elapsed.TotalSeconds)
    }
}
