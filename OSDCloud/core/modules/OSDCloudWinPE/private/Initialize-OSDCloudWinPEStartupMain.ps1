#requires -Version 5.1

function Initialize-WinpeStartupMain {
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
        Initialize-WinpeStartupMain

        Runs wpeinit and wpeutil initialization commands.

    .EXAMPLE
        Initialize-WinpeStartupMain -Verbose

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
            Write-Warning 'Initialize-WinpeStartupMain: Not running in WinPE (SystemDrive is not X:). Exiting.'
            $skipExecution = $true
            return
        }

        Write-Verbose 'Initialize-WinpeStartupMain: Starting'
    }

    process {
        if ($skipExecution) { return }
        $startupTimer = [System.Diagnostics.Stopwatch]::StartNew()
        Write-WinpeStartupStatus -Status INFO -Stage 'WinPE' -Message 'Initializing devices'
        Write-Verbose 'Running wpeinit.exe'
        Invoke-WpeInit
        Start-Sleep -Seconds 2

        Write-Verbose 'Running wpeutil DisableFirewall'
        Write-WinpeStartupStatus -Status INFO -Stage 'WinPE' -Message 'Disabling firewall'
        Invoke-WpeUtil -Command 'DisableFirewall'
        Start-Sleep -Seconds 2

        Write-Verbose 'Running wpeutil UpdateBootInfo'
        Write-WinpeStartupStatus -Status INFO -Stage 'WinPE' -Message 'Updating boot info'
        Invoke-WpeUtil -Command 'UpdateBootInfo'
        Start-Sleep -Seconds 2

        # Reassign USB drive letters to the next available letter starting at H.
        Write-Verbose 'Running Set-WinpeStartupUSBDriveLetter'
        Write-WinpeStartupStatus -Status INFO -Stage 'USB' -Message 'Assigning drive letters'
        Set-WinpeStartupUSBDriveLetter
        Start-Sleep -Seconds 2

        Write-Verbose 'Running wpeutil UpdateBootInfo'
        Write-WinpeStartupStatus -Status INFO -Stage 'WinPE' -Message 'Refreshing boot info'
        Invoke-WpeUtil -Command 'UpdateBootInfo'
        Start-Sleep -Seconds 2

        $null = Invoke-WinpeStartupDhcpRenew -TimeoutSeconds 15

        # Connect with Wi-Fi profiles in the boot image before the OSDCloud WinPE opens.
        Initialize-WinpeStartupWifi

        Write-WinpeStartupStatus -Status INFO -Stage 'Shell' -Message 'Opening maintenance console minimized'
        Start-Process -FilePath 'powershell.exe' -ArgumentList '-NoLogo', '-WindowStyle', 'Minimized'
        $startupTimer.Stop()
        Write-WinpeStartupStatus -Status PASS -Stage 'WinPE' -Message ('Initialization finished ({0:N1}s)' -f $startupTimer.Elapsed.TotalSeconds)
    }

    end {
        if ($skipExecution) { return }
        Write-Verbose 'Initialize-WinpeStartupMain: Complete'
    }
}

function Invoke-WinpeStartupDhcpRenew {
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
        Write-WinpeStartupStatus -Status WAIT -Stage 'DHCP' -Message "Renewing leases (up to ${TimeoutSeconds}s)"
        $process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\ipconfig.exe') `
            -ArgumentList '/renew' -WindowStyle Hidden -PassThru -ErrorAction Stop

        if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
            Stop-Process -Id $process.Id -Force -ErrorAction Stop
            Write-WinpeStartupStatus -Status WARN -Stage 'DHCP' -Message "Renew timed out after ${TimeoutSeconds}s; continuing"
            return $false
        }

        if ($process.ExitCode -ne 0) {
            Write-WinpeStartupStatus -Status WARN -Stage 'DHCP' -Message "Renew failed (exit $($process.ExitCode)); continuing startup"
            return $false
        }

        Write-WinpeStartupStatus -Status PASS -Stage 'DHCP' -Message ('Lease renewal finished ({0:N1}s)' -f $timer.Elapsed.TotalSeconds)
        return $true
    }
    catch {
        Write-Warning "Invoke-WinpeStartupDhcpRenew: $($_.Exception.Message)"
        Write-WinpeStartupStatus -Status WARN -Stage 'DHCP' -Message 'Renew failed; continuing startup'
        return $false
    }
    finally {
        $timer.Stop()
        if ($process) { $process.Dispose() }
    }
}
