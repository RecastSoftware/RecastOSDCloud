BeforeAll {
    . "$PSScriptRoot\Write-WinpeStartupStatus.ps1"
    . "$PSScriptRoot\Initialize-WinpeStartupMain.ps1"
    function Invoke-WpeInit { }
    function Invoke-WpeUtil { param ([string]$Command) }
    function Set-WinpeStartupUSBDriveLetter { }
    function Initialize-WinpeStartupWifi { }
    $script:savedSystemDrive = $env:SystemDrive
}

AfterAll {
    $env:SystemDrive = $script:savedSystemDrive
}

Describe 'Initialize-WinpeStartupMain' {
    BeforeEach {
        $env:SystemDrive = 'X:'
        $script:statusLines = [System.Collections.Generic.List[object]]::new()
        Mock Invoke-WpeInit { }
        Mock Invoke-WpeUtil { }
        Mock Set-WinpeStartupUSBDriveLetter { }
        Mock Initialize-WinpeStartupWifi { }
        Mock Invoke-WinpeStartupDhcpRenew { $true }
        Mock Start-Sleep { }
        Mock Start-Process { }
        Mock Write-WinpeStartupStatus {
            $script:statusLines.Add([pscustomobject]@{
                Status = $Status
                Stage = $Stage
                Message = $Message
            })
        }
    }

    It 'shows operation progress without fixed-pause notices and keeps the maintenance console minimized' {
        Initialize-WinpeStartupMain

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
}

Describe 'Invoke-WinpeStartupDhcpRenew' {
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
        Mock Write-WinpeStartupStatus { }
    }

    It 'renews without releasing and waits no longer than the configured bound' {
        Invoke-WinpeStartupDhcpRenew -TimeoutSeconds 4 | Should -BeTrue

        Should -Invoke Write-WinpeStartupStatus -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'WAIT' -and $Stage -eq 'DHCP' -and $Message -like 'Renewing leases*'
        }
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter {
            $ArgumentList -eq '/renew' -and $FilePath -like '*ipconfig.exe'
        }
        $script:waitMilliseconds | Should -Be 4000
        Should -Invoke Stop-Process -Times 0 -Exactly
    }

    It 'stops a DHCP renewal process when its wait expires' {
        $script:fakeTimedOut = $true

        Invoke-WinpeStartupDhcpRenew -TimeoutSeconds 3 | Should -BeFalse

        Should -Invoke Stop-Process -Times 1 -Exactly -ParameterFilter {
            $Id -eq 12345 -and $Force
        }
        Should -Invoke Write-WinpeStartupStatus -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'WARN' -and $Message -like '*timed out*'
        }
    }

    It 'reports a failed DHCP process without killing an already completed process' {
        $script:fakeProcess.ExitCode = 1

        Invoke-WinpeStartupDhcpRenew -TimeoutSeconds 3 | Should -BeFalse

        Should -Invoke Stop-Process -Times 0 -Exactly
        Should -Invoke Write-WinpeStartupStatus -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'WARN' -and $Message -like '*Renew failed*'
        }
    }
}
