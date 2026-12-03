function step-postaction-stopcomputer {
    [CmdletBinding()]
    param ()
    #=================================================
    $Error.Clear()
    $ProgressPhase = 'Checking whether shutdown was requested'

    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
        $CurrentStep = $global:OSDCloudCurrentStep
        $ShutdownRequested = [bool]$global:OSDCloudWorkflowInvoke.WinpeShutdown
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Step: $($CurrentStep.name); WinpeShutdown: $ShutdownRequested"

        if (-not $ShutdownRequested) {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] No shutdown requested"
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
            return
        }

        $DelaySeconds = 30
        Write-Host -ForegroundColor Yellow "[$(Get-Date -format s)] OSDCloud complete. Shutting down in $DelaySeconds seconds."
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Press Ctrl+C to cancel"
        $ProgressPhase = "Waiting $DelaySeconds seconds before shutdown"
        Start-Sleep -Seconds $DelaySeconds -ErrorAction Stop

        $ProgressPhase = 'Shutting down the computer'
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Shutting down"
        Stop-Computer -ErrorAction Stop
    }
    catch {
        Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] Shutdown failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
