BeforeAll {
    . "$PSScriptRoot\Write-OSDCloudStatus.ps1"
    . "$PSScriptRoot\..\steps\8-finalize\step-finalize-osdcloudlogs.ps1"
    function robocopy.exe { }
}

Describe 'Write-OSDCloudStatus' {
    BeforeEach {
        $script:originalTemp = $env:TEMP
        $script:OSDCloudStatusLogPath = $null
        $env:TEMP = Join-Path $TestDrive ([guid]::NewGuid())
        $script:logsPath = Join-Path $env:TEMP 'osdcloud-logs'
        $null = New-Item -Path $script:logsPath -ItemType Directory -Force
        $script:logFile = Join-Path $script:logsPath 'osdcloud-deploy.log'
        $script:shown = @()
        Mock Write-Host { $script:shown += [pscustomobject]@{ Text = [string]$Object; Color = "$ForegroundColor" } }
    }

    AfterEach {
        $env:TEMP = $script:originalTemp
        $script:OSDCloudStatusLogPath = $null
    }

    It 'shows a <Status> line with its mark and color' -TestCases @(
        @{ Status = 'PASS'; Code = 0x221A; Color = 'Green' }
        @{ Status = 'WARN'; Code = 0x21; Color = 'Yellow' }
        @{ Status = 'FAIL'; Code = 0xD7; Color = 'Red' }
        @{ Status = 'INFO'; Code = 0x2026; Color = 'DarkGray' }
    ) {
        param ($Status, $Code, $Color)
        Write-OSDCloudStatus -Status $Status -Message 'Example'
        $script:shown.Count | Should -Be 2
        $script:shown[0].Text | Should -BeExactly "  $([char]$Code) "
        $script:shown[0].Color | Should -Be $Color
        $script:shown[1].Text | Should -BeExactly 'Example'
        Get-Content -LiteralPath $script:logFile | Should -Match "^\[\d{4}-\d\d-\d\dT[\d:]{8}\] \[$Status\] Example$"
    }

    It 'shows a heading without a mark' {
        Write-OSDCloudStatus -Status HEADING -Message 'Checking this device'
        $script:shown.Count | Should -Be 1
        $script:shown[0].Text | Should -BeExactly 'Checking this device'
    }

    It 'keeps the detail in the log and off the console' {
        Write-OSDCloudStatus -Status PASS -Message 'Saved' -Detail "C:\one`r`n`r`nC:\two", $null, '', 'C:\three'
        ($script:shown.Text -join ' ') | Should -Not -Match 'C:'
        @(Get-Content -LiteralPath $script:logFile).Count | Should -Be 4
    }

    It 'shows nothing with LogOnly' {
        Write-OSDCloudStatus -Status INFO -Message 'Quiet' -LogOnly
        $script:shown.Count | Should -Be 0
        Get-Content -LiteralPath $script:logFile | Should -BeLike '*Quiet'
    }

    It 'keeps a message on one console line' {
        Write-OSDCloudStatus -Status FAIL -Message "First`r`n   second"
        $script:shown[1].Text | Should -BeExactly 'First second'
    }

    It 'ignores an empty message' {
        { Write-OSDCloudStatus -Status INFO -Message '' } | Should -Not -Throw
        $script:shown.Count | Should -Be 0
    }

    It 'does not create the log folder' {
        Remove-Item -LiteralPath $script:logsPath -Recurse -Force
        Write-OSDCloudStatus -Status INFO -Message 'Example'
        Test-Path -LiteralPath $script:logsPath | Should -BeFalse
        $script:shown.Count | Should -Be 2
    }

    It 'writes to the collected log and respects its removal' {
        $persistentPath = Join-Path $TestDrive ([guid]::NewGuid())
        $null = New-Item -Path $persistentPath -ItemType Directory -Force
        $script:OSDCloudStatusLogPath = $persistentPath
        Write-OSDCloudStatus -Status PASS -Message 'Deployment finished'
        Get-Content -LiteralPath (Join-Path $persistentPath 'osdcloud-deploy.log') | Should -BeLike '*Deployment finished'
        Test-Path -LiteralPath $script:logFile | Should -BeFalse

        Remove-Item -LiteralPath $persistentPath -Recurse -Force
        Write-OSDCloudStatus -Status INFO -Message 'Logs removed'
        Test-Path -LiteralPath $persistentPath | Should -BeFalse
        Test-Path -LiteralPath $script:logFile | Should -BeFalse
    }

    It 'does not fail when the log cannot be written' {
        $null = New-Item -Path $script:logFile -ItemType Directory
        { Write-OSDCloudStatus -Status PASS -Message 'Example' -ErrorAction Stop } | Should -Not -Throw
        $script:shown.Count | Should -Be 2
    }
}

Describe 'WinPE log collection' {
    BeforeEach {
        $script:originalSystemDrive = $env:SystemDrive
        $script:originalSystemRoot = $env:SystemRoot
        $env:SystemDrive = 'X:'
        $env:SystemRoot = 'X:\Windows'
        $script:OSDCloudStatusLogPath = $null
        Mock Write-OSDCloudStatus { }
        Mock Test-Path { $true }
        Mock Join-Path { 'mock-dism.log' }
        Mock Copy-Item { }
        Mock Stop-Transcript { }
    }

    AfterEach {
        $env:SystemDrive = $script:originalSystemDrive
        $env:SystemRoot = $script:originalSystemRoot
        $script:OSDCloudStatusLogPath = $null
    }

    It 'routes subsequent status lines to the target after a successful copy' {
        Mock robocopy.exe { $global:LASTEXITCODE = 1 }
        step-finalize-osdcloudlogs
        $script:OSDCloudStatusLogPath | Should -BeExactly 'C:\Windows\Temp\osdcloud-logs'
        Should -Invoke Write-OSDCloudStatus -ParameterFilter { $Status -eq 'PASS' -and $Message -like 'WinPE logs copied*' } -Times 1
    }

    It 'retains the original log destination when copying fails' {
        Mock robocopy.exe { $global:LASTEXITCODE = 8 }
        step-finalize-osdcloudlogs
        $script:OSDCloudStatusLogPath | Should -BeNullOrEmpty
        Should -Invoke Write-OSDCloudStatus -ParameterFilter { $Status -eq 'FAIL' -and $Message -like 'WinPE logs could not be copied*' } -Times 1
    }
}

Describe 'Deployment console output' {
    It 'uses Write-OSDCloudStatus instead of Write-Host or Write-Warning in <Name>' -TestCases @(
        Get-ChildItem -Path "$PSScriptRoot\..\steps" -Filter 'step-*.ps1' -Recurse |
            Where-Object { $_.Name -notlike '*.Tests.ps1' } |
            ForEach-Object { @{ Name = $_.Name; Path = $_.FullName } }
    ) {
        param ($Name, $Path)
        $ast = [System.Management.Automation.Language.Parser]::ParseFile($Path, [ref]$null, [ref]$null)
        $found = $ast.FindAll({
                param ($node)
                $node -is [System.Management.Automation.Language.CommandAst] -and
                $node.GetCommandName() -in 'Write-Host', 'Write-Warning'
            }, $true)
        @($found).Count | Should -Be 0 -Because "$Name line $(@($found).Extent.StartLineNumber -join ', ')"
    }
}
