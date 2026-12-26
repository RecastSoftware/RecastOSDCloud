BeforeAll {
    . "$PSScriptRoot\Test-OSDCloudWinPEStartupAssetLicense.ps1"
    . "$PSScriptRoot\Test-OSDCloudWinPEInternetConnection.ps1"
    . "$PSScriptRoot\Write-OSDCloudWinPEStartupStatus.ps1"
    . "$PSScriptRoot\Import-OSDCloudWinPEStartupWifiProfiles.ps1"

    $script:writeProfile = {
        param ([string]$Folder, [string]$Name, [string]$Mode = 'auto')
        $null = New-Item -Path $Folder -ItemType Directory -Force
        $xml = '<?xml version="1.0"?><WLANProfile xmlns="http://www.microsoft.com/networking/WLAN/profile/v1"><name>{0}</name><SSIDConfig><SSID><name>{0}</name></SSID></SSIDConfig><connectionType>ESS</connectionType><connectionMode>{1}</connectionMode><MSM><security><authEncryption><authentication>open</authentication><encryption>none</encryption><useOneX>false</useOneX></authEncryption></security></MSM></WLANProfile>' -f $Name, $Mode
        Set-Content -LiteralPath (Join-Path $Folder "$Name.xml") -Value $xml
    }
}

Describe 'Import-OSDCloudWinPEStartupWifiProfiles' {
    BeforeEach {
        $script:core = Join-Path $TestDrive ([guid]::NewGuid().ToString())
        $script:folder = Join-Path $script:core 'osdcloudboot\wlan-profiles'
        & $script:writeProfile $script:folder 'Office'
        & $script:writeProfile $script:folder 'Guest' 'manual'
        & $script:writeProfile $script:folder 'Lab'
        @{ schemaVersion = 1; profiles = @('Lab.xml', 'Guest.xml') } | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $script:folder 'order.json')
        $script:netsh = [System.Collections.Generic.List[string]]::new()
        $script:internetChecks = 0
        $script:probeTimeouts = [System.Collections.Generic.List[int]]::new()
        Mock Test-OSDCloudWinPEStartupAssetLicense { $true }
        Mock Get-Service { [pscustomobject]@{ Status = [System.ServiceProcess.ServiceControllerStatus]::Running } }
        Mock Start-Sleep { }
        Mock Write-Host { }
        Mock Write-OSDCloudWinPEStartupStatus { }
        Mock Test-OSDCloudWinPEStartupEscapeKey { $false }
        Mock netsh {
            $script:netsh.Add(($args -join ' '))
            $global:LASTEXITCODE = 0
        }
    }

    It 'adds the profiles for all users in order.json order, then unlisted profiles by name' {
        $result = Import-OSDCloudWinPEStartupWifiProfiles -Path $script:core

        $result.Found | Should -Be 3
        $result.Imported | Should -Be @('Lab', 'Guest', 'Office')
        $result.Connected | Should -BeExactly ''
        $result.Cancelled | Should -BeFalse
        $script:netsh.Count | Should -Be 3
        $script:netsh[0] | Should -BeExactly "wlan add profile filename=$(Join-Path $script:folder 'Lab.xml') user=all"
        $script:netsh[2] | Should -BeLike '*Office.xml user=all'
    }

    It 'does not discover profiles under the legacy wifi-profiles folder' {
        Remove-Item -LiteralPath $script:folder -Recurse -Force
        & $script:writeProfile (Join-Path $script:core 'osdcloudboot\wifi-profiles') 'Legacy'

        $result = Import-OSDCloudWinPEStartupWifiProfiles -Path $script:core

        $result.Found | Should -Be 0
        $script:netsh.Count | Should -Be 0
    }

    It 'connects with the first automatic profile that reaches the internet and skips manual profiles' {
        Mock Start-Sleep { [System.Threading.Thread]::Sleep($Milliseconds) }
        Mock Test-OSDCloudWinPEInternetConnection {
            $null = $script:internetChecks += 1
            $script:probeTimeouts.Add($TimeoutSec)
            $script:internetChecks -eq 2
        }
        $result = Import-OSDCloudWinPEStartupWifiProfiles -Path $script:core -Connect -TimeoutSeconds 1 -WarningVariable warnings 3>$null

        $result.Connected | Should -BeExactly 'Office'
        $script:internetChecks | Should -Be 2
        $script:probeTimeouts | Should -Be @(1, 1)
        @($script:netsh | Where-Object { $_ -like 'wlan connect*' }) | Should -Be @('wlan connect name=Lab', 'wlan connect name=Office')
        $warnings.Message | Should -BeLike "*'Lab' after 1 seconds*"
    }

    It 'stops waiting and tries no further profiles when Esc is pressed' {
        Mock Test-OSDCloudWinPEInternetConnection { $false }
        Mock Test-OSDCloudWinPEStartupEscapeKey { $true }
        $result = Import-OSDCloudWinPEStartupWifiProfiles -Path $script:core -Connect -TimeoutSeconds 30 3>$null

        $result.Cancelled | Should -BeTrue
        $result.Connected | Should -BeExactly ''
        @($script:netsh | Where-Object { $_ -like 'wlan connect*' }) | Should -Be @('wlan connect name=Lab')
        Should -Invoke Test-OSDCloudWinPEInternetConnection -Times 0 -Exactly
    }

    It 'warns and continues when netsh cannot add a profile' {
        Mock netsh {
            $script:netsh.Add(($args -join ' '))
            $global:LASTEXITCODE = if (($args -join ' ') -like '*Lab.xml*') { 1 } else { 0 }
        }
        $result = Import-OSDCloudWinPEStartupWifiProfiles -Path $script:core -WarningVariable warnings 3>$null

        $result.Imported | Should -Be @('Guest', 'Office')
        $warnings.Message | Should -BeLike "*could not add Wi-Fi profile 'Lab'*"
        Should -Invoke Write-OSDCloudWinPEStartupStatus -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'WARN' -and $Stage -eq 'Wi-Fi Profiles' -and $Message -eq 'Saved Wi-Fi profiles added: 2 of 3'
        }
    }

    It 'rejects a profile with a DTD without calling netsh for it' {
        Set-Content -LiteralPath (Join-Path $script:folder 'Lab.xml') -Value '<!DOCTYPE x [<!ENTITY e "x">]><WLANProfile xmlns="http://www.microsoft.com/networking/WLAN/profile/v1"><name>&e;</name></WLANProfile>'
        $result = Import-OSDCloudWinPEStartupWifiProfiles -Path $script:core 3>$null

        $result.Imported | Should -Be @('Guest', 'Office')
        @($script:netsh | Where-Object { $_ -like '*Lab.xml*' }).Count | Should -Be 0
    }

    It 'does nothing without a valid license' {
        Mock Test-OSDCloudWinPEStartupAssetLicense { $false }
        $result = Import-OSDCloudWinPEStartupWifiProfiles -Path $script:core -Connect

        $result.Imported.Count | Should -Be 0
        Should -Invoke netsh -Times 0 -Exactly
        Should -Invoke Get-Service -Times 0 -Exactly
    }

    It 'does not add profiles when WlanSvc cannot start' {
        Mock Get-Service { throw 'service missing' }
        $result = Import-OSDCloudWinPEStartupWifiProfiles -Path $script:core -WarningVariable warnings 3>$null

        $result.Imported.Count | Should -Be 0
        $warnings.Message | Should -BeLike '*WlanSvc*'
        Should -Invoke netsh -Times 0 -Exactly
    }
}
