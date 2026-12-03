function step-powershell-updatemodule {
    [CmdletBinding()]
    param ()
    #=================================================
    $Error.Clear()
    $ProgressPhase = 'Checking PowerShell Gallery availability'

    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
        $Step = $global:OSDCloudCurrentStep
        $GalleryUrl = 'https://www.powershellgallery.com'
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Testing PowerShell Gallery: $GalleryUrl"
        $WebRequest = Invoke-WebRequest -Uri $GalleryUrl -UseBasicParsing -Method Head -ErrorAction Stop
        if ($WebRequest.StatusCode -ne 200) {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping module updates. PowerShell Gallery returned HTTP $($WebRequest.StatusCode)."
            return
        }
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] PowerShell Gallery is available"

        $PowerShellSavePath = 'C:\Program Files\WindowsPowerShell'
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] PowerShellSavePath: $PowerShellSavePath"
        foreach ($DirectoryName in @('Configuration', 'Modules', 'Scripts')) {
            $DirectoryPath = Join-Path $PowerShellSavePath $DirectoryName
            $ProgressPhase = "Preparing PowerShell $DirectoryName directory"
            if (-not (Test-Path -LiteralPath $DirectoryPath -PathType Container -ErrorAction Stop)) {
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Creating directory: $DirectoryPath"
                New-Item -Path $DirectoryPath -ItemType Directory -Force -ErrorAction Stop | Out-Null
            }
        }

        $ModulesPath = Join-Path $PowerShellSavePath 'Modules'
        $ProgressPhase = 'Finding locally installed PowerShell modules'
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Finding installed modules: $ModulesPath"
        $ExistingModules = @(Get-ChildItem -LiteralPath $ModulesPath -Directory -ErrorAction Stop | Select-Object -ExpandProperty Name)
        if ($ExistingModules.Count -eq 0) {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] No modules to update"
            return
        }
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Modules to check: $($ExistingModules.Count)"

        foreach ($Name in $ExistingModules) {
            $ProgressPhase = "Checking PowerShell Gallery for module '$Name'"
            try {
                $FindModule = Find-Module -Name $Name -ErrorAction Stop
                if ($null -eq $FindModule) {
                    Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping '$Name'. Not found in PowerShell Gallery."
                    continue
                }

                $ProgressPhase = "Saving PowerShell module '$Name'"
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Saving module '$Name' to:"
                Write-Host -ForegroundColor DarkGray "  $ModulesPath"
                Save-Module -Name $Name -Path $ModulesPath -Force -ErrorAction Stop
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Module '$Name' saved"
            }
            catch {
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Could not update module '$Name'"
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] $($_.Exception.Message)"
                # Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] [ERROR] Could not update module '$Name': $($_.Exception.Message)"
            }
        }
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Module updates complete"
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] Module update failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
