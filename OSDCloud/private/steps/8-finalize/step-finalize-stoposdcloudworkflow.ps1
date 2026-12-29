function step-finalize-stoposdcloudworkflow {
    [CmdletBinding()]
    param ()
    #=================================================
    $Error.Clear()
    $ProgressPhase = 'Finalizing OSDCloud workflow timing'

    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
        $global:OSDCloudWorkflowInvoke.TimeEnd = Get-Date
        if ($global:OSDCloudWorkflowInvoke.TimeStart) {
            $global:OSDCloudWorkflowInvoke.TimeSpan = New-TimeSpan -Start $global:OSDCloudWorkflowInvoke.TimeStart -End $global:OSDCloudWorkflowInvoke.TimeEnd
            $ElapsedTime = $global:OSDCloudWorkflowInvoke.TimeSpan.ToString("mm' minutes 'ss' seconds'")
            Write-OSDCloudStatus -Status PASS -Message "Deployment time: $ElapsedTime"
        }
        else {
            $ElapsedTime = 'Unavailable (workflow start time was not recorded)'
            Write-OSDCloudStatus -Status INFO -Message 'Deployment time is not available: the start time was not recorded'
        }
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] TimeStart: $($global:OSDCloudWorkflowInvoke.TimeStart); TimeEnd: $($global:OSDCloudWorkflowInvoke.TimeEnd); TimeSpan: $($global:OSDCloudWorkflowInvoke.TimeSpan)"

        $WorkflowSnapshotPath = 'C:\Windows\Temp\osdcloud-logs\OSDCloudWorkflowInvoke.json'
        $ProgressPhase = 'Saving the workflow invocation snapshot'
        Write-OSDCloudStatus -Status INFO -Message 'Saving workflow snapshot' -LogOnly -Detail $WorkflowSnapshotPath
        try {
            $global:OSDCloudWorkflowInvoke |
                ConvertTo-Json -ErrorAction Stop |
                Out-File -FilePath $WorkflowSnapshotPath -Encoding utf8 -Width 2000 -Force -ErrorAction Stop
        }
        catch {
            Write-OSDCloudStatus -Status FAIL -Message "Could not save workflow snapshot: $($_.Exception.Message)"
        }
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-OSDCloudStatus -Status FAIL -Message "Workflow finalization failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
