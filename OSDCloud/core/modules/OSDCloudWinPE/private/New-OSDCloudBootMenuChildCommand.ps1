function New-OSDCloudBootMenuChildCommand {
    <#
    .SYNOPSIS
        Creates a module-aware child PowerShell command
    .DESCRIPTION
        Prioritizes the child PowerShell installation's built-in modules over
        inherited module paths, then imports this BootMenu manifest before running
        commands. Private utility commands execute in the imported module scope.
        When a status path is supplied, unhandled failures are recorded there.
        NoExit leaves the console available after a failure while still recording
        its original result for the parent process.
    .PARAMETER Command
        PowerShell text to execute after importing BootMenu.
    .PARAMETER Private
        Runs the command in BootMenu's private module scope.
    .PARAMETER StatusPath
        Writes an unhandled-failure status to this path before the child continues
        or exits.
    .PARAMETER NoExit
        Leaves the child PowerShell console open after command completion.
    .EXAMPLE
        PS> New-OSDCloudBootMenuChildCommand -Command 'Show-WinpeStartupIpconfig' -Private

        Returns child script text without executing it.
    .INPUTS
        None. This function does not accept pipeline input.
    .OUTPUTS
        System.String. Child PowerShell script text.
    .NOTES
        Author:  David Segura
        Company: Recast Software
        Version: 1.0.0
        Date:    2026-11-04
    #>
    [CmdletBinding()]
    [OutputType([string])]
    param (
        [Parameter(Mandatory)]
        [string]$Command,
        [switch]$Private,
        [string]$StatusPath,
        [switch]$NoExit
    )

    $Error.Clear()
    Write-Verbose "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Creating child command"
    $manifestPath = $script:OSDCloudBootMenuModulePath.Replace("'", "''")
    $escapedStatusPath = if ($StatusPath) { $StatusPath.Replace("'", "''") }
    $writeFailure = if ($escapedStatusPath) {
        "[IO.File]::WriteAllText('$escapedStatusPath', '1')"
    }
    $exitFailure = if ($NoExit) { '' } else { 'exit 1' }
    $body = if ($Private) { "& `$bootMenuModule {`r`n$Command`r`n}" } else { $Command }
    return @"
try {
`$env:PSModulePath = [IO.Path]::Combine(`$PSHOME, 'Modules') + [IO.Path]::PathSeparator + `$env:PSModulePath
`$bootMenuModule = Import-Module -Name '$manifestPath' -PassThru -ErrorAction Stop
$body
}
catch {
Write-Error -ErrorRecord `$_
if ('$escapedStatusPath') {
    try { $writeFailure }
    catch { Write-Error -ErrorRecord `$_; exit 1 }
}
$exitFailure
}
"@
}
