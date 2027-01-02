BeforeAll {
    . "$PSScriptRoot\..\core\Write-OSDCloudStatus.ps1"
    . "$PSScriptRoot\Update-OSDCoreDriverPackCatalogHP.ps1"
    $script:originalTemp = $env:TEMP
    $env:TEMP = $TestDrive
    $script:originalExpandAlias = Get-Alias -Name expand.exe -Scope Script -ErrorAction SilentlyContinue

    function script:Invoke-HPExpandStub {
        $global:LASTEXITCODE = 0
    }
    Set-Alias -Name expand.exe -Value Invoke-HPExpandStub -Scope Script -Force
}

AfterAll {
    $env:TEMP = $script:originalTemp
    Remove-Item Alias:script:expand.exe -ErrorAction SilentlyContinue
    Remove-Item Function:script:Invoke-HPExpandStub -ErrorAction SilentlyContinue
    if ($script:originalExpandAlias) {
        Set-Alias -Name expand.exe -Value $script:originalExpandAlias.Definition -Scope Script -Force
    }
}

Describe 'Update-OSDCoreDriverPackCatalogHP publication' {
    BeforeEach {
        Mock Test-Path { $true }
        Mock Remove-Item {}
        Mock Invoke-WebRequest {}
        Mock Get-Content { '<NewDataSet><HPClientDriverPackCatalog><Row /></HPClientDriverPackCatalog></NewDataSet>' }
        Mock Write-OSDCloudStatus {}
        Mock Copy-Item {
            Write-Error -Message 'Access denied'
        }
    }

    It 'stops on a non-terminating catalog publication error without reporting success' {
        { Update-OSDCoreDriverPackCatalogHP -LocalDriverPackCatalog 'hp.xml' } | Should -Throw -ExpectedMessage '*Access denied*'

        Should -Invoke Copy-Item -Times 1 -Exactly
        Should -Invoke Write-OSDCloudStatus -ParameterFilter {
            $Status -eq 'PASS'
        } -Times 0 -Exactly
    }
}
