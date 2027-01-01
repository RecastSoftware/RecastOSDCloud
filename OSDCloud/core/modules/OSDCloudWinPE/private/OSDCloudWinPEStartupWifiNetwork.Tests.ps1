BeforeAll {
    . "$PSScriptRoot\OSDCloudWinPEStartupWifiNetwork.ps1"
}

Describe 'OSDCloud WinPE wireless connection information' {
    BeforeEach {
        Mock netsh {
            $global:LASTEXITCODE = 0
            '    State : connected'
            '    SSID : Office'
            '    Authentication : WPA2-Personal'
            '    Signal : 99%'
            '    Receive rate (Mbps) : 866.7'
        }
        Mock ipconfig {
            $global:LASTEXITCODE = 0
            'IPv4 Address : 192.0.2.10'
            'Default Gateway : 192.0.2.1'
            'DNS Servers : 192.0.2.53'
        }
    }

    It 'returns connection and IP details without changing the connection' {
        $result = Get-OSDCloudWinPEWifiConnection

        $result.ConnectionInformation | Should -BeLike '*SSID : Office*'
        $result.ConnectionInformation | Should -BeLike '*Authentication : WPA2-Personal*'
        $result.ConnectionInformation | Should -BeLike '*Signal : 99%*'
        $result.ConnectionInformation | Should -BeLike '*Receive rate (Mbps) : 866.7*'
        $result.IPInformation | Should -BeLike '*192.0.2.10*192.0.2.1*192.0.2.53*'
        $result.ConnectedSSIDs | Should -BeExactly 'Office'
        Should -Invoke netsh -Times 1 -Exactly -ParameterFilter { ($args -join ' ') -eq 'wlan show interfaces' }
        Should -Invoke ipconfig -Times 1 -Exactly -ParameterFilter { ($args -join ' ') -eq '/all' }
    }

    It 'reports distinct connected SSIDs without mistaking BSSIDs or profile names for SSIDs' {
        Mock netsh {
            $global:LASTEXITCODE = 0
            '    State : connected'
            '    SSID : Office: Guest'
            '    AP BSSID : 00:11:22:33:44:55'
            '    Profile : Saved Office Profile'
            ''
            '    State : connected'
            '    SSID : office: Guest'
            '    BSSID : 00:11:22:33:44:56'
            ''
            '    State : connected'
            '    SSID : Office: Guest'
            ''
            '    State : disconnected'
        }

        $result = Get-OSDCloudWinPEWifiConnection

        $result.ConnectedSSIDs.Count | Should -Be 2
        $result.ConnectedSSIDs[0] | Should -BeExactly 'Office: Guest'
        $result.ConnectedSSIDs[1] | Should -BeExactly 'office: Guest'
    }

    It 'surfaces a failed connection query' {
        Mock netsh { $global:LASTEXITCODE = 1; 'WLAN unavailable' }
        { Get-OSDCloudWinPEWifiConnection } | Should -Throw '*WLAN unavailable*'
        Should -Invoke ipconfig -Times 0 -Exactly
    }

    It 'surfaces a failed IP query' {
        Mock ipconfig { $global:LASTEXITCODE = 1; 'IP query failed' }
        { Get-OSDCloudWinPEWifiConnection } | Should -Throw '*IP query failed*'
    }
}

Describe 'OSDCloud WinPE wireless disconnect' {
    It 'disconnects only the named wireless interface and preserves profiles' {
        Mock netsh { $global:LASTEXITCODE = 0 }

        Disconnect-OSDCloudWinPEWifiNetwork -InterfaceName 'Wi-Fi 2'

        Should -Invoke netsh -Times 1 -Exactly
        Should -Invoke netsh -Times 1 -Exactly -ParameterFilter { ($args -join ' ') -eq 'wlan disconnect interface=Wi-Fi 2' }
    }

    It 'surfaces a disconnect failure' {
        Mock netsh { $global:LASTEXITCODE = 1; 'Adapter not found' }
        { Disconnect-OSDCloudWinPEWifiNetwork -InterfaceName 'Wi-Fi' } | Should -Throw '*Adapter not found*'
    }
}
