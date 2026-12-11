BeforeAll {
    . "$PSScriptRoot\Write-WinpeStartupStatus.ps1"
    . "$PSScriptRoot\Test-OSDCloudInternetConnection.ps1"
}

Describe 'Test-OSDCloudInternetConnection' {
    It 'passes its bounded timeout to the HTTP request' {
        Mock Invoke-WebRequest { }

        Test-OSDCloudInternetConnection -Uri 'http://example.invalid/' -TimeoutSec 2 |
            Should -BeTrue

        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $TimeoutSec -eq 2 -and $Method -eq 'Head'
        }
    }

    It 'returns false when the bounded HTTP request fails' {
        Mock Invoke-WebRequest { throw 'Synthetic timeout' }

        Test-OSDCloudInternetConnection -Uri 'http://example.invalid/' -TimeoutSec 1 |
            Should -BeFalse
    }
}
