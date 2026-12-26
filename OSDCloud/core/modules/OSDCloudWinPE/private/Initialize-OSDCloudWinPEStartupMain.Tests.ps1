BeforeAll {
    . "$PSScriptRoot\Write-OSDCloudWinPEStartupStatus.ps1"
    . "$PSScriptRoot\Initialize-OSDCloudWinPEStartupMain.ps1"
    function Invoke-OSDCloudWinPEWpeInit { [CmdletBinding()] param () }
    function Invoke-OSDCloudWinPEWpeUtil { [CmdletBinding()] param ([string]$Command) }
    function Set-OSDCloudWinPEStartupUSBDriveLetter { }
    function Initialize-OSDCloudWinPEStartupWifi { }
    $script:savedSystemDrive = $env:SystemDrive
}

AfterAll {
    $env:SystemDrive = $script:savedSystemDrive
}

Describe 'Initialize-OSDCloudWinPEStartupMain' {
    BeforeEach {
        $env:SystemDrive = 'X:'
        $script:statusLines = [System.Collections.Generic.List[object]]::new()
        Mock Invoke-OSDCloudWinPEWpeInit { }
        Mock Invoke-OSDCloudWinPEWpeUtil { }
        Mock Set-OSDCloudWinPEStartupUSBDriveLetter { }
        Mock Initialize-OSDCloudWinPEStartupWifi { }
        Mock Invoke-OSDCloudWinPEStartupDhcpRenew { $true }
        Mock Start-Sleep { }
        Mock Start-Process { }
        Mock Write-OSDCloudWinPEStartupStatus {
            $script:statusLines.Add([pscustomobject]@{
                Status = $Status
                Stage = $Stage
                Message = $Message
            })
        }
    }

    It 'shows operation progress without fixed-pause notices and keeps the maintenance console minimized' {
        Initialize-OSDCloudWinPEStartupMain

        @($script:statusLines | Where-Object { $_.Message -match 'Waiting \d+s' }).Count | Should -Be 0
        @($script:statusLines | Where-Object { $_.Message -match 'firewall' }).Count | Should -Be 1
        @($script:statusLines | Where-Object { $_.Message -match 'boot info' }).Count | Should -Be 2
        Should -Invoke Start-Sleep -Times 5 -Exactly -ParameterFilter { $Seconds -eq 2 }
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter {
            $FilePath -eq 'powershell.exe' -and
            $ArgumentList -contains '-WindowStyle' -and
            $ArgumentList -contains 'Minimized'
        }
    }

    It 'does not report success for a step that wrote a warning' {
        Mock Invoke-OSDCloudWinPEWpeInit { Write-Warning 'wpeinit.exe returned exit code 5.' }
        Initialize-OSDCloudWinPEStartupMain 3>$null
        @($script:statusLines | Where-Object { $_.Message -eq 'Devices initialized' }).Count | Should -Be 0
        @($script:statusLines | Where-Object { $_.Status -eq 'PASS' -and $_.Message -eq 'Firewall disabled' }).Count | Should -Be 1
    }
}

Describe 'Invoke-OSDCloudWinPEStartupDhcpRenew' {
    BeforeEach {
        $script:waitMilliseconds = 0
        $script:fakeTimedOut = $false
        $script:fakeProcess = [pscustomobject]@{ Id = 12345; ExitCode = 0 }
        Add-Member -InputObject $script:fakeProcess -MemberType ScriptMethod `
            -Name WaitForExit -Value {
            param ($TimeoutMilliseconds)
            $script:waitMilliseconds = $TimeoutMilliseconds
            return (-not $script:fakeTimedOut)
        } -Force
        Add-Member -InputObject $script:fakeProcess -MemberType ScriptMethod `
            -Name Dispose -Value { } -Force
        Mock Start-Process { $script:fakeProcess }
        Mock Stop-Process { }
        Mock Write-Warning { }
        Mock Write-OSDCloudWinPEStartupStatus { }
    }

    It 'renews without releasing and waits no longer than the configured bound' {
        Invoke-OSDCloudWinPEStartupDhcpRenew -TimeoutSeconds 4 | Should -BeTrue

        Should -Invoke Write-OSDCloudWinPEStartupStatus -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'WAIT' -and $Stage -eq 'DHCP' -and $Message -like 'Renewing DHCP leases*'
        }
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter {
            $ArgumentList -eq '/renew' -and $FilePath -like '*ipconfig.exe'
        }
        $script:waitMilliseconds | Should -Be 4000
        Should -Invoke Stop-Process -Times 0 -Exactly
    }

    It 'stops a DHCP renewal process when its wait expires' {
        $script:fakeTimedOut = $true

        Invoke-OSDCloudWinPEStartupDhcpRenew -TimeoutSeconds 3 | Should -BeFalse

        Should -Invoke Stop-Process -Times 1 -Exactly -ParameterFilter {
            $Id -eq 12345 -and $Force
        }
        Should -Invoke Write-OSDCloudWinPEStartupStatus -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'WARN' -and $Message -like '*timed out*'
        }
    }

    It 'reports a failed DHCP process without killing an already completed process' {
        $script:fakeProcess.ExitCode = 1

        Invoke-OSDCloudWinPEStartupDhcpRenew -TimeoutSeconds 3 | Should -BeFalse

        Should -Invoke Stop-Process -Times 0 -Exactly
        Should -Invoke Write-OSDCloudWinPEStartupStatus -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'WARN' -and $Message -like '*renewal failed*'
        }
    }
}
