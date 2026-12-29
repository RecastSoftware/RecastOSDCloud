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
        Write-OSDCloudStatus -Status INFO -Message "Testing PowerShell Gallery: $GalleryUrl" -LogOnly
        $WebRequest = Invoke-WebRequest -Uri $GalleryUrl -UseBasicParsing -Method Head -ErrorAction Stop
        if ($WebRequest.StatusCode -ne 200) {
            Write-OSDCloudStatus -Status INFO -Message "Module updates skipped: PowerShell Gallery returned HTTP $($WebRequest.StatusCode)"
            return
        }
        Write-OSDCloudStatus -Status PASS -Message 'PowerShell Gallery is available'

        $PowerShellSavePath = 'C:\Program Files\WindowsPowerShell'
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] PowerShellSavePath: $PowerShellSavePath"
        foreach ($DirectoryName in @('Configuration', 'Modules', 'Scripts')) {
            $DirectoryPath = Join-Path $PowerShellSavePath $DirectoryName
            $ProgressPhase = "Preparing PowerShell $DirectoryName directory"
            if (-not (Test-Path -LiteralPath $DirectoryPath -PathType Container -ErrorAction Stop)) {
                Write-OSDCloudStatus -Status INFO -Message "Creating directory: $DirectoryPath" -LogOnly
                New-Item -Path $DirectoryPath -ItemType Directory -Force -ErrorAction Stop | Out-Null
            }
        }

        $ModulesPath = Join-Path $PowerShellSavePath 'Modules'
        $ProgressPhase = 'Finding locally installed PowerShell modules'
        Write-OSDCloudStatus -Status INFO -Message "Finding installed modules: $ModulesPath" -LogOnly
        $ExistingModules = @(Get-ChildItem -LiteralPath $ModulesPath -Directory -ErrorAction Stop | Select-Object -ExpandProperty Name)
        if ($ExistingModules.Count -eq 0) {
            Write-OSDCloudStatus -Status INFO -Message 'No modules to update'
            return
        }
        Write-OSDCloudStatus -Status INFO -Message "PowerShell modules to check: $($ExistingModules.Count)"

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
                    Write-OSDCloudStatus -Status INFO -Message "Skipped: $Name was not found in a registered repository"
                    continue
                }

                $SelectedModule = $Candidates | Sort-Object -Property `
                    @{ Expression = { [version]$_.Version }; Descending = $true }, `
                    @{ Expression = { $_.Repository -eq 'PSGalleryPE' }; Descending = $true }, `
                    @{ Expression = { $_.Repository }; Descending = $false } |
                    Select-Object -First 1
                $ProgressPhase = "Saving PowerShell module '$Name'"
                Write-OSDCloudStatus -Status INFO -Message "Saving PowerShell module: $Name $($SelectedModule.Version)" -Detail "From '$($SelectedModule.Repository)' to $ModulesPath"
                Save-Module -Name $Name -RequiredVersion $SelectedModule.Version.ToString() -Repository $SelectedModule.Repository -Path $ModulesPath -Force -ErrorAction Stop
            }
            catch {
                $FailedModules++
                Write-OSDCloudStatus -Status WARN -Message "Could not update module '$Name' during '$ProgressPhase': $($_.Exception.Message)"
            }
        }
        if ($FailedModules -gt 0) {
            Write-OSDCloudStatus -Status WARN -Message "PowerShell module updates finished with $FailedModules failure(s)"
        }
        else {
            Write-OSDCloudStatus -Status PASS -Message 'PowerShell modules updated'
        }
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-OSDCloudStatus -Status FAIL -Message "Module update failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
