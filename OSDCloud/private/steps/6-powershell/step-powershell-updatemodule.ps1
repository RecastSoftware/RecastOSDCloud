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

        $ProgressPhase = 'Finding registered PowerShell repositories'
        $Repositories = @(Get-PSRepository -ErrorAction Stop)
        if ($Repositories.Count -eq 0) {
            throw 'No PowerShell repositories are registered.'
        }

        $FailedModules = 0
        foreach ($Name in $ExistingModules) {
            $ProgressPhase = "Checking PowerShell repositories for module '$Name'"
            try {
                $Candidates = foreach ($Repository in $Repositories) {
                    $ProgressPhase = "Checking repository '$($Repository.Name)' for module '$Name'"
                    try {
                        Find-Module -Name $Name -Repository $Repository.Name -ErrorAction Stop
                    }
                    catch {
                        if ($_.FullyQualifiedErrorId -notmatch '^NoMatchFoundForCriteria(,|$)') {
                            throw
                        }
                    }
                }
                if (-not $Candidates) {
                    Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping '$Name'. Not found in registered repositories."
                    continue
                }

                $SelectedModule = $Candidates | Sort-Object -Property `
                    @{ Expression = { [version]$_.Version }; Descending = $true }, `
                    @{ Expression = { $_.Repository -eq 'PSGalleryPE' }; Descending = $true }, `
                    @{ Expression = { $_.Repository }; Descending = $false } |
                    Select-Object -First 1
                $ProgressPhase = "Saving PowerShell module '$Name'"
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Saving module '$Name' version $($SelectedModule.Version) from '$($SelectedModule.Repository)' to: $ModulesPath"
                Save-Module -Name $Name -RequiredVersion $SelectedModule.Version.ToString() -Repository $SelectedModule.Repository -Path $ModulesPath -Force -ErrorAction Stop
            }
            catch {
                $FailedModules++
                Write-Warning "[$($MyInvocation.MyCommand.Name)] Could not update module '$Name' during '$ProgressPhase': $($_.Exception.Message)"
            }
        }
        if ($FailedModules -gt 0) {
            Write-Warning "[$($MyInvocation.MyCommand.Name)] Module updates completed with $FailedModules failure(s)."
        }
        else {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Module updates complete"
        }
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] Module update failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
