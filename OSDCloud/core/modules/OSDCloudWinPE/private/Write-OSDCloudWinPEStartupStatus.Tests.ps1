BeforeAll {
    . "$PSScriptRoot\Write-OSDCloudWinPEStartupStatus.ps1"
}

Describe 'Write-OSDCloudWinPEStartupStatus' {
    It 'matches the USB timestamp and dims routine status lines' {
        $script:statusLines = [System.Collections.Generic.List[object]]::new()
        Mock Write-Host {
            $script:statusLines.Add([pscustomobject]@{
                Line = [string]$Object
                Color = [string]$ForegroundColor
            })
        }

        @(
            @{ Status = 'START'; Stage = 'Environment'; Message = 'Setting up WinPE'; Color = 'DarkGray' }
            @{ Status = 'INFO'; Stage = 'USB'; Message = 'Assigning drive letters'; Color = 'DarkGray' }
            @{ Status = 'SKIP'; Stage = 'Wi-Fi'; Message = 'No saved profiles'; Color = 'DarkGray' }
            @{ Status = 'WAIT'; Stage = 'DHCP'; Message = 'Renewing leases (up to 15s)'; Color = 'Cyan' }
            @{ Status = 'WAIT'; Stage = 'Wi-Fi'; Message = 'Connecting; internet wait up to 30s (Esc cancels)'; Color = 'Cyan' }
            @{ Status = 'PASS'; Stage = 'Network'; Message = 'Internet reachable (0.1s)'; Color = 'Green' }
            @{ Status = 'WARN'; Stage = 'DHCP'; Message = 'Renew timed out; continuing'; Color = 'Yellow' }
            @{ Status = 'WARN'; Stage = 'Wi-Fi'; Message = 'No internet via saved profiles; check Wi-Fi or CLI'; Color = 'Yellow' }
            @{ Status = 'FAIL'; Stage = 'Profiles'; Message = 'Discovery failed'; Color = 'Red' }
        ) | ForEach-Object {
            $expectedColor = $_.Color
            $statusParameters = @{
                Status = $_.Status
                Stage = $_.Stage
                Message = $_.Message
            }
            Write-OSDCloudWinPEStartupStatus @statusParameters
            $script:statusLines[-1].Color | Should -Be $expectedColor
        }

        @($script:statusLines | ForEach-Object { $_.Line.Length } |
            Where-Object { $_ -gt 80 }).Count | Should -Be 0
        $script:statusLines[0].Line | Should -Match '^\[\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\] Environment:'
        $script:statusLines[1].Line | Should -Match 'USB: Assigning drive letters'
        $script:statusLines[3].Line | Should -Match 'DHCP: Renewing leases'
    }
}
