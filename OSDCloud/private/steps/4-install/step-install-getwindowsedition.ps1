function step-install-getwindowsedition {
    [CmdletBinding()]
    param ()
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
    #=================================================
    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Running Get-WindowsEdition against offline path C:\."
        $WindowsEdition = (Get-WindowsEdition -Path 'C:\' -ErrorAction Stop | Out-String).Trim()
        Write-OSDCloudStatus -Status PASS -Message "Windows edition: $((($WindowsEdition -split '\r?\n')[0] -replace '^\s*Edition\s*:\s*', '').Trim())" -Detail $WindowsEdition
        $global:OSDCloudWorkflowInvoke.WindowsEdition = $WindowsEdition
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] WindowsEdition stored in workflow state."
    }
    catch {
        Write-OSDCloudStatus -Status WARN -Message "Windows edition could not be read; deployment continues: $_"
    }
    finally {
        $Error.Clear()
    }
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
