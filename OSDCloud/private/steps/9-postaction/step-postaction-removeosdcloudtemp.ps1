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
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Checking for temporary files:"
        Write-Host -ForegroundColor DarkGray "  $Path"

        if (Test-Path -LiteralPath $Path -PathType Container -ErrorAction Stop) {
            $FileCount = @(Get-ChildItem -LiteralPath $Path -File -Recurse -Force -ErrorAction SilentlyContinue).Count
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Removing $FileCount temporary file(s)"
            $ProgressPhase = 'Removing the OSDCloud temporary directory'
            Remove-Item -LiteralPath $Path -Recurse -Force -ErrorAction Stop
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Temporary files removed"
        }
        else {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] No temporary files to remove"
        }
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] Temporary file cleanup failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
