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
            Write-OSDCloudStatus -Status INFO -Message 'No shutdown requested'
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
            return
        }

        $DelaySeconds = 30
        Write-OSDCloudStatus -Status INFO -Message "Shutting down in $DelaySeconds seconds. Press Ctrl+C to cancel."
        $ProgressPhase = "Waiting $DelaySeconds seconds before shutdown"
        Start-Sleep -Seconds $DelaySeconds -ErrorAction Stop

        $ProgressPhase = 'Shutting down the computer'
        Write-OSDCloudStatus -Status INFO -Message 'Shutting down'
        Stop-Computer -ErrorAction Stop
    }
    catch {
        Write-OSDCloudStatus -Status FAIL -Message "Shutdown failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
