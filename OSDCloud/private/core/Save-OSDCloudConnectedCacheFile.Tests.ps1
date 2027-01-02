BeforeAll {
    . "$PSScriptRoot\Write-OSDCloudStatus.ps1"
    . "$PSScriptRoot\Save-OSDCloudConnectedCacheFile.ps1"
}

Describe 'ConvertTo-OSDCloudConnectedCacheHost' {
    It 'accepts <Value>' -TestCases @(
        @{ Value = 'mcc'; Port = 80; Authority = 'mcc' }
        @{ Value = ' mcc.contoso.com '; Port = 80; Authority = 'mcc.contoso.com' }
        @{ Value = 'mcc-01.contoso.com:8080'; Port = 8080; Authority = 'mcc-01.contoso.com:8080' }
        @{ Value = '10.1.2.3'; Port = 80; Authority = '10.1.2.3' }
    ) {
        param ($Value, $Port, $Authority)
        $result = ConvertTo-OSDCloudConnectedCacheHost -Value $Value
        $result.Port | Should -Be $Port
        $result.Authority | Should -Be $Authority
    }

    It 'rejects <Value>' -TestCases @(
        @{ Value = '' }
        @{ Value = 'http://mcc' }
        @{ Value = 'mcc/path' }
        @{ Value = 'mcc?x=1' }
        @{ Value = 'user@mcc' }
        @{ Value = 'mcc one' }
        @{ Value = 'mcc1,mcc2' }
        @{ Value = 'mcc_01' }
        @{ Value = '-mcc' }
        @{ Value = 'mcc:0' }
        @{ Value = 'mcc:65536' }
        @{ Value = '10.1.2' }
        @{ Value = '10.1.2.256' }
        @{ Value = 'fe80::1' }
        @{ Value = ('a' * 64) }
    ) {
        param ($Value)
        ConvertTo-OSDCloudConnectedCacheHost -Value $Value | Should -BeNullOrEmpty
    }
}

Describe 'Save-OSDCloudConnectedCacheFile' {
    BeforeAll {
        $script:content = 'windows image content'
        $script:sourceUrl = 'http://dl.delivery.mp.microsoft.com/filestreamingservice/files/abc/os.esd'
        $reference = Join-Path $TestDrive 'reference'
        [IO.File]::WriteAllText($reference, $script:content)
        $script:hash = (Get-FileHash -LiteralPath $reference -Algorithm SHA256).Hash
    }

    BeforeEach {
        $script:destination = Join-Path $TestDrive "$([guid]::NewGuid())\os.esd"
        $script:urls = [System.Collections.Generic.List[string]]::new()
        # Each entry describes one curl attempt: text appended to the partial file and the exit code
        $script:attempts = [System.Collections.Generic.Queue[hashtable]]::new()
        Mock Write-Host {}
        Mock Write-Warning {}
        Mock Start-Sleep {}
        Mock Test-OSDCloudConnectedCachePort { $true }
        Mock Test-OSDCloudConnectedCacheSystemProxy { $false }
        Mock Invoke-OSDCloudConnectedCacheCurl {
            $url = $ArgumentList[[array]::IndexOf($ArgumentList, '--url') + 1]
            $output = $ArgumentList[[array]::IndexOf($ArgumentList, '--output') + 1]
            $script:urls.Add($url)
            $script:lastArguments = $ArgumentList
            if ($script:attempts.Count -eq 0) { return 7 }
            $attempt = $script:attempts.Dequeue()
            if ($attempt.Text) { [IO.File]::AppendAllText($output, $attempt.Text) }
            return $attempt.ExitCode
        }
        $script:parameters = @{
            SourceUrl = $script:sourceUrl; DestinationPath = $script:destination
            ExpectedHash = $script:hash; ExpectedSize = $script:content.Length; CacheHost = 'mcc.contoso.com'
        }
    }

    It 'downloads from the cache with cacheHostOrigin and verifies the file' {
        $script:attempts.Enqueue(@{ Text = $script:content; ExitCode = 0 })
        $parameters = $script:parameters
        $result = Save-OSDCloudConnectedCacheFile @parameters
        $result.FullName | Should -Be $script:destination
        $script:urls[0] | Should -Be 'http://mcc.contoso.com/filestreamingservice/files/abc/os.esd?cacheHostOrigin=dl.delivery.mp.microsoft.com'
        $script:lastArguments | Should -Contain '--fail'
        $script:lastArguments | Should -Contain '--noproxy'
        $script:lastArguments | Should -Not -Contain '--insecure'
        Test-Path -LiteralPath "$script:destination.partial" | Should -BeFalse
    }

    It 'resumes while the file grows and falls back to the original host without progress' {
        $script:attempts.Enqueue(@{ Text = $script:content.Substring(0, 5); ExitCode = 28 })
        $script:attempts.Enqueue(@{ ExitCode = 7 })
        $script:attempts.Enqueue(@{ Text = $script:content.Substring(5); ExitCode = 0 })
        $parameters = $script:parameters
        $result = Save-OSDCloudConnectedCacheFile @parameters
        Get-Content -LiteralPath $result.FullName -Raw | Should -Be $script:content
        $script:urls[1] | Should -Match '^http://mcc\.contoso\.com/'
        $script:urls[2] | Should -Be $script:sourceUrl
        $script:lastArguments | Should -Not -Contain '--noproxy'
    }

    It 'starts again from the other source when <Case>' -TestCases @(
        @{ Case = 'the range is ignored'; Text = ''; ExitCode = 33 }
        @{ Case = 'the hash does not match'; Text = 'WINDOWS IMAGE CONTENT'; ExitCode = 0 }
    ) {
        param ($Case, $Text, $ExitCode)
        if ($Case -like '*hash*') { $Text = 'x' * $script:content.Length }
        $script:attempts.Enqueue(@{ Text = $Text; ExitCode = $ExitCode })
        $script:attempts.Enqueue(@{ Text = $script:content; ExitCode = 0 })
        $parameters = $script:parameters
        Save-OSDCloudConnectedCacheFile @parameters | Should -Not -BeNullOrEmpty
        $script:urls[1] | Should -Be $script:sourceUrl
    }

    It 'verifies a complete partial file without requesting it again' {
        $null = New-Item -Path (Split-Path $script:destination) -ItemType Directory -Force
        [IO.File]::WriteAllText("$script:destination.partial", $script:content)
        $parameters = $script:parameters
        Save-OSDCloudConnectedCacheFile @parameters | Should -Not -BeNullOrEmpty
        $script:urls.Count | Should -Be 0
    }

    It 'throws after the no-progress timeout and keeps the partial file' {
        $script:attempts.Enqueue(@{ Text = 'win'; ExitCode = 28 })
        $parameters = $script:parameters
        { Save-OSDCloudConnectedCacheFile @parameters -NoProgressTimeoutSeconds 0 } |
            Should -Throw '*Download incomplete*mcc.contoso.com*3 bytes*'
    }

    It 'throws after repeated hash mismatches' {
        1..4 | ForEach-Object { $script:attempts.Enqueue(@{ Text = ('x' * $script:content.Length); ExitCode = 0 }) }
        $parameters = $script:parameters
        { Save-OSDCloudConnectedCacheFile @parameters } | Should -Throw '*4 restart*'
        Test-Path -LiteralPath $script:destination | Should -BeFalse
    }

    It 'returns nothing when <Case>' -TestCases @(
        @{ Case = 'no host is set'; Change = @{ CacheHost = '' } }
        @{ Case = 'the host is invalid'; Change = @{ CacheHost = 'http://mcc' } }
        @{ Case = 'there is no hash'; Change = @{ ExpectedHash = '' } }
        @{ Case = 'the source host is not Delivery Optimization'; Change = @{ SourceUrl = 'https://downloads.dell.com/os.esd' } }
    ) {
        param ($Case, $Change)
        foreach ($key in $Change.Keys) { $script:parameters[$key] = $Change[$key] }
        $parameters = $script:parameters
        Save-OSDCloudConnectedCacheFile @parameters | Should -BeNullOrEmpty
        Should -Invoke Invoke-OSDCloudConnectedCacheCurl -Times 0 -Exactly
    }

    It 'returns nothing when the cache does not answer' {
        Mock Test-OSDCloudConnectedCachePort { $false }
        $parameters = $script:parameters
        Save-OSDCloudConnectedCacheFile @parameters | Should -BeNullOrEmpty
        Should -Invoke Invoke-OSDCloudConnectedCacheCurl -Times 0 -Exactly
    }

    It 'leaves the original source to the caller when a system proxy is configured' {
        Mock Test-OSDCloudConnectedCacheSystemProxy { $true }
        $parameters = $script:parameters
        Save-OSDCloudConnectedCacheFile @parameters | Should -BeNullOrEmpty
        $script:urls.Count | Should -Be 1
        Test-Path -LiteralPath "$script:destination.partial" | Should -BeFalse
    }
}
