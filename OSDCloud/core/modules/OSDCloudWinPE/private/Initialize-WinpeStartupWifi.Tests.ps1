BeforeAll {
    . "$PSScriptRoot\Initialize-WinpeStartupWifi.ps1"
    . "$PSScriptRoot\Write-WinpeStartupStatus.ps1"
    function Test-WinpeStartupWifiAvailable { param ([switch]$ShowReason) }
    function Test-WinpeStartupNetworkConnected { }
    function Import-WinpeStartupWifiProfiles { param ([switch]$Connect, [int]$TimeoutSeconds) }
}

Describe 'Initialize-WinpeStartupWifi' {
    BeforeEach {
        Mock Get-ChildItem { [pscustomobject]@{ FullName = 'X:\WinpeStartup\core\osdcloudboot\wifi-profiles\Office.xml' } }
        Mock Test-WinpeStartupWifiAvailable { $true }
        Mock Test-WinpeStartupNetworkConnected { $false }
        Mock Import-WinpeStartupWifiProfiles { [pscustomobject]@{ Found = 1; Imported = @('Office'); Connected = 'Office'; Cancelled = $false } }
        Mock Write-Host { }
        Mock Write-WinpeStartupStatus { }
    }

    It 'does nothing when the boot image has no Wi-Fi profiles' {
        Mock Get-ChildItem { }
        Initialize-WinpeStartupWifi
        Should -Invoke Test-WinpeStartupWifiAvailable -Times 0 -Exactly
        Should -Invoke Import-WinpeStartupWifiProfiles -Times 0 -Exactly
    }

    It 'does nothing when Wi-Fi is not available' {
        Mock Test-WinpeStartupWifiAvailable { $false }
        Initialize-WinpeStartupWifi
        Should -Invoke Import-WinpeStartupWifiProfiles -Times 0 -Exactly
    }

    It 'only adds the profiles when the network is already connected' {
        Mock Test-WinpeStartupNetworkConnected { $true }
        Initialize-WinpeStartupWifi
        Should -Invoke Import-WinpeStartupWifiProfiles -Times 1 -Exactly -ParameterFilter { -not $Connect }
    }

    It 'connects with a 30 second timeout when offline' {
        Initialize-WinpeStartupWifi
        Should -Invoke Import-WinpeStartupWifiProfiles -Times 1 -Exactly -ParameterFilter { $Connect -and $TimeoutSeconds -eq 30 }
    }

    It 'directs the user to Wi-Fi options when no saved profile reaches internet' {
        Mock Import-WinpeStartupWifiProfiles { [pscustomobject]@{ Found = 1; Imported = @('Office'); Connected = ''; Cancelled = $true } }
        Initialize-WinpeStartupWifi
        Should -Invoke Write-WinpeStartupStatus -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'WARN' -and $Stage -eq 'Wi-Fi' -and $Message -like '*No internet via saved profiles*'
        }
    }

    It 'turns failures into a warning' {
        Mock Import-WinpeStartupWifiProfiles { throw 'Synthetic failure' }
        { Initialize-WinpeStartupWifi -WarningAction SilentlyContinue } | Should -Not -Throw
    }
}
