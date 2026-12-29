function Deploy-OSDCloudGUI {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $false,
            Position = 0,
            ValueFromPipelineByPropertyName = $true)]
        [Alias('Name')]
        [System.String]
        $WorkflowName = 'default'
    )
    #=================================================
    # Initialize OSDCloudWorkflow
    Initialize-DeployOSDCloud -WorkflowName $WorkflowName
    #=================================================
    # Prevents the workflow from starting unless the Start button is clicked in the GUI
    $global:OSDCloudDeploy.TimeStart = $null
    #=================================================
    # OSDCloudWorkflowUI
    Invoke-OSDCloudWorkflowUI -WorkflowName $WorkflowName
    #=================================================
    # Ensure workflow frontend is triggered before invoking workflow
    if ($null -ne $global:OSDCloudDeploy.TimeStart) {
        Write-OSDCloudStatus -Status HEADING -Message "Starting the OSDCloud workflow: $WorkflowName" -Detail ($global:OSDCloudDeploy | Out-String)
        try {
            Invoke-OSDCloudWorkflowTask
        }
        catch {
            # The warning stream is how callers detect a failure here.
            Write-OSDCloudStatus -Status FAIL -Message "The OSDCloud workflow '$WorkflowName' failed: $_" -LogOnly
            Write-Warning "The OSDCloud workflow '$WorkflowName' failed: $_"
            break
        }
    }
    else {
        Write-OSDCloudStatus -Status WARN -Message "The OSDCloud workflow was not started: $WorkflowName"
    }
    #=================================================
}
