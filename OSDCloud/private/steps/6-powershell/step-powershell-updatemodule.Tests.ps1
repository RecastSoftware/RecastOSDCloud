BeforeAll {
    . "$PSScriptRoot\step-powershell-updatemodule.ps1"
}

Describe 'step-powershell-updatemodule repository selection' {
    BeforeEach {
        $script:repositories = @('PSGallery', 'PSGalleryPE')
        $script:versions = @{}
        $script:lookupFailure = $null
        $script:saveFailure = $null
        Mock Write-Host {}
        Mock Write-Warning {}
        Mock Invoke-WebRequest { [pscustomobject]@{ StatusCode = 200 } }
        Mock Test-Path { $true }
        Mock Get-ChildItem { [pscustomobject]@{ Name = 'PackageManagement' } }
        Mock Get-PSRepository {
            foreach ($repositoryName in $script:repositories) {
                [pscustomobject]@{ Name = $repositoryName }
            }
        }
        Mock Find-Module {
            $repositoryName = @($Repository)[0]
            if ($repositoryName -eq $script:lookupFailure) {
                throw "Repository $repositoryName is unavailable"
            }
            if ($script:versions.ContainsKey($repositoryName)) {
                [pscustomobject]@{
                    Name       = $Name
                    Version    = [version]$script:versions[$repositoryName]
                    Repository = $repositoryName
                }
            }
            else {
                Write-Error -Message 'No module found' -ErrorId 'NoMatchFoundForCriteria' -ErrorAction Stop
            }
        }
        Mock Save-Module {
            if ($script:saveFailure) {
                throw $script:saveFailure
            }
        }
    }

    It 'saves the newest version from PSGalleryPE' {
        $script:versions = @{ PSGallery = '2.9'; PSGalleryPE = '2.10' }

        step-powershell-updatemodule

        Should -Invoke Save-Module -Times 1 -Exactly -ParameterFilter {
            $Name -eq 'PackageManagement' -and $Repository -eq 'PSGalleryPE' -and $RequiredVersion -eq '2.10'
        }
    }

    It 'saves the newer Gallery version instead of an older PSGalleryPE version' {
        $script:versions = @{ PSGallery = '2.10'; PSGalleryPE = '2.9' }

        step-powershell-updatemodule

        Should -Invoke Save-Module -Times 1 -Exactly -ParameterFilter {
            $Repository -eq 'PSGallery' -and $RequiredVersion -eq '2.10'
        }
    }

    It 'prefers PSGalleryPE when the newest versions match' {
        $script:versions = @{ PSGallery = '2.10'; PSGalleryPE = '2.10' }

        step-powershell-updatemodule

        Should -Invoke Save-Module -Times 1 -Exactly -ParameterFilter {
            $Repository -eq 'PSGalleryPE' -and $RequiredVersion -eq '2.10'
        }
    }

    It 'uses PSGallery when PSGalleryPE is not registered' {
        $script:repositories = @('PSGallery')
        $script:versions = @{ PSGallery = '2.10' }

        step-powershell-updatemodule

        Should -Invoke Save-Module -Times 1 -Exactly -ParameterFilter {
            $Repository -eq 'PSGallery' -and $RequiredVersion -eq '2.10'
        }
    }

    It 'selects a newer version from another registered repository' {
        $script:repositories = @('PSGallery', 'PSGalleryPE', 'Contoso')
        $script:versions = @{ PSGallery = '2.10'; PSGalleryPE = '2.10'; Contoso = '3.0' }

        step-powershell-updatemodule

        Should -Invoke Save-Module -Times 1 -Exactly -ParameterFilter {
            $Repository -eq 'Contoso' -and $RequiredVersion -eq '3.0'
        }
    }

    It 'updates from a private repository without probing PowerShell Gallery' {
        $script:repositories = @('Contoso')
        $script:versions = @{ Contoso = '3.0' }
        Mock Invoke-WebRequest { throw 'PowerShell Gallery is unavailable' }

        step-powershell-updatemodule

        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
        Should -Invoke Save-Module -Times 1 -Exactly -ParameterFilter {
            $Repository -eq 'Contoso' -and $RequiredVersion -eq '3.0'
        }
    }

    It 'uses the matching repository when the other has no matching module' {
        $script:versions = @{ PSGalleryPE = '2.10' }

        step-powershell-updatemodule

        Should -Invoke Save-Module -Times 1 -Exactly -ParameterFilter {
            $Repository -eq 'PSGalleryPE' -and $RequiredVersion -eq '2.10'
        }
    }

    It 'skips a module absent from all repositories' {
        step-powershell-updatemodule

        Should -Invoke Save-Module -Times 0 -Exactly
        Should -Invoke Write-Warning -Times 0 -Exactly
    }

    It 'reports repository failures instead of selecting an unverified version' {
        $script:versions = @{ PSGallery = '2.10' }
        $script:lookupFailure = 'PSGalleryPE'

        step-powershell-updatemodule

        Should -Invoke Save-Module -Times 0 -Exactly
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter {
            $Message -like '*PSGalleryPE is unavailable*'
        }
    }

    It 'reports the underlying save error' {
        $script:versions = @{ PSGallery = '2.10' }
        $script:repositories = @('PSGallery')
        $script:saveFailure = 'Download failed'

        step-powershell-updatemodule

        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter {
            $Message -like '*Download failed*'
        }
    }
}
