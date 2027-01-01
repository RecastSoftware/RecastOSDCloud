function step-update-connectedcachepolicy {
    [CmdletBinding()]
    param ()
    $Error.Clear()
    Write-Verbose "[$(Get-Date -Format s)] [$($MyInvocation.MyCommand.Name)] Start"
    $Step = $global:OSDCloudCurrentStep

    if (-not $env:OSDCLOUD_DOCACHEHOST) {
        Write-Verbose "[$(Get-Date -Format s)] [$($MyInvocation.MyCommand.Name)] OSDCLOUD_DOCACHEHOST is not set"
        return
    }
    if ($env:SystemDrive -ne 'X:' -or -not $global:OSDCoreDevice.IsWinPE) {
        Write-Host -ForegroundColor Green "[$(Get-Date -Format s)] [WARN] The Microsoft Connected Cache (MCC) policy is only staged in WinPE; no files were changed."
        return
    }
    try {
        $cache = ConvertTo-OSDCloudConnectedCacheHost -Value $env:OSDCLOUD_DOCACHEHOST
        if (-not $cache) { throw "OSDCLOUD_DOCACHEHOST is not a valid host: $env:OSDCLOUD_DOCACHEHOST" }
        if ($cache.Port -ne 80) {
            Write-Host -ForegroundColor Green "[$(Get-Date -Format s)] [WARN] Microsoft Connected Cache (MCC): DOCacheHost is not set because the cache uses port $($cache.Port)"
            return
        }
        if (-not (Test-OSDCloudConnectedCachePort -HostName $cache.Host -Port $cache.Port)) {
            Write-Host -ForegroundColor Green "[$(Get-Date -Format s)] [WARN] Microsoft Connected Cache (MCC): DOCacheHost is not set because the cache did not answer: $($cache.Host)"
            return
        }
        Set-OSDCloudConnectedCachePolicy -CacheHost $cache.Host -WindowsPath 'C:\Windows' `
            -ScriptSource (Join-Path $PSScriptRoot '..\..\..\core\connectedcache\Remove-OSDCloudConnectedCache.ps1')
    }
    catch {
        Write-Host -ForegroundColor Green "[$(Get-Date -Format s)] [WARN] Microsoft Connected Cache (MCC) policy staging failed: $($_.Exception.Message)"
    }
    Write-Verbose "[$(Get-Date -Format s)] [$($MyInvocation.MyCommand.Name)] End"
}

function Set-OSDCloudConnectedCachePolicy {
    <#
    .SYNOPSIS
        Sets a temporary DOCacheHost policy in the applied Windows image.

    .DESCRIPTION
        Stages the cleanup script, its SetupComplete.cmd block and the specialize
        command before the policy is written, so the policy never exists without a
        way to remove it. An existing DOCacheHost value is left unchanged.

    .PARAMETER CacheHost
        Connected Cache host name without a port.

    .PARAMETER WindowsPath
        Windows directory of the applied image.

    .PARAMETER ScriptSource
        Path of Remove-OSDCloudConnectedCache.ps1 in the module.

    .EXAMPLE
        PS> Set-OSDCloudConnectedCachePolicy -CacheHost 'mcc.contoso.com' -WindowsPath 'C:\Windows' -ScriptSource $source

    .INPUTS
        None.

    .OUTPUTS
        None.

    .NOTES
        Author:  David Segura
        Company: Recast Software
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][string]$CacheHost,
        [Parameter(Mandatory)][string]$WindowsPath,
        [Parameter(Mandatory)][string]$ScriptSource
    )
    $Error.Clear()
    $hivePath = Join-Path $WindowsPath 'System32\Config\SOFTWARE'
    if (-not (Test-Path -LiteralPath $hivePath -PathType Leaf)) { throw "The applied Windows image is missing: $hivePath" }
    if (-not (Test-Path -LiteralPath $ScriptSource -PathType Leaf)) { throw "The cleanup script is missing: $ScriptSource" }

    $hiveMount = 'HKLM\TempSOFTWARE'
    $policyKey = "$hiveMount\Policies\Microsoft\Windows\DeliveryOptimization"
    $hiveLoaded = $false
    try {
        & reg.exe load $hiveMount $hivePath | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "reg.exe load returned exit code $LASTEXITCODE." }
        $hiveLoaded = $true

        & reg.exe query $policyKey /v DOCacheHost 2>$null | Out-Null
        if ($LASTEXITCODE -eq 0) {
            Write-Host -ForegroundColor Green "[$(Get-Date -Format s)] [WARN] Microsoft Connected Cache (MCC): the image already has a DOCacheHost policy and it is left unchanged"
            return
        }
        & reg.exe query $policyKey 2>$null | Out-Null
        $keyExisted = $LASTEXITCODE -eq 0

        $scriptsPath = Join-Path $WindowsPath 'Setup\Scripts'
        $null = New-Item -Path $scriptsPath -ItemType Directory -Force -ErrorAction Stop
        Copy-Item -LiteralPath $ScriptSource -Destination (Join-Path $scriptsPath 'Remove-OSDCloudConnectedCache.ps1') -Force -ErrorAction Stop
        [ordered]@{ CacheHost = $CacheHost; KeyExisted = $keyExisted } | ConvertTo-Json |
            Set-Content -LiteralPath (Join-Path $scriptsPath 'OSDCloudConnectedCache.json') -Encoding ASCII -ErrorAction Stop
        Add-OSDCloudConnectedCacheSetupComplete -Path (Join-Path $scriptsPath 'SetupComplete.cmd')
        Add-OSDCloudConnectedCacheUnattend -WindowsPath $WindowsPath

        & reg.exe add $policyKey /v DOCacheHost /t REG_SZ /d $CacheHost /f | Out-Null
        if ($LASTEXITCODE -ne 0) { throw "reg.exe add returned exit code $LASTEXITCODE." }
        Write-Host -ForegroundColor Green "[$(Get-Date -Format s)] Microsoft Connected Cache (MCC): set temporary DOCacheHost policy: $CacheHost"
    }
    finally {
        if ($hiveLoaded) {
            & reg.exe unload $hiveMount | Out-Null
            if ($LASTEXITCODE -ne 0) {
                Write-Host -ForegroundColor Green "[$(Get-Date -Format s)] [WARN] Microsoft Connected Cache (MCC): reg.exe unload failed (exit code $LASTEXITCODE): $hiveMount"
            }
        }
    }
}

function Add-OSDCloudConnectedCacheSetupComplete {
    <#
    .SYNOPSIS
        Appends the Connected Cache cleanup to SetupComplete.cmd.

    .DESCRIPTION
        Replaces a previously managed block and preserves all other bytes.

    .PARAMETER Path
        SetupComplete.cmd path. Its parent directory must exist.

    .EXAMPLE
        PS> Add-OSDCloudConnectedCacheSetupComplete -Path 'C:\Windows\Setup\Scripts\SetupComplete.cmd'

    .INPUTS
        None.

    .OUTPUTS
        None.

    .NOTES
        Author:  David Segura
        Company: Recast Software
    #>
    [CmdletBinding()]
    param ([Parameter(Mandatory)][string]$Path)
    $Error.Clear()
    # Latin-1 maps bytes one-to-one, so existing batch content is not re-encoded
    $encoding = [Text.Encoding]::GetEncoding(28591)
    $existing = if (Test-Path -LiteralPath $Path -PathType Leaf) {
        $encoding.GetString([IO.File]::ReadAllBytes($Path))
    } else { '' }
    $start = ':: RecastOSDCloud ConnectedCache'
    $end = ':: End RecastOSDCloud ConnectedCache'
    $pattern = '(?ms)^' + [regex]::Escape($start) + '\r?\n.*?^' + [regex]::Escape($end) + '(?:\r?\n|$)'
    $existing = [regex]::Replace($existing, $pattern, '')
    if ($existing -match '(?im)^\s*@?(?:exit(?:\s|$)|goto\s+:?eof(?:\s|$))') {
        Write-Host -ForegroundColor Green "[$(Get-Date -Format s)] [WARN] Microsoft Connected Cache (MCC): SetupComplete.cmd contains an early exit. The cleanup scheduled task still removes DOCacheHost: $Path"
    }
    $block = @(
        $start
        'if exist "%SystemRoot%\Setup\Scripts\Remove-OSDCloudConnectedCache.ps1" "%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "%SystemRoot%\Setup\Scripts\Remove-OSDCloudConnectedCache.ps1" -Mode SetupComplete'
        $end
    ) -join "`r`n"
    if ($existing -and -not $existing.EndsWith("`n")) { $existing += "`r`n" }
    [IO.File]::WriteAllBytes($Path, $encoding.GetBytes($existing + $block + "`r`n"))
}

function Add-OSDCloudConnectedCacheUnattend {
    <#
    .SYNOPSIS
        Registers the Connected Cache cleanup task from the specialize pass.

    .DESCRIPTION
        Adds one RunSynchronous command to the answer file of the applied image,
        creating Panther\Unattend.xml when there is none. Existing content is kept.

    .PARAMETER WindowsPath
        Windows directory of the applied image.

    .PARAMETER Architecture
        Processor architecture of the applied image.

    .EXAMPLE
        PS> Add-OSDCloudConnectedCacheUnattend -WindowsPath 'C:\Windows'

    .INPUTS
        None.

    .OUTPUTS
        None.

    .NOTES
        Author:  David Segura
        Company: Recast Software
        Windows reads Panther\Unattend\Unattend.xml before Panther\Unattend.xml.
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)][string]$WindowsPath,
        [string]$Architecture = $env:PROCESSOR_ARCHITECTURE
    )
    $Error.Clear()
    $ns = 'urn:schemas-microsoft-com:unattend'
    $wcm = 'http://schemas.microsoft.com/WMIConfig/2002/State'
    $arch = $Architecture.ToLowerInvariant()
    $command = 'powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File C:\Windows\Setup\Scripts\Remove-OSDCloudConnectedCache.ps1 -Mode Register'

    $path = Join-Path $WindowsPath 'Panther\Unattend\Unattend.xml'
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { $path = Join-Path $WindowsPath 'Panther\Unattend.xml' }
    $xml = New-Object System.Xml.XmlDocument
    $xml.PreserveWhitespace = $false
    if (Test-Path -LiteralPath $path -PathType Leaf) {
        $xml.Load($path)
    }
    else {
        $null = New-Item -Path (Split-Path $path -Parent) -ItemType Directory -Force -ErrorAction Stop
        $xml.LoadXml("<?xml version=`"1.0`" encoding=`"utf-8`"?><unattend xmlns=`"$ns`" />")
    }
    if ($xml.DocumentElement.LocalName -ne 'unattend' -or $xml.DocumentElement.NamespaceURI -ne $ns) {
        throw "Not a Windows answer file: $path"
    }
    $manager = New-Object System.Xml.XmlNamespaceManager($xml.NameTable)
    $manager.AddNamespace('u', $ns)

    $settings = $xml.SelectSingleNode("/u:unattend/u:settings[@pass='specialize']", $manager)
    if (-not $settings) {
        $settings = $xml.DocumentElement.AppendChild($xml.CreateElement('settings', $ns))
        $settings.SetAttribute('pass', 'specialize')
    }
    $component = $settings.SelectSingleNode("u:component[@name='Microsoft-Windows-Deployment' and @processorArchitecture='$arch']", $manager)
    if (-not $component) {
        $component = $settings.AppendChild($xml.CreateElement('component', $ns))
        $component.SetAttribute('name', 'Microsoft-Windows-Deployment')
        $component.SetAttribute('processorArchitecture', $arch)
        $component.SetAttribute('publicKeyToken', '31bf3856ad364e35')
        $component.SetAttribute('language', 'neutral')
        $component.SetAttribute('versionScope', 'nonSxS')
    }
    $run = $component.SelectSingleNode('u:RunSynchronous', $manager)
    if (-not $run) { $run = $component.AppendChild($xml.CreateElement('RunSynchronous', $ns)) }

    $order = 0
    foreach ($item in @($run.SelectNodes('u:RunSynchronousCommand', $manager))) {
        if ($item.SelectSingleNode('u:Path', $manager).InnerText -eq $command) { return }
        $itemOrder = [int]$item.SelectSingleNode('u:Order', $manager).InnerText
        if ($itemOrder -gt $order) { $order = $itemOrder }
    }
    $entry = $run.AppendChild($xml.CreateElement('RunSynchronousCommand', $ns))
    $attribute = $xml.CreateAttribute('wcm', 'action', $wcm)
    $attribute.Value = 'add'
    $null = $entry.Attributes.Append($attribute)
    foreach ($pair in @(
            @('Order', [string]($order + 1)),
            @('Description', 'RecastOSDCloud Connected Cache cleanup'),
            @('Path', $command)
        )) {
        $element = $entry.AppendChild($xml.CreateElement($pair[0], $ns))
        $element.InnerText = $pair[1]
    }
    $xml.Save($path)
}
