function step-postaction-removeosdcloudtemp {
    [CmdletBinding()]
    param ()
    #=================================================
    $Error.Clear()
    $ProgressPhase = 'Checking for the OSDCloud temporary directory'

    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
        $Step = $global:OSDCloudCurrentStep
        $Path = 'C:\Windows\Temp\osdcloud'
        Write-OSDCloudStatus -Status INFO -Message 'Checking for temporary files' -LogOnly -Detail $Path

        if (Test-Path -LiteralPath $Path -PathType Container -ErrorAction Stop) {
            $FileCount = @(Get-ChildItem -LiteralPath $Path -File -Recurse -Force -ErrorAction SilentlyContinue).Count
            Write-OSDCloudStatus -Status INFO -Message "Removing $FileCount temporary file(s)" -LogOnly
            $ProgressPhase = 'Removing the OSDCloud temporary directory'
            Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop
            Write-OSDCloudStatus -Status PASS -Message "Temporary files removed: $FileCount files"
        }
        else {
            Write-OSDCloudStatus -Status INFO -Message 'No temporary files to remove'
        }
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-OSDCloudStatus -Status FAIL -Message "Temporary file cleanup failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
