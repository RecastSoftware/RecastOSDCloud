function step-postaction-restartcomputer {
    [CmdletBinding()]
    param ()
    #=================================================
    $Error.Clear()
    $ProgressPhase = 'Checking whether a restart was requested'

    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
        $Step = $global:OSDCloudCurrentStep
        $RestartRequested = [bool]$global:OSDCloudWorkflowInvoke.WinpeRestart
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] WinpeRestart: $RestartRequested"

        if (-not $RestartRequested) {
            Write-OSDCloudStatus -Status INFO -Message 'No restart requested'
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
            return
        }

        $DelaySeconds = 30
        Write-OSDCloudStatus -Status INFO -Message "Restarting in $DelaySeconds seconds. Press Ctrl+C to cancel."
        $ProgressPhase = "Waiting $DelaySeconds seconds before restart"
        Start-Sleep -Seconds $DelaySeconds -ErrorAction Stop

        $ProgressPhase = 'Restarting the computer'
        Write-OSDCloudStatus -Status INFO -Message 'Restarting'
        Restart-Computer -ErrorAction Stop
    }
    catch {
        Write-OSDCloudStatus -Status FAIL -Message "Restart failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
