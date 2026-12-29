BeforeAll {
    . "$PSScriptRoot\..\..\core\Write-OSDCloudStatus.ps1"
    . "$PSScriptRoot\step-update-connectedcachepolicy.ps1"
    . "$PSScriptRoot\..\..\core\Save-OSDCloudConnectedCacheFile.ps1"
    $script:cleanupSource = (Resolve-Path "$PSScriptRoot\..\..\..\core\connectedcache\Remove-OSDCloudConnectedCache.ps1").Path
    $originalVariable = $env:OSDCLOUD_DOCACHEHOST
}

AfterAll {
    $env:OSDCLOUD_DOCACHEHOST = $originalVariable
}

Describe 'step-update-connectedcachepolicy gating' {
    BeforeEach {
        Mock Write-Host {}
        Mock Write-OSDCloudStatus {}
        Mock Set-OSDCloudConnectedCachePolicy {}
        Mock Test-OSDCloudConnectedCachePort { $true }
    }

    It 'does nothing without OSDCLOUD_DOCACHEHOST' {
        $env:OSDCLOUD_DOCACHEHOST = $null
        step-update-connectedcachepolicy
        Should -Invoke Set-OSDCloudConnectedCachePolicy -Times 0 -Exactly
        Should -Invoke Write-OSDCloudStatus -Times 0 -Exactly
    }

    It 'does not change a full operating system' {
        $env:OSDCLOUD_DOCACHEHOST = 'mcc.contoso.com'
        step-update-connectedcachepolicy
        Should -Invoke Set-OSDCloudConnectedCachePolicy -Times 0 -Exactly
    }
}

Describe 'Set-OSDCloudConnectedCachePolicy' {
    BeforeEach {
        $script:windows = Join-Path $TestDrive "$([guid]::NewGuid())\Windows"
        $null = New-Item -Path "$script:windows\System32\Config" -ItemType Directory -Force
        Set-Content -LiteralPath "$script:windows\System32\Config\SOFTWARE" -Value 'hive'
        $script:valueExists = $false
        $script:addExitCode = 0
        $script:regCalls = [System.Collections.Generic.List[string]]::new()
        Mock Write-Host {}
        Mock Write-OSDCloudStatus {}
        Mock reg.exe {
            $script:regCalls.Add("$($args[0]) $($args -join ' ')")
            $global:LASTEXITCODE = switch ($args[0]) {
                'query' { if (($args -contains '/v') -and $script:valueExists) { 0 } else { 1 } }
                'add' { $script:addExitCode }
                default { 0 }
            }
        }
    }

    It 'stages both removal paths and writes the policy' {
        Set-OSDCloudConnectedCachePolicy -CacheHost 'mcc.contoso.com' -WindowsPath $script:windows -ScriptSource $script:cleanupSource
        Test-Path -LiteralPath "$script:windows\Setup\Scripts\Remove-OSDCloudConnectedCache.ps1" | Should -BeTrue
        $marker = Get-Content -LiteralPath "$script:windows\Setup\Scripts\OSDCloudConnectedCache.json" -Raw | ConvertFrom-Json
        $marker.CacheHost | Should -Be 'mcc.contoso.com'
        $marker.KeyExisted | Should -BeFalse
        Get-Content -LiteralPath "$script:windows\Setup\Scripts\SetupComplete.cmd" -Raw | Should -Match '-Mode SetupComplete'
        Get-Content -LiteralPath "$script:windows\Panther\Unattend.xml" -Raw | Should -Match '-Mode Register'
        @($script:regCalls | Where-Object { $_ -like 'add *DOCacheHost*mcc.contoso.com*' }).Count | Should -Be 1
        @($script:regCalls | Where-Object { $_ -like 'unload *' }).Count | Should -Be 1
    }

    It 'leaves an existing policy and the image unchanged' {
        $script:valueExists = $true
        Set-OSDCloudConnectedCachePolicy -CacheHost 'mcc' -WindowsPath $script:windows -ScriptSource $script:cleanupSource
        Test-Path -LiteralPath "$script:windows\Setup\Scripts" | Should -BeFalse
        @($script:regCalls | Where-Object { $_ -like 'add *' }).Count | Should -Be 0
        @($script:regCalls | Where-Object { $_ -like 'unload *' }).Count | Should -Be 1
    }

    It 'does not write the policy when the answer file cannot be updated' {
        $null = New-Item -Path "$script:windows\Panther" -ItemType Directory -Force
        Set-Content -LiteralPath "$script:windows\Panther\Unattend.xml" -Value 'not xml'
        { Set-OSDCloudConnectedCachePolicy -CacheHost 'mcc' -WindowsPath $script:windows -ScriptSource $script:cleanupSource } | Should -Throw
        @($script:regCalls | Where-Object { $_ -like 'add *' }).Count | Should -Be 0
        @($script:regCalls | Where-Object { $_ -like 'unload *' }).Count | Should -Be 1
    }
}

Describe 'Connected Cache removal staging' {
    BeforeEach {
        $script:windows = Join-Path $TestDrive "$([guid]::NewGuid())\Windows"
        $null = New-Item -Path "$script:windows\Panther\Unattend" -ItemType Directory -Force
        Mock Write-OSDCloudStatus {}
    }

    It 'keeps existing SetupComplete commands and adds one block' {
        $path = Join-Path $script:windows 'SetupComplete.cmd'
        Set-Content -LiteralPath $path -Value 'echo existing' -Encoding ascii
        Add-OSDCloudConnectedCacheSetupComplete -Path $path
        Add-OSDCloudConnectedCacheSetupComplete -Path $path
        $text = Get-Content -LiteralPath $path -Raw
        $text | Should -Match '\Aecho existing\r\n:: RecastOSDCloud ConnectedCache\r\n'
        [regex]::Matches($text, '(?m)^:: RecastOSDCloud ConnectedCache\r$').Count | Should -Be 1
    }

    It 'creates Panther\Unattend.xml once' {
        Add-OSDCloudConnectedCacheUnattend -WindowsPath $script:windows -Architecture 'AMD64'
        Add-OSDCloudConnectedCacheUnattend -WindowsPath $script:windows -Architecture 'AMD64'
        [xml]$xml = Get-Content -LiteralPath "$script:windows\Panther\Unattend.xml" -Raw
        $xml.unattend.settings.pass | Should -Be 'specialize'
        $xml.unattend.settings.component.processorArchitecture | Should -Be 'amd64'
        @($xml.unattend.settings.component.RunSynchronous.RunSynchronousCommand).Count | Should -Be 1
    }

    It 'merges into the answer file Windows reads first and keeps its commands' {
        $path = "$script:windows\Panther\Unattend\Unattend.xml"
        Set-Content -LiteralPath $path -Value @'
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend">
  <settings pass="specialize">
    <component name="Microsoft-Windows-Deployment" processorArchitecture="amd64" publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS">
      <RunSynchronous>
        <RunSynchronousCommand xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State" wcm:action="add">
          <Order>4</Order>
          <Path>cmd /c echo existing</Path>
        </RunSynchronousCommand>
      </RunSynchronous>
    </component>
  </settings>
</unattend>
'@
        Add-OSDCloudConnectedCacheUnattend -WindowsPath $script:windows -Architecture 'amd64'
        [xml]$xml = Get-Content -LiteralPath $path -Raw
        $commands = @($xml.unattend.settings.component.RunSynchronous.RunSynchronousCommand)
        $commands.Count | Should -Be 2
        $commands[0].Path | Should -Be 'cmd /c echo existing'
        $commands[1].Order | Should -Be '5'
        $commands[1].Path.Length | Should -BeLessThan 260
        Test-Path -LiteralPath "$script:windows\Panther\Unattend.xml" | Should -BeFalse
    }
}

Describe 'Connected Cache workflow integration' {
    It 'runs the step exactly once after expansion in every task' {
        $root = "$PSScriptRoot\..\..\..\workflow"
        $files = @(Get-ChildItem -Path $root -Recurse -Filter '*.json' | Where-Object { $_.Directory.Name -eq 'tasks' })
        $files.Count | Should -BeGreaterThan 0
        foreach ($file in $files) {
            $steps = @((Get-Content -LiteralPath $file.FullName -Raw | ConvertFrom-Json).steps)
            $commands = @($steps.command)
            @($commands -eq 'step-update-connectedcachepolicy').Count | Should -Be 1 -Because $file.FullName
            $commands.IndexOf('step-update-connectedcachepolicy') | Should -BeGreaterThan $commands.IndexOf('step-install-expandwindowsimage')
            $commands.IndexOf('step-update-connectedcachepolicy') | Should -BeGreaterThan $commands.IndexOf('step-update-osdcloudpost')
        }
    }
}
