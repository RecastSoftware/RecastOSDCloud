BeforeAll {
    . "$PSScriptRoot\Invoke-OSDCloudWinPE.ps1"
    . "$PSScriptRoot\..\private\Write-OSDCloudWinPEStartupStatus.ps1"
    . "$PSScriptRoot\..\private\Assert-OSDCloudWinPEProfile.ps1"
    . "$PSScriptRoot\..\private\ConvertFrom-OSDCloudWinPEProfile.ps1"
    . "$PSScriptRoot\..\private\Get-OSDCloudWinPEProfileCandidates.ps1"
    . "$PSScriptRoot\..\private\OSDCloudWinPEProfileString.ps1"
    . "$PSScriptRoot\..\private\Unlock-OSDCloudWinPEEnvironment.ps1"
    . "$PSScriptRoot\..\private\Confirm-OSDCloudWinPEProfilePassword.ps1"
    $script:encryptedBytes = New-Object byte[] 97
    $script:encryptedBytes[0] = 1
    $script:syntheticToken = 'OSDWS1:' + [Convert]::ToBase64String($script:encryptedBytes)
    function New-OSDCloudWinPEChildCommand { param ($Command, $StatusPath, $NoExit) $Command }
    function Get-TestOSDCloudWinPECommands {
        param ([string]$Script)
        $match = [regex]::Match($Script, "FromBase64String\('(?<payload>[A-Za-z0-9+/=]+)'")
        if (-not $match.Success) { return }
        $json = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($match.Groups['payload'].Value))
        return ,@(ConvertFrom-Json -InputObject $json)
    }
    function Initialize-OSDCloudWinPEStartupEnvironment { }
    function Initialize-OSDCloudWinPEStartupDrivers { }
    function Initialize-OSDCloudWinPEStartupFiles { }
    function Initialize-OSDCloudWinPEStartupMain { }
    function Import-OSDCloudWinPEStartupAssets { param ($Path, $SystemDrive) }
    function Invoke-OSDCloudWinPEStartupManager { param ($Step, $Value) }
    function Show-OSDCloudWinPEProfileWindow { param ($Profiles, [switch]$WifiAvailable, [switch]$NetworkConnected, $StartupStopwatch) }
    function Test-OSDCloudWinPEStartupWifiAvailable { $false }
    function Test-OSDCloudWinPEStartupNetworkConnected { $true }
    $script:originalDrive = $env:SystemDrive
    $script:originalStartupVerbose = $env:OSDCLOUDWINPE_STARTUP_VERBOSE
    $script:originalSite = $env:OSDCLOUDWINPE_TEST_SITE
    $script:originalProfile = $env:OSDCLOUDWINPE_PROFILE
    $script:originalAuthor = $env:OSDCLOUDBOOT_AUTHOR
    $script:OSDCloudWinPEDefaultsPath = Join-Path $TestDrive 'missing-defaults.json'
    $script:realStartProcess = Get-Command Start-Process -CommandType Cmdlet
}

AfterAll {
    $env:SystemDrive = $script:originalDrive
    $env:OSDCLOUDWINPE_STARTUP_VERBOSE = $script:originalStartupVerbose
    $env:OSDCLOUDWINPE_TEST_SITE = $script:originalSite
    $env:OSDCLOUDWINPE_PROFILE = $script:originalProfile
    $env:OSDCLOUDBOOT_AUTHOR = $script:originalAuthor
}

Describe 'OSDCloud WinPE schema conversion' {
    It 'rejects raw duplicate plaintext environment names' -ForEach @(
        @{ Json = '{"schemaVersion":1,"env":{"A":"first","A":"second"}}' }
        @{ Json = '{"schemaVersion":1,"env":{"A":"first","\u0041":"second"}}' }
        @{ Json = '{"schemaVersion":1,"env":{},"env":{}}' }
    ) {
        $file = Join-Path $TestDrive 'duplicate-env.json'
        $Json | Set-Content -LiteralPath $file
        { Assert-OSDCloudWinPEProfile -Path $file } | Should -Throw '*uplicate*'
    }

    It 'preserves guided multiline command entries and omitted startup options without executing' {
        $file = Join-Path $TestDrive 'guided.json'
        $commands = @("`$x = 'a\b'`nWrite-Output `$x", 'https://example.invalid/script.ps1')
        @{ schemaVersion = 1; env = @{ EMPTY = '' }; osdcloudWinPE = @{ wifi = $false; main = @{ commands = $commands; noExit = $true; errorAction = 'Stop' } } } |
            ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $file
        $settings = ConvertFrom-OSDCloudWinPEProfile -Path $file
        $settings['Invoke-OSDCloudWinPE:InvokeMainCommand'].Count | Should -Be 2
        $settings['Invoke-OSDCloudWinPE:InvokeMainCommand'][0] | Should -BeExactly $commands[0]
        $settings['Invoke-OSDCloudWinPE:InvokeMainCommand'][1] | Should -BeExactly $commands[1]
        # The legacy wifi setting is accepted but ignored
        $settings.Contains('Invoke-OSDCloudWinPE:SkipWiFi') | Should -BeFalse
        $settings.Contains('Invoke-OSDCloudWinPE:SkipIPConfig') | Should -BeFalse
        $settings['env']['EMPTY'] | Should -BeExactly ''
    }

    It 'retains encryptedEnv as ciphertext without prompting or decrypting' {
        Mock Read-Host { throw 'Unexpected prompt' }
        Mock Invoke-OSDCloudWinPEProfileStringCrypto { throw 'Unexpected decryption' }
        $file = Join-Path $TestDrive 'encrypted.json'
        @{ schemaVersion = 1; env = @{ PLAIN = 'Synthetic' }; encryptedEnv = @{ SECRET = $syntheticToken } } |
            ConvertTo-Json | Set-Content -LiteralPath $file
        $settings = ConvertFrom-OSDCloudWinPEProfile -Path $file
        $settings['encryptedEnv']['SECRET'] | Should -BeExactly $syntheticToken
        $settings['env'].Contains('SECRET') | Should -BeFalse
        Should -Invoke Read-Host -Times 0 -Exactly
        Should -Invoke Invoke-OSDCloudWinPEProfileStringCrypto -Times 0 -Exactly
    }

    It 'rejects invalid encrypted names, values, and collisions' -ForEach @(
        @{ Entry = '"BAD-NAME":"TOKEN"' }
        @{ Entry = '"SECRET":false' }
        @{ Entry = '"SECRET":"not-a-token"' }
        @{ Entry = '"SECRET":"TOKEN","SECRET":"TOKEN"' }
        @{ Entry = '"SECRET":"TOKEN","SECR\u0045T":"TOKEN"' }
        @{ Entry = '"plain":"TOKEN"' }
    ) {
        $file = Join-Path $TestDrive 'invalid-encrypted.json'
        ('{"schemaVersion":1,"env":{"PLAIN":"Synthetic"},"encryptedEnv":{' + $Entry.Replace('TOKEN', $syntheticToken) + '}}') |
            Set-Content -LiteralPath $file
        { Assert-OSDCloudWinPEProfile -Path $file } | Should -Throw
    }

    It 'renders startup commands without appending the retired post-Main command' {
        $file = Join-Path $TestDrive 'conversion.json'
        @'
{
  "schemaVersion": 1,
  "info": { "name": "Menu", "id": "11111111-1111-1111-1111-111111111111" },
  "env": { "OSDCLOUDWINPE_TEST_SITE": "Lab" },
  "osdcloudBoot": { "requireWinPE": true, "installModule": ["OSD"] },
  "osdcloudWinPE": {
    "wifi": false, "showPnpDevices": true, "installModules": ["OSD"],
    "startup": { "enabled": false, "commands": ["throw 'not executed'"] },
    "main": {
      "commands": [
        "Show-OSDCloudDeviceInfo",
        "Import-Module -Name OSDCloud -DisableNameChecking -ErrorAction Stop",
        "Deploy-OSDCloud"
      ],
      "noExit": true, "errorAction": "Stop"
    }
  }
}
'@ | Set-Content -LiteralPath $file
        $settings = ConvertFrom-OSDCloudWinPEProfile -Path $file
        $settings['env']['OSDCLOUDWINPE_TEST_SITE'] | Should -Be 'Lab'
        # The legacy wifi setting is accepted but ignored
        $settings.Contains('Invoke-OSDCloudWinPE:SkipWiFi') | Should -BeFalse
        $settings['Invoke-OSDCloudWinPE:ShowPnpDevices'] | Should -BeTrue
        $settings['Invoke-OSDCloudWinPE:InvokeStartupCommand'] | Should -BeNullOrEmpty
        $settings['Invoke-OSDCloudWinPE:InvokeMainCommand'] | Should -Be @(
            'Show-OSDCloudDeviceInfo', 'Import-Module -Name OSDCloud -DisableNameChecking -ErrorAction Stop', 'Deploy-OSDCloud'
        )
        $settings['Invoke-OSDCloudWinPE:InvokeMainCommandNoExit'] | Should -BeTrue
        $settings['Invoke-OSDCloudWinPE:InvokeMainCommandEA'] | Should -Be 'Stop'
    }

    It 'rejects old schema sections and conflicting requirements' -ForEach @(
        @{ Section = '"bootImage":{}' }
        @{ Section = '"winpeStartup":{}' }
        @{ Section = '"osdcloud":{}' }
        @{ Section = '"osdcloudMenu":{}' }
        @{ Section = '"deployOSDCloud":{"enabled":true}' }
        @{ Section = '"osdcloudBoot":{"requireWinPE":true,"requireWinRE":true}' }
    ) {
        $file = Join-Path $TestDrive 'invalid.json'
        ('{"schemaVersion":1,' + $Section + '}') | Set-Content -LiteralPath $file
        { Assert-OSDCloudWinPEProfile -Path $file } | Should -Throw
    }

    It 'rejects removed BootPack references' -ForEach @(
        @{ Key = 'buildPacks' }, @{ Key = 'importPacks' }
    ) {
        $file = Join-Path $TestDrive 'removed-packs.json'
        ('{"schemaVersion":1,"osdcloudBoot":{"' + $Key + '":[]}}') | Set-Content -LiteralPath $file
        { Assert-OSDCloudWinPEProfile -Path $file } | Should -Throw "*'osdcloudBoot.$Key' is no longer supported*Delete the property*"
    }

    It 'accepts requiresModule with several entries and the legacy installModule' {
        $file = Join-Path $TestDrive 'requires.json'
        '{"schemaVersion":1,"osdcloudBoot":{"requiresModule":["OSD",{"name":"Contoso.Tools","version":"1.2.3","source":"Local"}],"installModule":["Legacy"]},"osdcloudWinPE":{"installModule":["A"],"updateModule":["B"],"main":{"commands":["x"]}}}' |
            Set-Content -LiteralPath $file
        { Assert-OSDCloudWinPEProfile -Path $file } | Should -Not -Throw
    }

    It 'rejects invalid module entries' -ForEach @(
        @{ Section = '"osdcloudBoot":{"requiresModule":"OSD"}' }
        @{ Section = '"osdcloudBoot":{"requiresModule":[{"version":"1.0"}]}' }
        @{ Section = '"osdcloudWinPE":{"installModule":[""],"main":{"commands":["x"]}}' }
        @{ Section = '"osdcloudWinPE":{"updateModule":"OSD","main":{"commands":["x"]}}' }
    ) {
        $file = Join-Path $TestDrive 'invalid-modules.json'
        ('{"schemaVersion":1,' + $Section + '}') | Set-Content -LiteralPath $file
        { Assert-OSDCloudWinPEProfile -Path $file } | Should -Throw
    }

    It 'maps startup modules and the OSDCloud update' -ForEach @(
        @{ Case = 'no module settings'; Startup = '{}'; Install = $null; Update = $null }
        @{ Case = 'legacy installModules'; Startup = '{"installModules":["OSD"]}'; Install = $null; Update = @('OSD', 'OSDCloud') }
        @{ Case = 'legacy updateOSDCloud true'; Startup = '{"updateOSDCloud":true}'; Install = $null; Update = @('OSDCloud') }
        @{ Case = 'legacy updateOSDCloud false'; Startup = '{"updateOSDCloud":false,"installModules":["OSD"]}'; Install = $null; Update = @('OSD') }
        @{ Case = 'updateModule without OSDCloud'; Startup = '{"updateModule":["OSD"]}'; Install = $null; Update = @('OSD') }
        @{ Case = 'updateModule with OSDCloud'; Startup = '{"updateModule":["OSDCloud"],"updateOSDCloud":true}'; Install = $null; Update = @('OSDCloud') }
        @{ Case = 'install and update'; Startup = '{"installModule":["A","B"],"updateModule":["b","C"],"installModules":["C","D"]}'; Install = @('A'); Update = @('b', 'C', 'D') }
    ) {
        $file = Join-Path $TestDrive 'modules.json'
        $startup = (ConvertFrom-Json $Startup)
        $startup | Add-Member -NotePropertyName main -NotePropertyValue @{ commands = @('x') }
        @{ schemaVersion = 1; osdcloudWinPE = $startup } | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $file
        $settings = ConvertFrom-OSDCloudWinPEProfile -Path $file
        if ($null -eq $Update) {
            $settings.Contains('Invoke-OSDCloudWinPE:UpdateModule') | Should -BeFalse
            $settings.Contains('Invoke-OSDCloudWinPE:SkipUpdateOSDCloud') | Should -BeFalse
        }
        else {
            @($settings['Invoke-OSDCloudWinPE:UpdateModule']) | Should -Be $Update
            $settings['Invoke-OSDCloudWinPE:SkipUpdateOSDCloud'] | Should -BeTrue
        }
        if ($null -eq $Install) { $settings.Contains('Invoke-OSDCloudWinPE:InstallModule') | Should -BeFalse }
        else { @($settings['Invoke-OSDCloudWinPE:InstallModule']) | Should -Be $Install }
    }

    It 'updates the unpinned required PowerShell Gallery modules with updateRequiresModule' {
        $file = Join-Path $TestDrive 'required-update.json'
        $boot = '"osdcloudBoot":{"requiresModule":["OSD","OSDCloud",{"name":"Pinned","version":"1.2.3"},{"name":"Private","source":"Local"},{"name":"Repo","source":"Contoso"},{"name":"Off","enabled":false},{"name":"Latest","version":"latest"},{"name":"Legacy","source":"Local"}],"installModule":["Legacy","Old"]}'
        ('{"schemaVersion":1,' + $boot + ',"osdcloudWinPE":{"updateModule":["Other","OSD"],"updateRequiresModule":true,"main":{"commands":["x"]}}}') | Set-Content -LiteralPath $file
        $settings = ConvertFrom-OSDCloudWinPEProfile -Path $file
        @($settings['Invoke-OSDCloudWinPE:UpdateModule']) | Should -Be @('Other', 'OSD', 'Latest', 'Old')
        $settings['Invoke-OSDCloudWinPE:SkipUpdateOSDCloud'] | Should -BeTrue
        ('{"schemaVersion":1,' + $boot + ',"osdcloudWinPE":{"updateRequiresModule":true,"main":{"commands":["x"]}}}') | Set-Content -LiteralPath $file
        @((ConvertFrom-OSDCloudWinPEProfile -Path $file)['Invoke-OSDCloudWinPE:UpdateModule']) | Should -Be @('OSD', 'Latest', 'Old', 'OSDCloud')
        ('{"schemaVersion":1,' + $boot + ',"osdcloudWinPE":{"updateModule":[],"updateRequiresModule":false,"main":{"commands":["x"]}}}') | Set-Content -LiteralPath $file
        @((ConvertFrom-OSDCloudWinPEProfile -Path $file)['Invoke-OSDCloudWinPE:UpdateModule']).Count | Should -Be 0
        '{"schemaVersion":1,"osdcloudWinPE":{"updateRequiresModule":"yes","main":{"commands":["x"]}}}' | Set-Content -LiteralPath $file
        { Assert-OSDCloudWinPEProfile -Path $file } | Should -Throw
    }
}

Describe 'OSDCloud WinPE runtime' {
    BeforeEach {
        $env:SystemDrive = 'X:'
        $env:OSDCLOUDWINPE_STARTUP_VERBOSE = $null
        $script:commands = [System.Collections.Generic.List[string]]::new()
        $file = Join-Path $TestDrive 'osdcloudwinpeprofile.json'
        $script:candidate = [pscustomobject]@{ Index = 0; Profile = 'Menu'; Id = '11111111-1111-1111-1111-111111111111'; Path = $file; AssetPath = $TestDrive }
        Mock Get-OSDCloudWinPEProfileCandidates { $script:candidate }
        Mock Initialize-OSDCloudWinPEStartupEnvironment { }
        Mock Initialize-OSDCloudWinPEStartupDrivers { }
        Mock Initialize-OSDCloudWinPEStartupFiles { }
        Mock Initialize-OSDCloudWinPEStartupMain { }
        Mock Import-OSDCloudWinPEStartupAssets { }
        Mock Invoke-OSDCloudWinPEStartupManager { }
        Mock Start-Sleep { }
        Mock Start-Transcript { }
        Mock Stop-Transcript { }
        Mock New-Item { }
        Mock Write-Warning { }
        Mock Write-OSDCloudWinPEStartupStatus { }
        Mock Start-Process {
            $encoded = $ArgumentList[-1]
            $childScript = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($encoded))
            foreach ($command in (Get-TestOSDCloudWinPECommands $childScript)) { $script:commands.Add($command) }
            [pscustomobject]@{ ExitCode = 0 }
        }
        @'
{"schemaVersion":1,"info":{"name":"Menu","author":"Test"},"env":{"OSDCLOUDWINPE_TEST_SITE":"Lab"},"osdcloudWinPE":{"wifi":false,"onScreenKeyboard":false,"ipConfig":false,"updateOSDCloud":false,"main":{"commands":["Write-Output 'Menu'"],"noExit":false}}}
'@ | Set-Content -LiteralPath $file
    }

    It 'applies env and nested startup settings and runs the main phase' {
        Invoke-OSDCloudWinPE
        $env:OSDCLOUDWINPE_TEST_SITE | Should -Be 'Lab'
        $env:OSDCLOUDWINPE_PROFILE | Should -Be 'Menu'
        $script:commands.ToArray() | Should -Be @("Write-Output 'Menu'")
        Should -Invoke Invoke-OSDCloudWinPEStartupManager -Times 0 -Exactly -ParameterFilter { $Step -ne 'WiFi' }
        Should -Invoke Import-OSDCloudWinPEStartupAssets -Times 1 -Exactly
        Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $ArgumentList -notcontains '-NoExit' }
        Should -Invoke Write-Warning -Times 0 -Exactly
    }

    It 'installs missing modules, updates others, and updates OSDCloud once' {
        Invoke-OSDCloudWinPE -InstallModule 'A', 'B' -UpdateModule 'b', 'OSDCloud'
        Should -Invoke Invoke-OSDCloudWinPEStartupManager -Times 1 -Exactly -ParameterFilter { $Step -eq 'InstallModule' -and $Value -eq 'A' }
        Should -Invoke Invoke-OSDCloudWinPEStartupManager -Times 0 -Exactly -ParameterFilter { $Step -eq 'InstallModule' -and $Value -eq 'B' }
        Should -Invoke Invoke-OSDCloudWinPEStartupManager -Times 1 -Exactly -ParameterFilter { $Step -eq 'UpdateModule' -and $Value -eq 'b' }
        Should -Invoke Invoke-OSDCloudWinPEStartupManager -Times 1 -Exactly -ParameterFilter { $Step -eq 'UpdateModule' -and $Value -eq 'OSDCloud' }
    }

    It 'updates profile modules without OSDCloud for a current profile' {
        '{"schemaVersion":1,"info":{"name":"Menu"},"osdcloudWinPE":{"onScreenKeyboard":false,"ipConfig":false,"installModule":["Pinned"],"updateModule":["OSD"],"main":{"commands":["Write-Output ''Menu''"]}}}' |
            Set-Content -LiteralPath $script:candidate.Path
        Invoke-OSDCloudWinPE
        Should -Invoke Invoke-OSDCloudWinPEStartupManager -Times 1 -Exactly -ParameterFilter { $Step -eq 'InstallModule' -and $Value -eq 'Pinned' }
        Should -Invoke Invoke-OSDCloudWinPEStartupManager -Times 1 -Exactly -ParameterFilter { $Step -eq 'UpdateModule' -and $Value -eq 'OSD' }
        Should -Invoke Invoke-OSDCloudWinPEStartupManager -Times 0 -Exactly -ParameterFilter { $Value -eq 'OSDCloud' }
    }

    It 'enables verbose output when OSDCLOUDWINPE_STARTUP_VERBOSE is true' {
        $env:OSDCLOUDWINPE_STARTUP_VERBOSE = 'true'
        Mock Initialize-OSDCloudWinPEStartupEnvironment { Write-Verbose '[Initialize-OSDCloudWinPEStartupEnvironment] Test startup helper verbose output.' }
        $verboseMessages = @(Invoke-OSDCloudWinPE 4>&1 | Where-Object {
            $_ -is [System.Management.Automation.VerboseRecord]
        } | ForEach-Object Message)
        $verboseMessages | Should -Contain '[Invoke-OSDCloudWinPE] Verbose startup output is enabled by OSDCLOUDWINPE_STARTUP_VERBOSE.'
        $verboseMessages | Should -Contain '[Initialize-OSDCloudWinPEStartupEnvironment] Test startup helper verbose output.'
    }

    It 'does not enable verbose output when OSDCLOUDWINPE_STARTUP_VERBOSE is false' {
        $env:OSDCLOUDWINPE_STARTUP_VERBOSE = 'false'
        $verboseMessages = @(Invoke-OSDCloudWinPE 4>&1 | Where-Object {
            $_ -is [System.Management.Automation.VerboseRecord] -and
            $_.Message -eq '[Invoke-OSDCloudWinPE] Verbose startup output is enabled by OSDCLOUDWINPE_STARTUP_VERBOSE.'
        })
        $verboseMessages | Should -BeNullOrEmpty
    }

    It 'stops after the first failed command when the phase error action is Stop' {
        $marker = Join-Path $TestDrive 'stop-continued.txt'
        Mock Start-Process {
            $childScript = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($ArgumentList[-1]))
            & ([scriptblock]::Create($childScript)) 2>$null
            [pscustomobject]@{ ExitCode = 0 }
        }
        {
            Invoke-OSDCloudWinPE -InvokeMainCommand @("throw 'Synthetic failure'", "Set-Content -LiteralPath '$marker' -Value continued") `
                -InvokeMainCommandEA Stop -InvokeMainCommandNoExit:$false
        } | Should -Throw '*InvokeMainCommand*failed commands*'
        Test-Path -LiteralPath $marker | Should -BeFalse
        Should -Invoke Write-OSDCloudWinPEStartupStatus -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'FAIL' -and $Stage -eq 'Commands' -and $Message -eq 'Main commands failed' -and
            "$Detail" -like '*InvokeMainCommand reported one or more failed commands*'
        }
    }

    It 'does not treat a native exit code left by a PowerShell command as a phase failure' {
        Mock Start-Process {
            $childScript = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($ArgumentList[-1]))
            & ([scriptblock]::Create($childScript)) 2>$null
            [pscustomobject]@{ ExitCode = 0 }
        }

        {
            Invoke-OSDCloudWinPE -InvokeMainCommand '& { $global:LASTEXITCODE = -1073741311 }' `
                -InvokeMainCommandEA Stop -InvokeMainCommandNoExit:$false
        } | Should -Not -Throw
        Should -Invoke Write-Warning -Times 0 -Exactly
    }

    It 'still reports a nonzero exit code from a directly invoked native command' {
        Mock Start-Process {
            $childScript = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($ArgumentList[-1]))
            & ([scriptblock]::Create($childScript)) 2>$null
            [pscustomobject]@{ ExitCode = 0 }
        }

        {
            Invoke-OSDCloudWinPE -InvokeMainCommand 'cmd.exe /d /c exit 5' `
                -InvokeMainCommandEA Stop -InvokeMainCommandNoExit:$false
        } | Should -Throw '*InvokeMainCommand*failed commands*'
    }

    It 'continues to later commands and phases when the phase error action is Continue' {
        $marker = Join-Path $TestDrive 'continue-after-failure.txt'
        Mock Start-Process {
            $childScript = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($ArgumentList[-1]))
            & ([scriptblock]::Create($childScript)) 2>$null
            [pscustomobject]@{ ExitCode = 0 }
        }
        Invoke-OSDCloudWinPE -InvokeMainCommand @("throw 'Synthetic failure'", "Set-Content -LiteralPath '$marker' -Value continued") `
            -InvokeMainCommandEA Continue -InvokeMainCommandNoExit:$false
        Get-Content -LiteralPath $marker | Should -BeExactly 'continued'
        Should -Invoke Write-OSDCloudWinPEStartupStatus -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'WARN' -and $Message -like 'Main commands did not finish*' -and "$Detail" -like '*InvokeMainCommand reported*'
        }
        Should -Invoke Write-OSDCloudWinPEStartupStatus -Times 0 -Exactly -ParameterFilter { $Message -eq 'Main commands finished' }
    }

    It 'explains a closed command window and keeps the exit code in the log' {
        Mock Start-Process { [pscustomobject]@{ ExitCode = -1073741510 } }
        Invoke-OSDCloudWinPE
        Should -Invoke Write-OSDCloudWinPEStartupStatus -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'WARN' -and $Message -like 'Main commands stopped: the window was closed*' -and "$Detail" -like '*-1073741510*'
        }
    }

    It 'reports commands as finished only after they succeed' {
        Invoke-OSDCloudWinPE
        Should -Invoke Write-OSDCloudWinPEStartupStatus -Times 1 -Exactly -ParameterFilter { $Status -eq 'PASS' -and $Message -eq 'Main commands finished' }
        Should -Invoke Write-OSDCloudWinPEStartupStatus -Times 1 -Exactly -ParameterFilter { $Status -eq 'HEADING' -and $Message -eq 'Running commands' }
    }

    It 'requires profile authentication before env unlock or selected-profile side effects' -ForEach @(
        @{ Authorize = $true }, @{ Authorize = $false }
    ) {
        $testProfile = Get-Content $script:candidate.Path -Raw | ConvertFrom-Json
        $testProfile | Add-Member password $syntheticToken
        $testProfile | Add-Member encryptedEnv @{ OSDCLOUDWINPE_TEST_UNLOCK = $syntheticToken }
        $testProfile | ConvertTo-Json -Depth 10 | Set-Content $script:candidate.Path
        $script:authorized = $false
        Mock Confirm-OSDCloudWinPEProfilePassword { $script:authorized = $Authorize; $Authorize }
        Mock Unlock-OSDCloudWinPEEnvironment {
            $script:authorized | Should -BeTrue
            [ordered]@{ OSDCLOUDWINPE_TEST_UNLOCK = 'Synthetic unlocked' }
        }
        Mock Import-OSDCloudWinPEStartupAssets { $script:authorized | Should -BeTrue }
        $emptyPassword = [Security.SecureString]::new()
        try { Invoke-OSDCloudWinPE -CLI -ProfilePassword $emptyPassword }
        finally { $emptyPassword.Dispose() }
        Should -Invoke Confirm-OSDCloudWinPEProfilePassword -Times 1 -Exactly -ParameterFilter { $CLI }
        $script:commands.Count | Should -Be ([int]$Authorize)
        Should -Invoke Import-OSDCloudWinPEStartupAssets -Times ([int]$Authorize) -Exactly
        Should -Invoke Unlock-OSDCloudWinPEEnvironment -Times ([int]$Authorize) -Exactly
    }

    It 'returns to selection after unlock cancellation without applying the rejected profile' -ForEach @(
        @{ SingleProfile = $true }, @{ SingleProfile = $false }
    ) {
        $testProfile = Get-Content $script:candidate.Path -Raw | ConvertFrom-Json
        $testProfile | Add-Member password $syntheticToken
        $testProfile | ConvertTo-Json -Depth 10 | Set-Content $script:candidate.Path
        $script:otherCandidate = [pscustomobject]@{
            Index = 0; Profile = 'Other'; Path = Join-Path $TestDrive 'z-other.json'; AssetPath = $null
        }
        '{"schemaVersion":1,"osdcloudWinPE":{"main":{"commands":["Other-Command"]}}}' |
            Set-Content -LiteralPath $script:otherCandidate.Path
        Mock Get-OSDCloudWinPEProfileCandidates {
            $script:candidate
            if (-not $SingleProfile) { $script:otherCandidate }
        }
        $script:selections = 0
        Mock Show-OSDCloudWinPEProfileWindow {
            $script:selections++
            if (-not $SingleProfile -and $script:selections -eq 1) { return $script:candidate }
            $script:commands.Count | Should -Be 0
            if ($SingleProfile) { $script:candidate } else { $script:otherCandidate }
        }
        $script:passwordAttempts = 0
        Mock Confirm-OSDCloudWinPEProfilePassword {
            $script:passwordAttempts++
            $SingleProfile -and $script:passwordAttempts -gt 1
        }
        Invoke-OSDCloudWinPE
        Should -Invoke Confirm-OSDCloudWinPEProfilePassword -Times (1 + [int]$SingleProfile) -Exactly -ParameterFilter { -not $CLI }
        Should -Invoke Import-OSDCloudWinPEStartupAssets -Times ([int]$SingleProfile) -Exactly
        $expectedCommand = if ($SingleProfile) { "Write-Output 'Menu'" } else { 'Other-Command' }
        $script:commands.ToArray() | Should -Be @($expectedCommand)
        if (-not $SingleProfile) {
            Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter { $ArgumentList -notcontains '-NoExit' }
        }
        Should -Invoke Initialize-OSDCloudWinPEStartupEnvironment -Times 1 -Exactly
        Should -Invoke Show-OSDCloudWinPEProfileWindow -Times (1 + [int](-not $SingleProfile)) -Exactly
    }

    It 'imports selected profile assets once without BootPack processing' {
        Invoke-OSDCloudWinPE
        Should -Invoke Import-OSDCloudWinPEStartupAssets -Times 1 -Exactly -ParameterFilter { $Path -eq $TestDrive }
        Should -Invoke Write-OSDCloudWinPEStartupStatus -Times 0 -Exactly -ParameterFilter { $Stage -eq 'Import Packs' }
        $script:commands.ToArray() | Should -Be @("Write-Output 'Menu'")
    }

    It 'allows explicit arguments to override JSON' {
        Invoke-OSDCloudWinPE -SkipIPConfig:$false -InvokeMainCommand @('Explicit')
        Should -Invoke Invoke-OSDCloudWinPEStartupManager -Times 1 -Exactly -ParameterFilter { $Step -eq 'IPConfig' }
        $script:commands.ToArray() | Should -Be @('Explicit')
    }

    It 'offers the console Wi-Fi selector once when no window is shown' -ForEach @(
        @{ Profiles = 0 }, @{ Profiles = 1 }
    ) {
        if ($Profiles -eq 0) { Mock Get-OSDCloudWinPEProfileCandidates { } }
        Mock Show-OSDCloudWinPEProfileWindow { throw 'Must not open a window' }
        Invoke-OSDCloudWinPE
        Should -Invoke Invoke-OSDCloudWinPEStartupManager -Times 1 -Exactly -ParameterFilter { $Step -eq 'WiFi' }
        Should -Invoke Show-OSDCloudWinPEProfileWindow -Times 0 -Exactly
    }

    It 'passes the Wi-Fi state to the window instead of opening the console Wi-Fi selector' {
        Mock Get-OSDCloudWinPEProfileCandidates { $script:candidate; $script:candidate.PSObject.Copy() }
        Mock Test-OSDCloudWinPEStartupWifiAvailable { $true }
        Mock Test-OSDCloudWinPEStartupNetworkConnected { $false }
        Mock Show-OSDCloudWinPEProfileWindow { $script:candidate }
        Invoke-OSDCloudWinPE
        Should -Invoke Show-OSDCloudWinPEProfileWindow -Times 1 -Exactly -ParameterFilter { $WifiAvailable -and -not $NetworkConnected }
        Should -Invoke Invoke-OSDCloudWinPEStartupManager -Times 0 -Exactly -ParameterFilter { $Step -eq 'WiFi' }
    }

    It 'treats the network as connected when Wi-Fi is unavailable' {
        Mock Get-OSDCloudWinPEProfileCandidates { $script:candidate; $script:candidate.PSObject.Copy() }
        Mock Test-OSDCloudWinPEStartupNetworkConnected { throw 'Must not test the network' }
        Mock Show-OSDCloudWinPEProfileWindow { $script:candidate }
        Invoke-OSDCloudWinPE
        Should -Invoke Show-OSDCloudWinPEProfileWindow -Times 1 -Exactly -ParameterFilter { -not $WifiAvailable -and $NetworkConnected }
        Should -Invoke Test-OSDCloudWinPEStartupNetworkConnected -Times 0 -Exactly
    }

    It 'runs deployment when there are no profiles' {
        Mock Get-OSDCloudWinPEProfileCandidates { }
        Invoke-OSDCloudWinPE
        $script:commands.ToArray() | Should -Be @('Import-Module -Name OSDCloud -DisableNameChecking -ErrorAction Stop', 'Deploy-OSDCloud')
    }

    It 'does not run startup checks or commands when the startup section is disabled' {
        '{"schemaVersion":1,"osdcloudWinPE":{"enabled":false,"main":{"commands":["Do-Not-Run"]}}}' |
            Set-Content -LiteralPath $script:candidate.Path
        Invoke-OSDCloudWinPE
        $script:commands.Count | Should -Be 0
        Should -Invoke Invoke-OSDCloudWinPEStartupManager -Times 0 -Exactly -ParameterFilter { $Step -ne 'WiFi' }
    }

    It 'stops on malformed selected JSON without running deployment' {
        '{broken' | Set-Content -LiteralPath $script:candidate.Path
        Invoke-OSDCloudWinPE
        $script:commands.Count | Should -Be 0
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*Failed to load profile*' }
    }

    It 'does not start anything outside WinPE' {
        $env:SystemDrive = 'C:'
        Invoke-OSDCloudWinPE
        $script:commands.Count | Should -Be 0
        Should -Invoke Initialize-OSDCloudWinPEStartupEnvironment -Times 0 -Exactly
    }

    It 'does not default to deployment after profile discovery fails' {
        Mock Get-OSDCloudWinPEProfileCandidates { throw 'Invalid profile JSON' }
        Invoke-OSDCloudWinPE
        $script:commands.Count | Should -Be 0
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*Profile discovery failed*' }
    }

    It 'supports multiple-profile CLI selection without opening a window' {
        $script:otherCandidate = [pscustomobject]@{
            Index = 0; Profile = 'Other'; Path = Join-Path $TestDrive 'z-other.json'; AssetPath = $null
        }
        '{"schemaVersion":1,"osdcloudWinPE":{"main":{"commands":["Other-Command"]}}}' |
            Set-Content -LiteralPath $script:otherCandidate.Path
        Mock Get-OSDCloudWinPEProfileCandidates { $script:candidate; $script:otherCandidate }
        $script:consoleSelections = [Collections.Generic.Queue[string]]::new()
        foreach ($choice in @('', 'q', '2')) { $script:consoleSelections.Enqueue($choice) }
        Mock Read-Host { $script:consoleSelections.Dequeue() }
        Mock Show-OSDCloudWinPEProfileWindow { throw 'Must not open a window' }
        Invoke-OSDCloudWinPE -CLI
        $script:commands.ToArray() | Should -Be @('Other-Command')
        Should -Invoke Show-OSDCloudWinPEProfileWindow -Times 0 -Exactly
        Should -Invoke Read-Host -Times 3 -Exactly
        Should -Invoke Invoke-OSDCloudWinPEStartupManager -Times 1 -Exactly -ParameterFilter { $Step -eq 'WiFi' }
    }

    It 'lists profiles by name, not by path' {
        $named = @(
            [pscustomobject]@{ Index = 0; Profile = 'PowerShell'; Path = 'X:\b\osdcloudwinpeprofile.json'; AssetPath = $null }
            [pscustomobject]@{ Index = 0; Profile = 'Application Workspace Demo'; Path = 'X:\c\osdcloudwinpeprofile.json'; AssetPath = $null }
            [pscustomobject]@{ Index = 0; Profile = 'OSDCloud'; Path = 'X:\a\osdcloudwinpeprofile.json'; AssetPath = $null }
        )
        Mock Get-OSDCloudWinPEProfileCandidates { $named }
        Mock Show-OSDCloudWinPEProfileWindow {
            $script:shownProfiles = @($Profiles)
            $script:candidate
        }
        Invoke-OSDCloudWinPE
        $script:shownProfiles.Profile | Should -Be @('Application Workspace Demo', 'OSDCloud', 'PowerShell')
        $script:shownProfiles.Index | Should -Be @(1, 2, 3)
    }

    It 'lists ordered profiles first, then unlisted profiles by name' {
        $ordered = @(
            [pscustomobject]@{ Index = 0; Profile = 'Alpha'; Path = 'X:\a\osdcloudwinpeprofile.json'; AssetPath = $null; RootIndex = 0; OrderIndex = [int]::MaxValue }
            [pscustomobject]@{ Index = 0; Profile = 'Zulu'; Path = 'X:\z\osdcloudwinpeprofile.json'; AssetPath = $null; RootIndex = 0; OrderIndex = 0 }
            [pscustomobject]@{ Index = 0; Profile = 'Mike'; Path = 'X:\m\osdcloudwinpeprofile.json'; AssetPath = $null; RootIndex = 0; OrderIndex = 1 }
            [pscustomobject]@{ Index = 0; Profile = 'Bravo'; Path = 'C:\b\osdcloudwinpeprofile.json'; AssetPath = $null; RootIndex = 1; OrderIndex = 0 }
        )
        Mock Get-OSDCloudWinPEProfileCandidates { $ordered }
        Mock Show-OSDCloudWinPEProfileWindow {
            $script:shownProfiles = @($Profiles)
            $script:candidate
        }
        Invoke-OSDCloudWinPE
        $script:shownProfiles.Profile | Should -Be @('Zulu', 'Mike', 'Alpha', 'Bravo')
    }

    It 'requires a profile choice instead of exiting on a dismissed selector' {
        Mock Get-OSDCloudWinPEProfileCandidates { $script:candidate; $script:candidate.PSObject.Copy() }
        $script:selections = 0
        Mock Show-OSDCloudWinPEProfileWindow {
            $script:selections++
            if ($script:selections -gt 1) { $script:candidate }
        }
        Invoke-OSDCloudWinPE
        $script:commands.ToArray() | Should -Be @("Write-Output 'Menu'")
        Should -Invoke Show-OSDCloudWinPEProfileWindow -Times 2 -Exactly
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*Select a profile to continue*' }
    }

    It 'unlocks before selected assets, overrides asset env, and restores after every phase' {
        $saved = $env:OSDCLOUDWINPE_TEST_UNLOCK
        try {
            $env:OSDCLOUDWINPE_TEST_UNLOCK = 'Synthetic original'
            $testProfile = Get-Content $script:candidate.Path -Raw | ConvertFrom-Json
            $testProfile | Add-Member encryptedEnv @{ OSDCLOUDWINPE_TEST_UNLOCK = $syntheticToken }
            $testProfile | ConvertTo-Json -Depth 10 | Set-Content $script:candidate.Path
            Mock Unlock-OSDCloudWinPEEnvironment {
                $env:OSDCLOUDWINPE_TEST_UNLOCK | Should -BeExactly 'Synthetic original'
                [ordered]@{ OSDCLOUDWINPE_TEST_UNLOCK = 'Synthetic unlocked' }
            }
            Mock Import-OSDCloudWinPEStartupAssets { $env:OSDCLOUDWINPE_TEST_UNLOCK = 'Synthetic asset' }
            Mock Start-Process {
                $env:OSDCLOUDWINPE_TEST_UNLOCK | Should -BeExactly 'Synthetic unlocked'
                [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($ArgumentList[-1])) | Should -Not -Match 'Synthetic unlocked'
                [pscustomobject]@{ ExitCode = 0 }
            }
            Invoke-OSDCloudWinPE -InvokeStartupCommand 'Synthetic-Startup' -InvokeShutdownCommand 'Synthetic-Shutdown'
            Should -Invoke Start-Process -Times 3 -Exactly
            Should -Invoke Unlock-OSDCloudWinPEEnvironment -Times 1 -Exactly
            $env:OSDCLOUDWINPE_TEST_UNLOCK | Should -BeExactly 'Synthetic original'
        }
        finally { $env:OSDCLOUDWINPE_TEST_UNLOCK = $saved }
    }

    It 'restores absent variables after initialization or child failures' -ForEach @(
        @{ Failure = 'Asset' }, @{ Failure = 'Child' }
    ) {
        $saved = $env:OSDCLOUDWINPE_TEST_UNLOCK
        try {
            [Environment]::SetEnvironmentVariable('OSDCLOUDWINPE_TEST_UNLOCK', $null, 'Process')
            $testProfile = Get-Content $script:candidate.Path -Raw | ConvertFrom-Json
            $testProfile | Add-Member encryptedEnv @{ OSDCLOUDWINPE_TEST_UNLOCK = $syntheticToken }
            $testProfile | ConvertTo-Json -Depth 10 | Set-Content $script:candidate.Path
            Mock Unlock-OSDCloudWinPEEnvironment { [ordered]@{ OSDCLOUDWINPE_TEST_UNLOCK = 'Synthetic unlocked' } }
            if ($Failure -eq 'Asset') {
                Mock Import-OSDCloudWinPEStartupAssets { $env:OSDCLOUDWINPE_TEST_UNLOCK = 'Synthetic asset'; throw 'Synthetic asset failure' }
            }
            else {
                Mock Start-Process { [pscustomobject]@{ ExitCode = 1 } }
            }
            { Invoke-OSDCloudWinPE -InvokeMainCommandEA Stop } | Should -Throw
            [Environment]::GetEnvironmentVariable('OSDCLOUDWINPE_TEST_UNLOCK', 'Process') | Should -BeNullOrEmpty
            Should -Invoke Stop-Transcript -Times 1 -Exactly
        }
        finally { $env:OSDCLOUDWINPE_TEST_UNLOCK = $saved }
    }

    It 'restores environment on a pipeline interruption in an isolated Windows PowerShell process' {
        $testProfile = Get-Content $script:candidate.Path -Raw | ConvertFrom-Json
        $testProfile | Add-Member encryptedEnv @{ OSDCLOUDWINPE_TEST_UNLOCK = $syntheticToken }
        $testProfile | ConvertTo-Json -Depth 10 | Set-Content $script:candidate.Path
        $scriptPath = Join-Path $TestDrive 'interrupt.ps1'
        $resultPath = Join-Path $TestDrive 'interrupt-result.txt'
        @'
param($ModulePath, $ProfilePath, $ResultPath)
$ErrorActionPreference = 'Stop'
$module = Import-Module $ModulePath -PassThru
& $module {
    param($ProfilePath, $ResultPath)
    $script:testProfilePath = $ProfilePath
    $script:transcriptStopped = $false
    $script:profileCommandsLaunched = $false
    $env:SystemDrive = 'X:'
    $env:OSDCLOUDWINPE_TEST_UNLOCK = 'Synthetic original'
    function script:Get-OSDCloudWinPEProfileCandidates { [pscustomobject]@{ Index = 0; Path = $script:testProfilePath; AssetPath = (Split-Path $script:testProfilePath) } }
    function script:Initialize-OSDCloudWinPEStartupEnvironment { }
    function script:Initialize-OSDCloudWinPEStartupDrivers { }
    function script:Initialize-OSDCloudWinPEStartupFiles { }
    function script:Initialize-OSDCloudWinPEStartupMain { }
    function script:Start-Sleep { }
    function script:New-Item { }
    function script:Start-Transcript { }
    function script:Stop-Transcript { $script:transcriptStopped = $true }
    function script:Start-Process { $script:profileCommandsLaunched = $true; throw 'Unexpected child launch' }
    function script:Unlock-OSDCloudWinPEEnvironment { [ordered]@{ OSDCLOUDWINPE_TEST_UNLOCK = 'Synthetic unlocked' } }
    function script:Import-OSDCloudWinPEStartupAssets {
        $script:interruptedAfterUnlock = $true
        $env:OSDCLOUDWINPE_TEST_UNLOCK = 'Synthetic asset'
        throw [System.Management.Automation.PipelineStoppedException]::new()
    }
    try { Invoke-OSDCloudWinPE }
    finally {
        $restored = $env:OSDCLOUDWINPE_TEST_UNLOCK -ceq 'Synthetic original' -and $script:transcriptStopped -and $script:interruptedAfterUnlock -and -not $script:profileCommandsLaunched
        [IO.File]::WriteAllText($ResultPath, [string]$restored)
    }
} $ProfilePath $ResultPath
'@ | Set-Content -LiteralPath $scriptPath
        $modulePath = Join-Path $PSScriptRoot '..\OSDCloudWinPE.psd1'
        $output = & "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -File $scriptPath $modulePath $script:candidate.Path $resultPath 2> (Join-Path $TestDrive 'interrupt.stderr')
        Get-Content -LiteralPath $resultPath | Should -BeExactly 'True'
    }

    It 'passes unlocked variables to a real Windows PowerShell child without embedding their values' {
        $saved = $env:OSDCLOUDWINPE_TEST_UNLOCK
        $password = ConvertTo-SecureString 'Synthetic integration password' -AsPlainText -Force
        try {
            $env:OSDCLOUDWINPE_TEST_UNLOCK = 'Synthetic original'
            $testProfile = Get-Content $script:candidate.Path -Raw | ConvertFrom-Json
            $token = Invoke-OSDCloudWinPEProfileStringCrypto -InputString 'Synthetic inherited' -Password $password
            $testProfile | Add-Member encryptedEnv @{ OSDCLOUDWINPE_TEST_UNLOCK = $token }
            $testProfile | ConvertTo-Json -Depth 10 | Set-Content $script:candidate.Path
            $script:childErrorPath = Join-Path $TestDrive 'inheritance.stderr'
            Mock Start-Process {
                $child = & $script:realStartProcess -FilePath $FilePath -ArgumentList $ArgumentList -PassThru -Wait -WindowStyle Hidden -RedirectStandardError $script:childErrorPath
                if ($child.ExitCode -ne 0) { throw (Get-Content $script:childErrorPath -Raw) }
                $child
            }
            $resultPath = Join-Path $TestDrive 'child-environment.txt'
            $command = "[IO.File]::WriteAllText('$($resultPath.Replace("'", "''"))', `$env:OSDCLOUDWINPE_TEST_UNLOCK)"
            Invoke-OSDCloudWinPE -EnvironmentPassword $password -InvokeMainCommand $command -InvokeMainCommandNoExit:$false -InvokeMainCommandEA Stop
            Get-Content -LiteralPath $resultPath | Should -BeExactly 'Synthetic inherited'
            $env:OSDCLOUDWINPE_TEST_UNLOCK | Should -BeExactly 'Synthetic original'
        }
        finally { $env:OSDCLOUDWINPE_TEST_UNLOCK = $saved; $password.Dispose() }
    }

    It 'does not run selected assets or child commands after a cancelled or failed unlock' -ForEach @(
        @{ Cancel = $true }, @{ Cancel = $false }
    ) {
        $testProfile = Get-Content $script:candidate.Path -Raw | ConvertFrom-Json
        $testProfile | Add-Member encryptedEnv @{ OSDCLOUDWINPE_TEST_UNLOCK = $syntheticToken }
        $testProfile | ConvertTo-Json -Depth 10 | Set-Content $script:candidate.Path
        Mock Unlock-OSDCloudWinPEEnvironment {
            if ($Cancel) { throw [OperationCanceledException]::new('Synthetic cancellation') }
            throw [Security.Cryptography.CryptographicException]::new('Synthetic authentication failure')
        }
        if ($Cancel) { Invoke-OSDCloudWinPE }
        else { { Invoke-OSDCloudWinPE } | Should -Throw }
        Should -Invoke Import-OSDCloudWinPEStartupAssets -Times 0 -Exactly
        Should -Invoke Start-Process -Times 0 -Exactly
        Should -Invoke Stop-Transcript -Times 1 -Exactly
    }

    It 'forwards an explicit SecureString without owning or disposing it' {
        $testProfile = Get-Content $script:candidate.Path -Raw | ConvertFrom-Json
        $testProfile | Add-Member password $syntheticToken
        $testProfile | Add-Member encryptedEnv @{ OSDCLOUDWINPE_TEST_UNLOCK = $syntheticToken }
        $testProfile | ConvertTo-Json -Depth 10 | Set-Content $script:candidate.Path
        $script:suppliedPassword = ConvertTo-SecureString 'Synthetic supplied' -AsPlainText -Force
        try {
            Mock Confirm-OSDCloudWinPEProfilePassword {
                [object]::ReferenceEquals($Password, $script:suppliedPassword) | Should -BeTrue
                $true
            }
            Mock Unlock-OSDCloudWinPEEnvironment {
                [object]::ReferenceEquals($Password, $script:suppliedPassword) | Should -BeTrue
                [ordered]@{ OSDCLOUDWINPE_TEST_UNLOCK = 'Synthetic unlocked' }
            }
            Invoke-OSDCloudWinPE -EnvironmentPassword $script:suppliedPassword -ProfilePassword $script:suppliedPassword
            Should -Invoke Confirm-OSDCloudWinPEProfilePassword -Times 1 -Exactly -ParameterFilter { $Password.Length -gt 0 }
            Should -Invoke Unlock-OSDCloudWinPEEnvironment -Times 1 -Exactly -ParameterFilter { $Password.Length -gt 0 }
            $script:suppliedPassword.Length | Should -BeGreaterThan 0
        }
        finally { $script:suppliedPassword.Dispose() }
    }
}

Describe 'OSDCloud WinPE discovery' {
    It 'searches only OSDCloud profile roots with X first followed by C through Z' {
        $script:searchedRoots = [System.Collections.Generic.List[string]]::new()
        Mock Test-Path {
            $script:searchedRoots.Add($LiteralPath)
            $false
        }
        @(Get-OSDCloudWinPEProfileCandidates).Count | Should -Be 0
        $expected = @('X:\OSDCloud\winpe-profiles') + @(
            [char[]](67..90) | Where-Object { $_ -ne 'X' } |
                ForEach-Object { '{0}:\OSDCloud\winpe-profiles' -f $_ }
        )
        $script:searchedRoots.ToArray() | Should -Be $expected
    }

    It 'uses info identity, ignores legacy JSON and deduplicates GUIDs' {
        $root = Join-Path $TestDrive 'OSDCloud\winpe-profiles'
        $null = New-Item -ItemType Directory -Path (Join-Path $root 'Folder'), (Join-Path $root 'Legacy'), (Join-Path $root 'Duplicate') -Force
        $json = '{"schemaVersion":1,"info":{"name":"Display Name","id":"11111111-1111-1111-1111-111111111111"}}'
        $json | Set-Content -LiteralPath (Join-Path $root 'Folder\osdcloudwinpeprofile.json')
        $json | Set-Content -LiteralPath (Join-Path $root 'Duplicate\osdcloudwinpeprofile.json')
        '{}' | Set-Content -LiteralPath (Join-Path $root 'Legacy\winpestartup.json')
        $createdDrive = -not (Get-PSDrive -Name X -ErrorAction SilentlyContinue)
        if ($createdDrive) { $null = New-PSDrive -Name X -PSProvider FileSystem -Root $TestDrive }
        Mock Test-Path { $LiteralPath -eq 'X:\OSDCloud\winpe-profiles' } -ParameterFilter { $LiteralPath -match '^[A-Z]:\\OSDCloud\\winpe-profiles$' }
        try { $items = @(Get-OSDCloudWinPEProfileCandidates) }
        finally { if ($createdDrive) { Remove-PSDrive -Name X } }
        $items.Count | Should -Be 1
        $items[0].Profile | Should -Be 'Display Name'
        $items[0].Id | Should -Be '11111111-1111-1111-1111-111111111111'
        $items[0].Path | Should -Match 'osdcloudwinpeprofile.json$'
    }

    It 'applies order.json and puts unlisted or malformed-order profiles after' {
        $base = Join-Path $TestDrive 'ordered'
        $root = Join-Path $base 'OSDCloud\winpe-profiles'
        $ids = @{ a = 'aaaaaaaa-0000-0000-0000-000000000001'; b = 'bbbbbbbb-0000-0000-0000-000000000002'; c = 'cccccccc-0000-0000-0000-000000000003' }
        foreach ($name in $ids.Keys) {
            $null = New-Item -ItemType Directory -Path (Join-Path $root $name) -Force
            '{{"schemaVersion":1,"info":{{"name":"{0}","id":"{1}"}}}}' -f $name, $ids[$name] |
                Set-Content -LiteralPath (Join-Path $root "$name\osdcloudwinpeprofile.json")
        }
        $createdDrive = -not (Get-PSDrive -Name X -ErrorAction SilentlyContinue)
        if ($createdDrive) { $null = New-PSDrive -Name X -PSProvider FileSystem -Root $base }
        Mock Test-Path { $LiteralPath -eq 'X:\OSDCloud\winpe-profiles' } -ParameterFilter { $LiteralPath -match '^[A-Z]:\\OSDCloud\\winpe-profiles$' }
        Mock Write-Warning { }
        try {
            ('{{"schemaVersion":1,"profiles":["{0}","{1}"]}}' -f $ids.c.ToUpper(), $ids.a) |
                Set-Content -LiteralPath (Join-Path $root 'order.json')
            $ordered = @(Get-OSDCloudWinPEProfileCandidates | Sort-Object RootIndex, OrderIndex, Profile, Path)
            '{ not json' | Set-Content -LiteralPath (Join-Path $root 'order.json')
            $fallback = @(Get-OSDCloudWinPEProfileCandidates | Sort-Object RootIndex, OrderIndex, Profile, Path)
        }
        finally { if ($createdDrive) { Remove-PSDrive -Name X } }
        $ordered.Profile | Should -Be @('c', 'a', 'b')
        $ordered[2].OrderIndex | Should -Be ([int]::MaxValue)
        $fallback.Profile | Should -Be @('a', 'b', 'c')
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*Ignoring profile order*' }
    }
}
