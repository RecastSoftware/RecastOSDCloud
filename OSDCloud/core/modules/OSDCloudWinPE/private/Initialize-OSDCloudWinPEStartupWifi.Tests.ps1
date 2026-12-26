BeforeAll {
    . "$PSScriptRoot\Initialize-OSDCloudWinPEStartupWifi.ps1"
    . "$PSScriptRoot\Write-OSDCloudWinPEStartupStatus.ps1"
    function Test-OSDCloudWinPEStartupWifiAvailable { param ([switch]$ShowReason) }
    function Test-OSDCloudWinPEStartupNetworkConnected { }
    function Import-OSDCloudWinPEStartupWifiProfiles { param ([switch]$Connect, [int]$TimeoutSeconds) }
}

Describe 'Initialize-OSDCloudWinPEStartupWifi' {
    BeforeEach {
        Mock Get-ChildItem { [pscustomobject]@{ FullName = 'X:\WinpeStartup\core\osdcloudboot\wlan-profiles\Office.xml' } }
        Mock Test-OSDCloudWinPEStartupWifiAvailable { $true }
        Mock Test-OSDCloudWinPEStartupNetworkConnected { $false }
        Mock Import-OSDCloudWinPEStartupWifiProfiles { [pscustomobject]@{ Found = 1; Imported = @('Office'); Connected = 'Office'; Cancelled = $false } }
        Mock Write-Host { }
        Mock Write-OSDCloudWinPEStartupStatus { }
    }

    It 'does nothing when the boot image has no Wi-Fi profiles' {
        Mock Get-ChildItem { }
        Initialize-OSDCloudWinPEStartupWifi
        Should -Invoke Test-OSDCloudWinPEStartupWifiAvailable -Times 0 -Exactly
        Should -Invoke Import-OSDCloudWinPEStartupWifiProfiles -Times 0 -Exactly
    }

    It 'does nothing when Wi-Fi is not available' {
        Mock Test-OSDCloudWinPEStartupWifiAvailable { $false }
        Initialize-OSDCloudWinPEStartupWifi
        Should -Invoke Import-OSDCloudWinPEStartupWifiProfiles -Times 0 -Exactly
    }

    It 'only adds the profiles when the network is already connected' {
        Mock Test-OSDCloudWinPEStartupNetworkConnected { $true }
        Initialize-OSDCloudWinPEStartupWifi
        Should -Invoke Import-OSDCloudWinPEStartupWifiProfiles -Times 1 -Exactly -ParameterFilter { -not $Connect }
    }

    It 'connects with a 30 second timeout when offline' {
        Initialize-OSDCloudWinPEStartupWifi
        Should -Invoke Get-ChildItem -Times 1 -Exactly -ParameterFilter {
            $Path -eq 'X:\WinpeStartup\core\*\wlan-profiles\*.xml'
        }
        Should -Invoke Import-OSDCloudWinPEStartupWifiProfiles -Times 1 -Exactly -ParameterFilter { $Connect -and $TimeoutSeconds -eq 30 }
    }

    It 'directs the user to Wi-Fi options when no saved profile reaches internet' {
        Mock Import-OSDCloudWinPEStartupWifiProfiles { [pscustomobject]@{ Found = 1; Imported = @('Office'); Connected = ''; Cancelled = $true } }
        Initialize-OSDCloudWinPEStartupWifi
        Should -Invoke Write-OSDCloudWinPEStartupStatus -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'WARN' -and $Stage -eq 'Wi-Fi' -and $Message -like 'No internet with the saved Wi-Fi profiles*'
        }
    }

    It 'turns failures into a warning' {
        Mock Import-OSDCloudWinPEStartupWifiProfiles { throw 'Synthetic failure' }
        { Initialize-OSDCloudWinPEStartupWifi -WarningAction SilentlyContinue } | Should -Not -Throw
    }
}
