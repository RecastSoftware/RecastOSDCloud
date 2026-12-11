#requires -Version 5.1

function Initialize-WinpeStartupMain {
    <#
    .SYNOPSIS
        Runs wpeinit and wpeutil to initialize the WinPE environment

    .DESCRIPTION
        Executes wpeinit.exe for hardware initialization, then runs
        wpeutil DisableFirewall and wpeutil UpdateBootInfo. This is the
        PowerShell equivalent of the wpeinit/wpeutil block in
        startnet.cmd / ReStartnet.cmd. During Initialize network, renews the
        DHCP lease and then connects with Wi-Fi profiles in the boot image
        (Initialize-WinpeStartupWifi) before the BootMenu opens.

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
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Initialize WinPE"
        # Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Initialize wpeutil"
        Write-Verbose 'Running wpeinit.exe'
        Invoke-WpeInit
        Start-Sleep -Seconds 2 # Wait for wpeinit to complete before running wpeutil commands

        Write-Verbose 'Running wpeutil DisableFirewall'
        Invoke-WpeUtil -Command 'DisableFirewall'
        Start-Sleep -Seconds 2 # Wait for wpeutil DisableFirewall to complete before running wpeutil UpdateBootInfo

        Write-Verbose 'Running wpeutil UpdateBootInfo'
        Invoke-WpeUtil -Command 'UpdateBootInfo'
        Start-Sleep -Seconds 2 # Wait for wpeutil UpdateBootInfo to complete before proceeding

        # Reassign USB drive letters to the next available letter starting at H.
        Write-Verbose 'Running Set-WinpeStartupUSBDriveLetter'
        Set-WinpeStartupUSBDriveLetter
        Start-Sleep -Seconds 2 # Wait for Set-WinpeStartupUSBDriveLetter to complete before proceeding

        Write-Verbose 'Running wpeutil UpdateBootInfo'
        Invoke-WpeUtil -Command 'UpdateBootInfo'
        Start-Sleep -Seconds 2 # Wait for wpeutil UpdateBootInfo to complete before proceeding

        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Initialize network"
        ipconfig /release | Out-Null
        ipconfig /renew  | Out-Null

        # Connect with Wi-Fi profiles in the boot image before the BootMenu opens.
        Initialize-WinpeStartupWifi

        # Open a new powershell session minimized with no logo
        Start-Process -FilePath 'powershell.exe' -ArgumentList '-NoLogo', '-WindowStyle', 'Minimized'
    }

    end {
        if ($skipExecution) { return }
        Write-Verbose 'Initialize-WinpeStartupMain: Complete'
    }
}
