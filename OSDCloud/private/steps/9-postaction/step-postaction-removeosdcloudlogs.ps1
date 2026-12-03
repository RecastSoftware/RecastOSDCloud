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
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Stopping transcript"
        try {
            $null = Stop-Transcript -ErrorAction Stop
        }
        catch {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] No active transcript: $($_.Exception.Message)"
        }

        $ProgressPhase = 'Checking for the OSDCloud log directory'
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Checking for OSDCloud logs:"
        Write-Host -ForegroundColor DarkGray "  $LogsPath"
        if (Test-Path -LiteralPath $LogsPath -PathType Container -ErrorAction Stop) {
            $LogFileCount = @(Get-ChildItem -LiteralPath $LogsPath -File -Recurse -Force -ErrorAction SilentlyContinue).Count
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Removing $LogFileCount log file(s)"
            $ProgressPhase = 'Removing the OSDCloud log directory'
            Remove-Item -LiteralPath $LogsPath -Recurse -Force -ErrorAction Stop
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] OSDCloud logs removed"
        }
        else {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] No OSDCloud logs to remove"
        }
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] Log cleanup failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
