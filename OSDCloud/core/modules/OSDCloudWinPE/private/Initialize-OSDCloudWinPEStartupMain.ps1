#requires -Version 5.1

function Initialize-OSDCloudWinPEStartupMain {
    <#
    .SYNOPSIS
        Runs wpeinit and wpeutil to initialize the WinPE environment

    .DESCRIPTION
        Executes wpeinit.exe for hardware initialization, then runs
        wpeutil DisableFirewall and wpeutil UpdateBootInfo. This is the
        PowerShell equivalent of the wpeinit/wpeutil block in
        startnet.cmd / ReStartnet.cmd. During Initialize network, renews
        DHCP leases with a bounded wait, then tries Wi-Fi profiles in the
        boot image before the OSDCloud WinPE opens.

    .EXAMPLE
        Initialize-OSDCloudWinPEStartupMain

        Runs wpeinit and wpeutil initialization commands.

    .EXAMPLE
        Initialize-OSDCloudWinPEStartupMain -Verbose

        Runs initialization with detailed progress output.

    .NOTES
        Author:  David Segura
        Module:  OSDCloud
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param ()

    begin {
        $skipExecution = $false
        if ($env:SystemDrive -ne 'X:') {
            Write-Warning 'Initialize-OSDCloudWinPEStartupMain: Not running in WinPE (SystemDrive is not X:). Exiting.'
            $skipExecution = $true
            return
        }

        Write-Verbose '[Initialize-OSDCloudWinPEStartupMain] Starting'
    }

    process {
        if ($skipExecution) { return }
        $startupTimer = [System.Diagnostics.Stopwatch]::StartNew()
        Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'WinPE' -Message 'Initializing devices'
        Write-Verbose '[Initialize-OSDCloudWinPEStartupMain] Running wpeinit.exe'
        $stepWarnings = $null
        Invoke-OSDCloudWinPEWpeInit -WarningVariable stepWarnings
        if (-not $stepWarnings) {
            Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'WinPE' -Message 'Devices initialized'
        }
        else {
            Write-OSDCloudWinPEStartupStatus `
                -Status WARN `
                -Stage 'WinPE' `
                -Message 'Device initialization reported a warning' `
                -Detail $stepWarnings
        }
        Start-Sleep -Seconds 2

        Write-Verbose '[Initialize-OSDCloudWinPEStartupMain] Running wpeutil DisableFirewall'
        $stepWarnings = $null
        Invoke-OSDCloudWinPEWpeUtil -Command 'DisableFirewall' -WarningVariable stepWarnings
        if (-not $stepWarnings) {
            Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'WinPE' -Message 'Firewall disabled'
        }
        else {
            Write-OSDCloudWinPEStartupStatus `
                -Status WARN `
                -Stage 'WinPE' `
                -Message 'Firewall disable reported a warning' `
                -Detail $stepWarnings
        }
        Start-Sleep -Seconds 2

        Write-Verbose '[Initialize-OSDCloudWinPEStartupMain] Running wpeutil UpdateBootInfo'
        Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'WinPE' -Message 'Updating boot info' -LogOnly
        $stepWarnings = $null
        Invoke-OSDCloudWinPEWpeUtil -Command 'UpdateBootInfo' -WarningVariable stepWarnings
        if ($stepWarnings) {
            Write-OSDCloudWinPEStartupStatus `
                -Status WARN `
                -Stage 'WinPE' `
                -Message 'Initial WinPE boot info update reported a warning' `
                -Detail $stepWarnings
        }
        Start-Sleep -Seconds 2

        # Reassign USB drive letters to the next available letter starting at H.
        Write-Verbose '[Initialize-OSDCloudWinPEStartupMain] Running Set-OSDCloudWinPEStartupUSBDriveLetter'
        Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'USB' -Message 'Assigning USB drive letters' -LogOnly
        Set-OSDCloudWinPEStartupUSBDriveLetter
        Start-Sleep -Seconds 2

        Write-Verbose '[Initialize-OSDCloudWinPEStartupMain] Running wpeutil UpdateBootInfo'
        $stepWarnings = $null
        Invoke-OSDCloudWinPEWpeUtil -Command 'UpdateBootInfo' -WarningVariable stepWarnings
        if (-not $stepWarnings) {
            Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'WinPE' -Message 'WinPE boot info updated'
        }
        else {
            Write-OSDCloudWinPEStartupStatus `
                -Status WARN `
                -Stage 'WinPE' `
                -Message 'WinPE boot info update reported a warning' `
                -Detail $stepWarnings
        }
        Start-Sleep -Seconds 2

        $null = Invoke-OSDCloudWinPEStartupDhcpRenew -TimeoutSeconds 15

        # Connect with Wi-Fi profiles in the boot image before the OSDCloud WinPE opens.
        Initialize-OSDCloudWinPEStartupWifi

        Start-Process -FilePath 'powershell.exe' -ArgumentList '-NoLogo', '-WindowStyle', 'Minimized'
        Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Shell' -Message 'Maintenance console opened (minimized)'
        $startupTimer.Stop()
        Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'WinPE' -Message ('WinPE is ready ({0:N1}s)' -f $startupTimer.Elapsed.TotalSeconds)
    }

    end {
        if ($skipExecution) { return }
        Write-Verbose '[Initialize-OSDCloudWinPEStartupMain] Complete'
    }
}

function Invoke-OSDCloudWinPEStartupDhcpRenew {
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [Parameter()]
        [ValidateRange(1, 60)]
        [int]$TimeoutSeconds = 15
    )

    $process = $null
    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    try {
        Write-OSDCloudWinPEStartupStatus -Status WAIT -Stage 'DHCP' -Message "Renewing DHCP leases (up to ${TimeoutSeconds}s)"
        $process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\ipconfig.exe') `
            -ArgumentList '/renew' -WindowStyle Hidden -PassThru -ErrorAction Stop

        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            Stop-Process -Id $process.Id -Force -ErrorAction Stop
            Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'DHCP' -Message "DHCP renewal timed out after ${TimeoutSeconds}s; continuing"
            return $false
        }

        if ($process.ExitCode -ne 0) {
            Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'DHCP' -Message "DHCP renewal failed (exit $($process.ExitCode)); continuing"
            return $false
        }

        Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'DHCP' -Message ('DHCP leases renewed ({0:N1}s)' -f $timer.Elapsed.TotalSeconds)
        return $true
    }
    catch {
        Write-Warning "Invoke-OSDCloudWinPEStartupDhcpRenew: $($_.Exception.Message)"
        Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'DHCP' -Message 'DHCP renewal failed; continuing'
        return $false
    }
    finally {
        $timer.Stop()
        if ($process) { $process.Dispose() }
    }
}
