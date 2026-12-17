BeforeDiscovery {
    Import-Module (Join-Path $PSScriptRoot 'OSDCloudWinPE.psd1') -Force -ErrorAction Stop
}

BeforeAll {
    $script:moduleRoot = $PSScriptRoot
    Import-Module (Join-Path $moduleRoot 'OSDCloudWinPE.psd1') -Force -ErrorAction Stop
    $script:windowsPowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
}

AfterAll {
    Remove-Module OSDCloudWinPE -Force -ErrorAction SilentlyContinue
}

Describe 'Standalone OSDCloud WinPE process isolation' {
    It 'keeps command ownership out of the parent manifest and all runtime files in the payload inventory' {
        $parentManifest = Import-PowerShellDataFile (Join-Path $moduleRoot '..\..\..\OSDCloud.psd1') -ErrorAction Stop
        $parentManifest.FunctionsToExport | Should -Not -Contain 'Invoke-OSDCloudWinPE'
        $parentManifest.FunctionsToExport | Should -Not -Contain 'Test-OSDCloudWinPE'
        $manifest = Import-PowerShellDataFile (Join-Path $moduleRoot 'OSDCloudWinPE.psd1')
        foreach ($file in @(Get-ChildItem (Join-Path $moduleRoot 'private'), (Join-Path $moduleRoot 'public') -Filter '*.ps1' -File |
                    Where-Object { $_.Name -notlike '*.Tests.ps1' })) {
            $relativePath = $file.FullName.Substring($moduleRoot.Length + 1)
            $manifest.FileList | Should -Contain $relativePath
        }
    }

    It 'imports a relocated payload without OSDCloud or startup side effects' {
        $isolatedRoot = Join-Path $TestDrive "relocated O'Brien\OSDCloudWinPE"
        $null = New-Item -Path $isolatedRoot -ItemType Directory -Force
        Copy-Item -Path (Join-Path $moduleRoot '*') -Destination $isolatedRoot -Recurse -Force
        $manifestPath = (Join-Path $isolatedRoot 'OSDCloudWinPE.psd1').Replace("'", "''")
        $child = @"
Import-Module Microsoft.PowerShell.Management, Microsoft.PowerShell.Utility -ErrorAction Stop
`$env:PSModulePath = Join-Path `$PSHOME 'Modules'
`$PSModuleAutoLoadingPreference = 'None'
function global:Start-Process { throw 'Unexpected process launch during import' }
function global:Start-Transcript { throw 'Unexpected startup during import' }
`$module = Import-Module '$manifestPath' -PassThru -ErrorAction Stop
if (Get-Module OSDCloud) { throw 'OSDCloud was loaded' }
`$commands = @(Get-Command -Module OSDCloudWinPE)
if (`$commands.Count -ne 4) { throw 'Unexpected exports' }
`$scriptText = & `$module { New-OSDCloudWinPEChildCommand -Command '(Get-Command Initialize-OSDCloudWinPEStartupEnvironment).ModuleName' -Private }
`$encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes(`$scriptText))
`$result = & '$windowsPowerShell' -NoProfile -EncodedCommand `$encoded
if (`$LASTEXITCODE -ne 0 -or `$result -ne 'OSDCloudWinPE') { throw 'Private child helper did not resolve' }
'isolated-import-and-child-ok'
"@
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($child))
        $result = & $windowsPowerShell -NoProfile -EncodedCommand $encoded
        $LASTEXITCODE | Should -Be 0
        $result | Should -Be 'isolated-import-and-child-ok'
    }

    Describe 'Standalone OSDCloud WinPE bundled profiles' {
        InModuleScope OSDCloudWinPE {
            It 'validates every bundled profile without changing command or environment types' {
                $moduleRoot = Split-Path $script:OSDCloudWinPEModulePath -Parent
                $roots = @(
                    (Join-Path $moduleRoot 'core\winpe-content\winpe-profiles'),
                    (Join-Path $moduleRoot '..\..\winpe-content\winpe-profiles')
                )
                foreach ($root in $roots) {
                    foreach ($file in @(Get-ChildItem $root -Filter osdcloudwinpeprofile.json -Recurse -File)) {
                        { Assert-OSDCloudWinPEProfile -Path $file.FullName } | Should -Not -Throw
                        $testProfile = Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json
                        (Split-Path -Path $file.DirectoryName -Leaf) | Should -BeExactly $testProfile.info.id
                        ConvertFrom-OSDCloudWinPEProfile -Path $file.FullName |
                            Should -BeOfType ([System.Collections.Specialized.OrderedDictionary])
                    }
                }
            }
        }
    }

    Describe 'Standalone OSDCloud WinPE shell initialization' {
        InModuleScope OSDCloudWinPE {
            It 'keeps ungated shell setup without discovering licensed assets' {
                $savedEnvironment = @{}
                foreach ($name in @('SystemDrive', 'APPDATA', 'HOMEDRIVE', 'HOMEPATH', 'LOCALAPPDATA', 'USERPROFILE')) {
                    $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
                }
                try {
                    $env:SystemDrive = 'X:'
                    foreach ($name in @('APPDATA', 'HOMEDRIVE', 'HOMEPATH', 'LOCALAPPDATA', 'USERPROFILE')) {
                        [Environment]::SetEnvironmentVariable($name, $null, 'Process')
                    }
                    $script:startupRegistryValues = @{}
                    $script:startupFolders = @{}
                    Mock Test-OSDCloudWinPEStartupAssetLicense { $false }
                    Mock Get-ChildItem { throw 'Unexpected licensed discovery' }
                    Mock Import-OSDCloudWinPEStartupAssets { throw 'Unexpected licensed import' }
                    Mock Test-Path {
                        $script:startupFolders.ContainsKey([string]$LiteralPath)
                    }
                    Mock New-Item { $script:startupFolders[[string]$Path] = $true }
                    Mock Get-Item {
                        $key = [pscustomobject]@{ Values = $script:startupRegistryValues }
                        $key | Add-Member -MemberType ScriptMethod -Name GetValue -Value {
                            param ($Name, $DefaultValue)
                            if ($this.Values.ContainsKey($Name)) { return $this.Values[$Name] }
                            return $DefaultValue
                        }
                        $key
                    }
                    Mock Set-ItemProperty { $script:startupRegistryValues[$Name] = $Value }
                    Mock Join-Path { ([string]$Path).TrimEnd('\') + '\' + $ChildPath }
                    $missingMessages = @(Initialize-OSDCloudWinPEStartupEnvironment -Verbose 4>&1 |
                        Where-Object { $_ -is [System.Management.Automation.VerboseRecord] } | ForEach-Object Message)
                    @($missingMessages | Where-Object { $_ -like "*Created process environment variable 'USERPROFILE' because it was missing:*" }) |
                        Should -Not -BeNullOrEmpty
                    @($missingMessages | Where-Object { $_ -like '*Created process environment variable *because it was missing:*' }).Count |
                        Should -Be 5
                    @($missingMessages | Where-Object { $_ -like '*Created shell folder because it was missing:*' }).Count |
                        Should -Be 6
                    @($missingMessages | Where-Object { $_ -like '*Set registry *because it was missing:*' }).Count |
                        Should -Be 2
                    $missingMessages | Should -Contain '[Initialize-OSDCloudWinPEStartupEnvironment] Set registry ExecutionPolicy because it was missing: Bypass'
                    $env:USERPROFILE | Should -Be 'X:\windows\system32\config\systemprofile'
                    Should -Invoke Set-ItemProperty -Times 2 -Exactly
                    $existingMessages = @(Initialize-OSDCloudWinPEStartupEnvironment -Verbose 4>&1 |
                        Where-Object { $_ -is [System.Management.Automation.VerboseRecord] } | ForEach-Object Message)
                    $existingMessages | Should -BeNullOrEmpty
                    Should -Invoke Set-ItemProperty -Times 2 -Exactly
                    [Environment]::SetEnvironmentVariable('APPDATA', 'C:\Incorrect', 'Process')
                    $script:startupRegistryValues['USERDATA'] = 'C:\Incorrect'
                    $correctionMessages = @(Initialize-OSDCloudWinPEStartupEnvironment -Verbose 4>&1 |
                        Where-Object { $_ -is [System.Management.Automation.VerboseRecord] } | ForEach-Object Message)
                    @($correctionMessages | Where-Object { $_ -like "*Corrected process environment variable 'APPDATA' from 'C:\Incorrect' to '*" }) |
                        Should -Not -BeNullOrEmpty
                    @($correctionMessages | Where-Object { $_ -like "*Corrected registry USERDATA from 'C:\Incorrect' to '*" }) |
                        Should -Not -BeNullOrEmpty
                    Should -Invoke Set-ItemProperty -Times 3 -Exactly
                    Should -Invoke Get-ChildItem -Times 0 -Exactly
                    Should -Invoke Import-OSDCloudWinPEStartupAssets -Times 0 -Exactly
                }
                finally {
                    foreach ($name in $savedEnvironment.Keys) {
                        [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
                    }
                }
            }
        }
    }

    Describe 'OSDCloud WinPE startup asset search diagnostics' {
        InModuleScope OSDCloudWinPE {
            It 'reports full paths for each requested asset search' {
                $sourcePath = 'X:\WinpeStartup\core\osdcloudboot'
                Mock Test-OSDCloudWinPEStartupAssetLicense { $true }
                Mock Test-Path { $false }
                Mock Start-Process { throw 'No assets should be imported' }
                Mock Join-Path { ([string]$Path).TrimEnd('\') + '\' + $ChildPath }

                $messages = @(Import-OSDCloudWinPEStartupAssets -Path @($sourcePath) `
                    -AssetType @('Environment', 'Registry', 'Certificate') -SystemDrive 'X:' -Verbose 4>&1 |
                    Where-Object { $_ -is [System.Management.Automation.VerboseRecord] } |
                    ForEach-Object Message)

                $messages | Should -Contain "[Import-OSDCloudWinPEStartupAssets] $sourcePath\*.env"
                $messages | Should -Contain "[Import-OSDCloudWinPEStartupAssets] $sourcePath\winpe-reg"
                $messages | Should -Contain "[Import-OSDCloudWinPEStartupAssets] $sourcePath\winpe-root-cer"
                Should -Invoke Start-Process -Times 0 -Exactly

                $emptyPathMessages = @(Import-OSDCloudWinPEStartupAssets -Path @() `
                    -AssetType @('Environment', 'Registry', 'Certificate') -SystemDrive 'X:' -Verbose 4>&1 |
                    Where-Object { $_ -is [System.Management.Automation.VerboseRecord] } |
                    ForEach-Object Message)
                $emptyPathMessages | Should -BeNullOrEmpty
            }
        }
    }

    Describe 'OSDCloud WinPE Core asset root diagnostics' {
        InModuleScope OSDCloudWinPE {
            It 'reports the full Core root when it has no source folders' {
                $savedEnvironment = @{}
                foreach ($name in @('SystemDrive', 'APPDATA', 'HOMEDRIVE', 'HOMEPATH', 'LOCALAPPDATA', 'USERPROFILE')) {
                    $savedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
                }
                try {
                    $env:SystemDrive = 'X:'
                    $script:startupRegistryValues = @{
                        USERDATA       = 'X:\Windows\System32\Config\SystemProfile'
                        ExecutionPolicy = 'Bypass'
                    }
                    Mock Test-OSDCloudWinPEStartupAssetLicense { $true }
                    Mock Test-Path {
                        [string]$LiteralPath -ne 'X:\WinpeStartup\core'
                    }
                    Mock Import-OSDCloudWinPEStartupAssets { }
                    Mock Join-Path { ([string]$Path).TrimEnd('\') + '\' + $ChildPath }
                    Mock Get-Item {
                        $key = [pscustomobject]@{ Values = $script:startupRegistryValues }
                        $key | Add-Member -MemberType ScriptMethod -Name GetValue -Value {
                            param ($Name, $DefaultValue)
                            if ($this.Values.ContainsKey($Name)) { return $this.Values[$Name] }
                            return $DefaultValue
                        }
                        $key
                    }
                    Mock Set-ItemProperty { }

                    $messages = @(Initialize-OSDCloudWinPEStartupEnvironment -Verbose 4>&1 |
                        Where-Object { $_ -is [System.Management.Automation.VerboseRecord] } |
                        ForEach-Object Message)

                    $messages | Should -Contain '[Initialize-OSDCloudWinPEStartupEnvironment] X:\WinpeStartup\core'
                    @($messages | Where-Object { $_ -like '*no source folders found*' }) | Should -BeNullOrEmpty
                    Should -Invoke Import-OSDCloudWinPEStartupAssets -Times 2 -Exactly
                }
                finally {
                    foreach ($name in $savedEnvironment.Keys) {
                        [Environment]::SetEnvironmentVariable($name, $savedEnvironment[$name], 'Process')
                    }
                }
            }
        }
    }

    Describe 'OSDCloud WinPE startup driver search diagnostics' {
        InModuleScope OSDCloudWinPE {
            It 'logs the full driver folder checked on each drive' {
                $originalSystemDrive = $env:SystemDrive
                try {
                    $env:SystemDrive = 'X:'
                    Mock Test-Path { $false }

                    $messages = @(Initialize-OSDCloudWinPEStartupDrivers -Verbose 4>&1 |
                        Where-Object { $_ -is [System.Management.Automation.VerboseRecord] } |
                        ForEach-Object Message)

                    $messages | Should -Contain '[Initialize-OSDCloudWinPEStartupDrivers] Driver folder: C:\WinpeStartup\Drivers'
                    $messages | Should -Contain '[Initialize-OSDCloudWinPEStartupDrivers] Driver folder: Z:\WinpeStartup\Drivers'
                    Should -Invoke Test-Path -Times 24 -Exactly
                }
                finally {
                    $env:SystemDrive = $originalSystemDrive
                }
            }
        }
    }

    It 'reports a missing OSDCloud action dependency as a child failure' {
        $command = & (Get-Module OSDCloudWinPE) {
            New-OSDCloudWinPEChildCommand -Command @'
$env:PSModulePath = Join-Path $env:TEMP ('OSDCloudWinPEAbsent-' + [guid]::NewGuid().ToString('N'))
Import-Module -Name OSDCloud -ErrorAction Stop
'unexpected-action-ran'
'@
        }
        $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($command))
        $errorPath = Join-Path $TestDrive 'missing-dependency.stderr'
        $outputPath = Join-Path $TestDrive 'missing-dependency.stdout'
        $process = Start-Process -FilePath $windowsPowerShell -ArgumentList @('-NoProfile', '-EncodedCommand', $encoded) `
            -RedirectStandardError $errorPath -RedirectStandardOutput $outputPath -PassThru -Wait
        $process.ExitCode | Should -Be 1
        (Get-Content $errorPath -Raw) | Should -Match 'OSDCloud'
        (Get-Content $outputPath -Raw) | Should -BeNullOrEmpty
    }

    It 'executes the private network utilities in Windows PowerShell without importing OSDCloud' {
        $resultPath = Join-Path $TestDrive "network utilities O'Brien.txt"
        $escapedPath = $resultPath.Replace("'", "''")
        $command = @"
function script:ipconfig {
    param([string]`$Option)
    if (`$Option -ne '/all') { throw 'Unexpected IPConfig operation' }
    Add-Content -LiteralPath '$escapedPath' -Value 'ipconfig-ok'
}
function script:Test-OSDCloudWinPEInternetConnection { `$false }
function script:Test-Path { `$true }
function script:Start-Sleep { }
function script:Invoke-OSDCloudWinPEWifi { Add-Content -LiteralPath '$escapedPath' -Value 'wifi-ok' }
function script:hostname { 'OSDCloudWinPETest' }
function script:Test-Connection { [pscustomobject]@{ IPV4Address = [ipaddress]'192.0.2.1' } }
Show-OSDCloudWinPEStartupIpconfig
Show-OSDCloudWinPEStartupWifi
if (Get-Module OSDCloud) { throw 'Unexpected OSDCloud dependency' }
"@
        & (Get-Module OSDCloudWinPE) {
            param($Command)
            Invoke-OSDCloudWinPEStartupCommand -Command $Command -WindowStyle Hidden -Wait
        } $command

        Get-Content -LiteralPath $resultPath | Should -Be @('ipconfig-ok', 'wifi-ok')
    }
}

Describe 'Module-owned OSDCloud WinPE runtime' {
    InModuleScope OSDCloudWinPE {
        BeforeEach {
            $script:savedSystemDrive = $env:SystemDrive
            $env:SystemDrive = 'X:'
            Mock Initialize-OSDCloudWinPEStartupEnvironment { }
            Mock Initialize-OSDCloudWinPEStartupDrivers { }
            Mock Initialize-OSDCloudWinPEStartupFiles { }
            Mock Initialize-OSDCloudWinPEStartupMain { }
            Mock Test-OSDCloudWinPEStartupAssetLicense { $false }
            Mock Get-OSDCloudWinPEProfileCandidates { }
            Mock Start-Sleep { }
            Mock Start-Transcript { }
            Mock Stop-Transcript { }
            Mock New-Item { }
            Mock Start-Process { throw 'Unexpected child launch' }
            Mock Import-Module { throw 'Unexpected parent module import' }
            Mock Invoke-OSDCloudWinPEStartupManager { } -ParameterFilter { $Step -eq 'WiFi' }
        }
        AfterEach {
            $env:SystemDrive = $script:savedSystemDrive
        }

        It 'runs standalone startup without importing OSDCloud' {
            Invoke-OSDCloudWinPE -SkipOnScreenKeyboard -SkipIPConfig -SkipUpdateOSDCloud -InvokeMainCommand @()
            Should -Invoke Initialize-OSDCloudWinPEStartupEnvironment -Times 1 -Exactly
            Should -Invoke Initialize-OSDCloudWinPEStartupDrivers -Times 1 -Exactly
            Should -Invoke Initialize-OSDCloudWinPEStartupFiles -Times 1 -Exactly
            Should -Invoke Initialize-OSDCloudWinPEStartupMain -Times 1 -Exactly
            Should -Invoke Import-Module -Times 0 -Exactly
            Should -Invoke Start-Process -Times 0 -Exactly
        }

        It 'gates asset discovery before filesystem access' {
            Mock Test-Path { throw 'Unexpected asset discovery' }
            Mock Get-ChildItem { throw 'Unexpected asset enumeration' }
            Mock Write-Warning { }
            Import-OSDCloudWinPEStartupAssets -Path @('X:\selected') -SystemDrive 'X:'
            Should -Invoke Test-Path -Times 0 -Exactly
            Should -Invoke Get-ChildItem -Times 0 -Exactly
            Should -Invoke Write-Warning -Times 0 -Exactly
        }

        It 'imports the current manifest in every command phase' {
            $script:phaseCommands = [System.Collections.Generic.List[string]]::new()
            Mock Start-Process {
                $script:phaseCommands.Add([Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($ArgumentList[-1])))
                [pscustomobject]@{ ExitCode = 0 }
            }
            Invoke-OSDCloudWinPE -SkipOnScreenKeyboard -SkipIPConfig -SkipUpdateOSDCloud `
                -InvokeStartupCommand "'startup'" -InvokeMainCommand "'main'" -InvokeShutdownCommand "'shutdown'"
            $script:phaseCommands.Count | Should -Be 3
            foreach ($command in $script:phaseCommands) {
                $command | Should -Match ([regex]::Escape($script:OSDCloudWinPEModulePath))
                $command | Should -Match 'Import-Module.*-PassThru -ErrorAction Stop'
            }
            $script:phaseCommands[0] | Should -Match "'startup'"
            $script:phaseCommands[1] | Should -Match "'main'"
            $script:phaseCommands[2] | Should -Match "'shutdown'"
        }

        It 'launches <Command> directly with private module resolution and the requested window behavior' -ForEach @(
            @{ Command = 'Show-OSDCloudWinPEStartupWifi'; Style = 'Normal'; Run = 'Synchronous'; NoExit = $false; Wait = $true; ExpectedWait = $true }
            @{ Command = 'Show-OSDCloudWinPEStartupIpconfig'; Style = 'Minimized'; Run = 'Asynchronous'; NoExit = $true; Wait = $false; ExpectedWait = $false }
            @{ Command = 'Show-OSDCloudWinPEStartupDeviceErrors'; Style = 'Normal'; Run = 'Synchronous'; NoExit = $true; Wait = $true; ExpectedWait = $true }
            @{ Command = 'Show-OSDCloudWinPEStartupIpconfig'; Style = 'Minimized'; Run = 'Asynchronous'; NoExit = $true; Wait = $true; ExpectedWait = $false }
        ) {
            $script:utilityCommand = $null
            Mock Start-Process {
                $script:utilityCommand = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($ArgumentList[-1]))
                [pscustomobject]@{ ExitCode = 0 }
            }

            Invoke-OSDCloudWinPEStartupCommand -Command $Command -WindowStyle $Style -Run $Run -NoExit:$NoExit -Wait:$Wait

            $script:utilityCommand | Should -Match '& \$winPEModule'
            $script:utilityCommand | Should -Match ([regex]::Escape($Command))
            $script:utilityCommand | Should -Match ([regex]::Escape($script:OSDCloudWinPEModulePath))
            Should -Invoke Start-Process -Times 1 -Exactly -ParameterFilter {
                $FilePath -eq (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe') -and
                $WindowStyle -eq $Style -and [bool]$Wait -eq $ExpectedWait -and [bool]$PassThru -eq $ExpectedWait -and
                $ArgumentList -contains '-NoProfile' -and
                ($ArgumentList -contains '-NoExit') -eq $NoExit -and $ArgumentList -contains '-EncodedCommand'
            }
        }

        It 'reports synchronous utility failures instead of returning as though startup succeeded' {
            Mock Start-Process { [pscustomobject]@{ ExitCode = 1 } }

            { Invoke-OSDCloudWinPEStartupCommand -Command 'Show-OSDCloudWinPEStartupWifi' -Wait } |
                Should -Throw "*Show-OSDCloudWinPEStartupWifi*exited with code 1*"
        }

        It 'surfaces utility process launch errors' {
            Mock Start-Process { throw 'Synthetic process launch failure' }

            { Invoke-OSDCloudWinPEStartupCommand -Command 'Show-OSDCloudWinPEStartupIpconfig' } |
                Should -Throw '*Synthetic process launch failure*'
        }
    }
}
