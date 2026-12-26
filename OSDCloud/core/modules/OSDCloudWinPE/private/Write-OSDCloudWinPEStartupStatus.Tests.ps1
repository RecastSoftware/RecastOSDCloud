BeforeAll {
    . "$PSScriptRoot\Write-OSDCloudWinPEStartupStatus.ps1"
}

Describe 'Write-OSDCloudWinPEStartupStatus' {
    BeforeEach {
        $script:output = [System.Collections.Generic.List[object]]::new()
        Mock Write-Host {
            $script:output.Add([pscustomobject]@{ Text = [string]$Object; Color = [string]$ForegroundColor })
        }
    }

    It 'shows <Status> as a short line with a <Color> mark' -ForEach @(
        @{ Status = 'PASS'; Code = 0x221A; Color = 'Green' }
        @{ Status = 'WARN'; Code = 0x21; Color = 'Yellow' }
        @{ Status = 'FAIL'; Code = 0xD7; Color = 'Red' }
        @{ Status = 'START'; Code = 0x2026; Color = 'DarkGray' }
        @{ Status = 'WAIT'; Code = 0x2026; Color = 'DarkGray' }
        @{ Status = 'INFO'; Code = 0x2026; Color = 'DarkGray' }
        @{ Status = 'SKIP'; Code = 0x2026; Color = 'DarkGray' }
    ) {
        Write-OSDCloudWinPEStartupStatus -Status $Status -Stage 'Network' -Message 'Internet is reachable' -Detail 'hidden detail'
        $script:output[0].Text | Should -BeExactly "  $([char]$Code) "
        $script:output[0].Color | Should -Be $Color
        ($script:output.Text -join '') | Should -BeExactly "  $([char]$Code) Internet is reachable"
    }

    It 'shows a heading without a mark' {
        Write-OSDCloudWinPEStartupStatus -Status HEADING -Stage 'WinPE' -Message 'Preparing WinPE'
        $script:output.Count | Should -Be 1
        $script:output[0].Text | Should -BeExactly 'Preparing WinPE'
        $script:output[0].Color | Should -Be 'DarkCyan'
    }

    It 'shows nothing with LogOnly' {
        Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Files' -Message 'Copying' -LogOnly
        $script:output.Count | Should -Be 0
    }

    It 'continues when the log cannot be written' {
        $savedSystemDrive = $env:SystemDrive
        try {
            $env:SystemDrive = 'X:'
            { Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Files' -Message 'Copied' -Detail $null } | Should -Not -Throw
        }
        finally { $env:SystemDrive = $savedSystemDrive }
        $script:output.Count | Should -Be 2
    }

    It 'is the only source of console lines in the private startup functions' {
        $sources = Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.ps1' |
            Where-Object { $_.Name -notlike '*.Tests.ps1' -and $_.Name -ne 'Write-OSDCloudWinPEStartupStatus.ps1' }
        @($sources | Select-String -Pattern '\bWrite-Host\b').Count | Should -Be 0
    }
}
