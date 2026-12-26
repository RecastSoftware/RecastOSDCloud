<#
.SYNOPSIS
    Displays IP configuration details in WinPE.

.DESCRIPTION
    Runs ipconfig /all to display network adapter and addressing details.
    This function is typically used during WinpeStartup troubleshooting.

.EXAMPLE
    Show-OSDCloudWinPEStartupIpconfig

    Displays full adapter and IP configuration details.

.OUTPUTS
    System.Void

.NOTES
    This function is intended for WinPE diagnostics.
    Output is provided by the native ipconfig utility.

.LINK
    ipconfig
#>
function Show-OSDCloudWinPEStartupIpconfig {
    [CmdletBinding()]
    param ()
    #=================================================
    $Error.Clear()
    $host.ui.RawUI.WindowTitle = "[$(Get-Date -format s)] OSDCloud - IPConfig - Network Configuration"
    #=================================================
    Write-OSDCloudWinPEStartupStatus -Status HEADING -Stage 'IPConfig' -Message 'IP configuration (ipconfig /all)'
    ipconfig /all
    #=================================================
    Write-Verbose "[$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
