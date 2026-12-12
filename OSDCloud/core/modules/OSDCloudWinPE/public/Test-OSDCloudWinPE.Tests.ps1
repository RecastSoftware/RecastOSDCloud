BeforeAll {
    . "$PSScriptRoot\Test-OSDCloudWinPE.ps1"
    function Get-OSDCloudWinPEProfileCandidates { }
    function Show-OSDCloudWinPEProfileWindow { param ($Profiles, [switch]$TestMode, [switch]$WifiAvailable, [switch]$NetworkConnected) }
    function Test-OSDCloudWinPEStartupWifiAvailable { $false }
    function Test-OSDCloudWinPEStartupNetworkConnected { $true }
}

Describe 'Test-OSDCloudWinPE' {
    It 'shows a single discovered profile in test mode and returns the selection' {
        $candidate = [pscustomobject]@{ Index = 0; Id = '11111111-1111-1111-1111-111111111111'; Profile = 'Menu'; Path = 'C:\OSDCloud\core\osdcloudwinpe-profiles\menu\osdcloudwinpeprofile.json'; AssetPath = 'C:\OSDCloud\core\osdcloudwinpe-profiles\menu' }
        Mock Get-OSDCloudWinPEProfileCandidates { $candidate }
        Mock Show-OSDCloudWinPEProfileWindow { $Profiles[0] }

        $result = Test-OSDCloudWinPE

        $result.Profile | Should -Be 'Menu'
        $result.Index | Should -Be 1
        Should -Invoke Show-OSDCloudWinPEProfileWindow -Times 1 -Exactly -ParameterFilter { $TestMode -and @($Profiles).Count -eq 1 }
    }

    It 'shows sample profiles without discovery when requested' {
        Mock Get-OSDCloudWinPEProfileCandidates { throw 'should not be called' }
        Mock Show-OSDCloudWinPEProfileWindow { }

        Test-OSDCloudWinPE -SampleProfiles -WarningAction SilentlyContinue -ErrorVariable errors

        $errors | Should -BeNullOrEmpty
        Should -Invoke Get-OSDCloudWinPEProfileCandidates -Times 0 -Exactly
        Should -Invoke Show-OSDCloudWinPEProfileWindow -Times 1 -Exactly -ParameterFilter {
            $TestMode -and @($Profiles).Count -eq 3 -and @($Profiles | Where-Object { $_.Profile -notlike 'Sample:*' }).Count -eq 0 -and
            (@($Profiles.Index) -join ',') -eq '1,2,3' -and
            @($Profiles | Where-Object { $_.Path -notlike 'X:\OSDCloud\core\osdcloudwinpe-profiles\sample-*\osdcloudwinpeprofile.json' }).Count -eq 0
        }
    }

    It 'falls back to sample profiles with a warning when discovery fails' {
        Mock Get-OSDCloudWinPEProfileCandidates { throw 'Invalid profile' }
        Mock Show-OSDCloudWinPEProfileWindow { }

        Test-OSDCloudWinPE -WarningVariable warnings -WarningAction SilentlyContinue

        ($warnings -join ' ') | Should -BeLike '*Profile discovery failed*Invalid profile*'
        Should -Invoke Show-OSDCloudWinPEProfileWindow -Times 1 -Exactly -ParameterFilter { @($Profiles).Count -eq 3 }
    }

    It 'falls back to sample profiles when none are found' {
        Mock Get-OSDCloudWinPEProfileCandidates { }
        Mock Show-OSDCloudWinPEProfileWindow { }

        Test-OSDCloudWinPE -WarningVariable warnings -WarningAction SilentlyContinue

        ($warnings -join ' ') | Should -BeLike '*No OSDCloud WinPE profiles were found*'
        Should -Invoke Show-OSDCloudWinPEProfileWindow -Times 1 -Exactly -ParameterFilter { @($Profiles).Count -eq 3 }
    }

    It 'returns nothing and warns when the window is cancelled' {
        Mock Get-OSDCloudWinPEProfileCandidates { }
        Mock Show-OSDCloudWinPEProfileWindow { }

        $result = Test-OSDCloudWinPE -SampleProfiles -WarningVariable warnings -WarningAction SilentlyContinue

        $result | Should -BeNullOrEmpty
        ($warnings -join ' ') | Should -BeLike '*cancelled*'
    }
}
