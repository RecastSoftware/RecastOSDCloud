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
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Starting OSDCloud workflow: $WorkflowName"
        $global:OSDCloudDeploy | Out-Host
        try {
            Invoke-OSDCloudWorkflowTask
        }
        catch {
            Write-Warning "Failed to invoke OSDCloud Workflow $WorkflowName $_"
            break
        }
    }
    else {
        Write-Host -ForegroundColor DarkCyan "[$(Get-Date -format s)] OSDCloud workflow was not started: $WorkflowName"
    }
    #=================================================
}
