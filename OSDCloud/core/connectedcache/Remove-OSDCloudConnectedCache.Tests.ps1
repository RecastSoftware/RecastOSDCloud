Describe 'Remove-OSDCloudConnectedCache' {
    BeforeEach {
        $root = "TestRegistry:\$([guid]::NewGuid())"
        $script:policy = "$root\Policy"
        $script:setup = "$root\Setup"
        $script:enrollments = "$root\Enrollments"
        $null = New-Item -Path $script:policy -Force
        $null = New-Item -Path $script:setup -Force
        $null = New-Item -Path $script:enrollments -Force
        $null = New-ItemProperty -Path $script:policy -Name DOCacheHost -Value 'mcc' -PropertyType String
        $null = New-ItemProperty -Path $script:setup -Name SystemSetupInProgress -Value 0 -PropertyType DWord
        $null = New-ItemProperty -Path $script:setup -Name OOBEInProgress -Value 1 -PropertyType DWord

        $folder = Join-Path $TestDrive ([guid]::NewGuid())
        $null = New-Item -Path $folder -ItemType Directory
        $script:script = Join-Path $folder 'Remove-OSDCloudConnectedCache.ps1'
        Copy-Item -LiteralPath "$PSScriptRoot\Remove-OSDCloudConnectedCache.ps1" -Destination $script:script
        $script:marker = Join-Path $folder 'OSDCloudConnectedCache.json'
        Set-Content -LiteralPath $script:marker -Value '{"CacheHost":"mcc","KeyExisted":false}'
        $script:parameters = @{
            MarkerPath = $script:marker; PolicyPath = $script:policy; SetupPath = $script:setup
            EnrollmentPath = $script:enrollments; LogPath = (Join-Path $folder 'cleanup.log')
        }
        Mock Write-Host {}
        Mock Restart-Service {}
        Mock Unregister-ScheduledTask {}
        Mock Register-ScheduledTask {}
    }

    It 'removes the policy, the key it created and itself from SetupComplete' {
        $parameters = $script:parameters
        & $script:script -Mode SetupComplete @parameters
        Test-Path -LiteralPath $script:policy | Should -BeFalse
        Test-Path -LiteralPath $script:marker | Should -BeFalse
        Test-Path -LiteralPath $script:script | Should -BeFalse
        Should -Invoke Restart-Service -Times 1 -Exactly
        Should -Invoke Unregister-ScheduledTask -Times 1 -Exactly
    }

    It 'leaves a value that something else changed' {
        Set-ItemProperty -Path $script:policy -Name DOCacheHost -Value 'other'
        $parameters = $script:parameters
        & $script:script -Mode SetupComplete @parameters
        (Get-ItemProperty -Path $script:policy).DOCacheHost | Should -Be 'other'
        Should -Invoke Restart-Service -Times 0 -Exactly
    }

    It 'keeps the policy while OOBE is running and the device is not enrolled' {
        $parameters = $script:parameters
        & $script:script -Mode Task @parameters
        (Get-ItemProperty -Path $script:policy).DOCacheHost | Should -Be 'mcc'
        Test-Path -LiteralPath $script:marker | Should -BeTrue
    }

    It 'removes the policy from the task when <Case>' -TestCases @(
        @{ Case = 'enrolled' }
        @{ Case = 'setup finished' }
        @{ Case = 'expired' }
    ) {
        param ($Case)
        switch ($Case) {
            'enrolled' {
                $null = New-Item -Path "$script:enrollments\one" -Force
                $null = New-ItemProperty -Path "$script:enrollments\one" -Name ProviderID -Value 'MS DM Server' -PropertyType String
            }
            'setup finished' { Set-ItemProperty -Path $script:setup -Name OOBEInProgress -Value 0 }
            'expired' {
                $old = [datetime]::UtcNow.AddHours(-13).ToString('o')
                Set-Content -LiteralPath $script:marker -Value "{`"CacheHost`":`"mcc`",`"KeyExisted`":false,`"RegisteredUtc`":`"$old`"}"
            }
        }
        $parameters = $script:parameters
        & $script:script -Mode Task @parameters
        Test-Path -LiteralPath $script:marker | Should -BeFalse
        Should -Invoke Unregister-ScheduledTask -Times 1 -Exactly
    }

    It 'registers the backstop task and keeps the policy' {
        $parameters = $script:parameters
        & $script:script -Mode Register @parameters
        Should -Invoke Register-ScheduledTask -Times 1 -Exactly
        (Get-ItemProperty -Path $script:policy).DOCacheHost | Should -Be 'mcc'
        (Get-Content -LiteralPath $script:marker -Raw | ConvertFrom-Json).RegisteredUtc | Should -Not -BeNullOrEmpty
    }

    It 'removes the policy when the backstop task cannot be registered' {
        Mock Register-ScheduledTask { throw 'Task Scheduler unavailable' }
        $parameters = $script:parameters
        & $script:script -Mode Register @parameters
        Test-Path -LiteralPath $script:policy | Should -BeFalse
    }
}
