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
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping. No module name specified."
            return
        }

        $PowerShellSavePath = 'C:\Program Files\WindowsPowerShell'
        $ModulesPath = Join-Path $PowerShellSavePath 'Modules'

        foreach ($DirectoryName in @('Configuration', 'Modules', 'Scripts')) {
            $DirectoryPath = Join-Path $PowerShellSavePath $DirectoryName
            $ProgressPhase = "Preparing PowerShell $DirectoryName directory"
            if (-not (Test-Path -LiteralPath $DirectoryPath -PathType Container -ErrorAction Stop)) {
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Creating directory:"
                Write-Host -ForegroundColor DarkGray "  $DirectoryPath"
                New-Item -Path $DirectoryPath -ItemType Directory -Force -ErrorAction Stop | Out-Null
            }
            else {
            }
        }

        $ProgressPhase = "Saving PowerShell module '$Name'"
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Saving module '$Name' to:"
        Write-Host -ForegroundColor DarkGray "  $ModulesPath"
        Save-Module -Name $Name -Path $ModulesPath -Force -ErrorAction Stop
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Module '$Name' saved"
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] Saving module failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
