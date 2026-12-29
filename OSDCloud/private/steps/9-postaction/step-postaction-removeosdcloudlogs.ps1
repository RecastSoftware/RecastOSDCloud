function step-postaction-removeosdcloudlogs {
    [CmdletBinding()]
    param ()
    #=================================================
    $Error.Clear()
    $ProgressPhase = 'Preparing to remove OSDCloud logs'

    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
        $Step = $global:OSDCloudCurrentStep
        $LogsPath = 'C:\Windows\Temp\osdcloud-logs'

        $ProgressPhase = 'Stopping the PowerShell transcript'
        Write-OSDCloudStatus -Status INFO -Message 'Stopping transcript' -LogOnly
        try {
            $null = Stop-Transcript -ErrorAction Stop
        }
        catch {
            Write-OSDCloudStatus -Status INFO -Message "No active transcript: $($_.Exception.Message)" -LogOnly
        }

        $ProgressPhase = 'Checking for the OSDCloud log directory'
        Write-OSDCloudStatus -Status INFO -Message 'Checking for OSDCloud logs' -LogOnly -Detail $LogsPath
        if (Test-Path -LiteralPath $LogsPath -PathType Container -ErrorAction Stop) {
            $LogFileCount = @(Get-ChildItem -LiteralPath $LogsPath -File -Recurse -Force -ErrorAction SilentlyContinue).Count
            Write-OSDCloudStatus -Status INFO -Message "Removing $LogFileCount log file(s)" -LogOnly
            $ProgressPhase = 'Removing the OSDCloud log directory'
            Remove-Item -LiteralPath $LogsPath -Recurse -Force -ErrorAction Stop
            Write-OSDCloudStatus -Status PASS -Message "OSDCloud logs removed: $LogFileCount files"
        }
        else {
            Write-OSDCloudStatus -Status INFO -Message 'No OSDCloud logs to remove'
        }
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-OSDCloudStatus -Status FAIL -Message "Log cleanup failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
