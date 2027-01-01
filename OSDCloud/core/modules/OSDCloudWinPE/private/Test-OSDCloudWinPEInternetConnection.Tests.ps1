BeforeAll {
    . "$PSScriptRoot\Write-OSDCloudWinPEStartupStatus.ps1"
    . "$PSScriptRoot\Test-OSDCloudWinPEInternetConnection.ps1"
}

Describe 'Test-OSDCloudWinPEInternetConnection' {
    It 'passes its bounded timeout to the HTTP request' {
        Mock Invoke-WebRequest { }

        Test-OSDCloudWinPEInternetConnection -Uri 'http://example.invalid/' -TimeoutSec 2 |
            Should -BeTrue

        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $TimeoutSec -eq 2 -and $Method -eq 'Head'
        }
    }

    It 'returns false when the bounded HTTP request fails' {
        Mock Invoke-WebRequest { throw 'Synthetic timeout' }

        Test-OSDCloudWinPEInternetConnection -Uri 'http://example.invalid/' -TimeoutSec 1 |
            Should -BeFalse
    }
}
