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
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] No restart requested"
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
            return
        }

        $DelaySeconds = 30
        Write-Host -ForegroundColor Yellow "[$(Get-Date -format s)] OSDCloud complete. Restarting in $DelaySeconds seconds."
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Press Ctrl+C to cancel"
        $ProgressPhase = "Waiting $DelaySeconds seconds before restart"
        Start-Sleep -Seconds $DelaySeconds -ErrorAction Stop

        $ProgressPhase = 'Restarting the computer'
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Restarting"
        Restart-Computer -ErrorAction Stop
    }
    catch {
        Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] Restart failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
