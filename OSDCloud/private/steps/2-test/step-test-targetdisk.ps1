<#
.SYNOPSIS
Validates that OSDCloud detected a local deployment disk.

.DESCRIPTION
Checks $global:OSDCloudWorkflowInvoke.DeploymentDisk before destructive preinstall steps run.
When a fixed local disk is detected, the step writes an informational success
message and allows the workflow to continue. When no fixed local disk is detected,
the step warns that WinPE may require additional storage, SCSI, or RAID drivers,
then waits so the user can cancel the deployment.

.EXAMPLE
step-test-targetdisk

Validates that a fixed local disk is available for the workflow.

.NOTES
Internal workflow step used by OSDCloud deployment tasks.

.OUTPUTS
None. This function does not return objects.
#>
function step-test-targetdisk {
    [CmdletBinding()]
    param ()
    #=================================================
    $Error.Clear()
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DeploymentDisk: $($global:OSDCloudWorkflowInvoke.DeploymentDisk | Out-String)"

    if ($global:OSDCloudWorkflowInvoke.DeploymentDisk) {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DeploymentDisk was detected. Continuing."
        Write-OSDCloudStatus -Status PASS -Message 'A local disk was detected'
    }
    else {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DeploymentDisk was not detected. Stopping workflow for user intervention."
        Write-OSDCloudStatus -Status FAIL -Message 'No local disk was detected'
        Write-OSDCloudStatus -Status INFO -Message 'WinPE may need additional disk, SCSI or RAID drivers'
        Write-OSDCloudStatus -Status INFO -Message 'Press Ctrl+C to exit OSDCloud'
        Start-Sleep -Seconds 86400
        exit
    }
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
