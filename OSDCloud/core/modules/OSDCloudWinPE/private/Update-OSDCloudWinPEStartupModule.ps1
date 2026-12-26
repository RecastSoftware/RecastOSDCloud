<#
.SYNOPSIS
    Updates a PowerShell module from the PowerShell Gallery.

.DESCRIPTION
    Installs the latest version of a specified PowerShell module by using
    Install-Module with AllUsers scope, then imports the module with Force.
    A short countdown is displayed before installation begins.

.PARAMETER Name
    Specifies the module name to install or update.

.EXAMPLE
    Update-OSDCloudWinPEStartupModule -Name OSDCloud

    Installs or updates the OSDCloud module and imports it.

.EXAMPLE
    Update-OSDCloudWinPEStartupModule -Name PSDiskPart

    Installs or updates the PSDiskPart module after the countdown.

.OUTPUTS
    System.Void

.NOTES
    This function is intended for WinpeStartup workflows.
    Installation uses AllUsers scope, Force, and SkipPublisherCheck.
#>
function Update-OSDCloudWinPEStartupModule {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true)]
        [System.String]
        $Name
    )
    #=================================================
    $Error.Clear()
    $host.ui.RawUI.WindowTitle = "[$(Get-Date -format s)] OSDCloud - Update PowerShell Module: $Name (close this window to cancel)"
    #=================================================
    Write-OSDCloudWinPEStartupStatus -Status HEADING -Stage 'Modules' -Message "Updating PowerShell module: $Name"
    Write-OSDCloudWinPEStartupStatus -Status WAIT -Stage 'Modules' -Message 'Starting in 10 seconds; close this window to cancel'
    Start-Sleep -Seconds 10
    Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Modules' -Message 'Installing for all users'
    Install-Module $Name -Scope AllUsers -Force -SkipPublisherCheck -ErrorAction Stop
    Import-Module $Name -Force -ErrorAction Stop
    Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Modules' -Message "Installed: $Name"
    #=================================================
    Write-Verbose "[$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
