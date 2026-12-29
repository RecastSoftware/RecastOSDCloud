function step-powershell-savemodule {
    [CmdletBinding()]
    param (
        $Name
    )
    #=================================================
    $Error.Clear()
    $ProgressPhase = 'Preparing to save the requested PowerShell module'

    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
        $Step = $global:OSDCloudCurrentStep
        if (-not $PSBoundParameters.ContainsKey('Name')) {
            $Name = $Step.parameters.name
        }
        if ([string]::IsNullOrWhiteSpace([string]$Name)) {
            Write-OSDCloudStatus -Status INFO -Message 'Skipping. No module name specified.'
            return
        }

        $PowerShellSavePath = 'C:\Program Files\WindowsPowerShell'
        $ModulesPath = Join-Path $PowerShellSavePath 'Modules'

        foreach ($DirectoryName in @('Configuration', 'Modules', 'Scripts')) {
            $DirectoryPath = Join-Path $PowerShellSavePath $DirectoryName
            $ProgressPhase = "Preparing PowerShell $DirectoryName directory"
            if (-not (Test-Path -LiteralPath $DirectoryPath -PathType Container -ErrorAction Stop)) {
                Write-OSDCloudStatus -Status INFO -Message "Creating directory: $DirectoryPath" -LogOnly
                New-Item -Path $DirectoryPath -ItemType Directory -Force -ErrorAction Stop | Out-Null
            }
            else {
            }
        }

        $ProgressPhase = "Saving PowerShell module '$Name'"
        Write-OSDCloudStatus -Status INFO -Message "Saving PowerShell module: $Name" -Detail $ModulesPath
        Save-Module -Name $Name -Path $ModulesPath -Force -ErrorAction Stop
        Write-OSDCloudStatus -Status PASS -Message "PowerShell module saved: $Name"
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-OSDCloudStatus -Status FAIL -Message "Saving module failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
