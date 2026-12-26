#requires -Version 5.1

function Import-OSDCloudWinPEStartupWifiProfiles {
    <#
    .SYNOPSIS
        Adds WLAN profiles that OSDCloud Boot placed in the boot image and connects with them.

    .DESCRIPTION
        Finds wlan-profiles folders in the immediate subfolders of the WinpeStartup
        Core folder (X:\WinpeStartup\core\*\wlan-profiles), such as the one OSDCloud
        Boot writes to core\osdcloudboot\wlan-profiles. Each folder may contain
        order.json ({ "schemaVersion": 1, "profiles": [ "<file>.xml" ] }) with the
        connection preference order. Files that order.json does not list follow in
        name order.

        Starts the WLAN AutoConfig service (WlanSvc) and adds each profile for all
        users with netsh wlan add profile. With -Connect, tries each added profile
        whose connectionMode is auto, in order, with netsh wlan connect, and waits
        up to -TimeoutSeconds for an internet connection before trying the next one.
        Each internet probe uses the remaining time. Pressing Esc cancels the wait
        and skips the remaining profiles. HTTP timeouts use whole seconds, so the
        per-profile wait can exceed its limit by less than one second.

        Profile XML is read with DTD processing prohibited. Keys and netsh output
        are never written to the console or log. Failures warn and continue.
        Requires a valid Recast license (Test-OSDCloudWinPEStartupAssetLicense). Without
        one, nothing is imported and no message is shown.

    .PARAMETER Path
        WinpeStartup Core folder. Defaults to <SystemDrive>\WinpeStartup\core.

    .PARAMETER Connect
        Connect with the first profile set to connect automatically that reaches the internet.

    .PARAMETER TimeoutSeconds
        Seconds to wait for an internet connection after each connection attempt.

    .EXAMPLE
        PS> Import-OSDCloudWinPEStartupWifiProfiles -Connect

        Adds the Wi-Fi profiles in the boot image and connects with the first one that works.

    .INPUTS
        None. This function does not accept pipeline input.

    .OUTPUTS
        System.Management.Automation.PSCustomObject. Found (number of profile files),
        Imported (profile names), Connected (the profile name that connected, or an
        empty string), and Cancelled (Esc was pressed while waiting).

    .NOTES
        Author:  David Segura
        Company: Recast Software
        Version: 1.0.0
        Date:    2026-12-14
        Module:  OSDCloudWinPE
        Requires WinPE with the wireless components (WinRE based), netsh.exe and WlanSvc.

    .LINK
        https://learn.microsoft.com/en-us/windows/win32/nativewifi/wireless-profile-samples
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter()]
        [string]$Path = (Join-Path -Path $env:SystemDrive -ChildPath 'WinpeStartup\core'),

        [Parameter()]
        [switch]$Connect,

        [Parameter()]
        [ValidateRange(1, 300)]
        [int]$TimeoutSeconds = 30
    )

    $result = [pscustomobject]@{ Found = 0; Imported = @(); Connected = ''; Cancelled = $false }
    if (-not (Test-OSDCloudWinPEStartupAssetLicense)) {
        return $result
    }

    $profileFiles = @(
        try {
            if (Test-Path -LiteralPath $Path -PathType Container -ErrorAction Stop) {
                foreach ($coreFolder in @(Get-ChildItem -LiteralPath $Path -Directory -Force -ErrorAction Stop | Sort-Object FullName)) {
                    $folder = Join-Path -Path $coreFolder.FullName -ChildPath 'wlan-profiles'
                    if (-not (Test-Path -LiteralPath $folder -PathType Container)) { continue }
                    $files = @(Get-ChildItem -LiteralPath $folder -File -Filter '*.xml' -Force -ErrorAction Stop | Where-Object { $_.Name -like '*.xml' } | Sort-Object Name)
                    $order = @()
                    $orderPath = Join-Path -Path $folder -ChildPath 'order.json'
                    if (Test-Path -LiteralPath $orderPath -PathType Leaf) {
                        try { $order = @((Get-Content -LiteralPath $orderPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop).profiles | Where-Object { $_ }) }
                        catch { Write-Warning "Import-OSDCloudWinPEStartupWifiProfiles: '$orderPath' is not valid. Profiles are added in name order." }
                    }
                    foreach ($name in $order) {
                        $files | Where-Object { $_.Name -eq [string]$name }
                    }
                    $files | Where-Object { $order -notcontains $_.Name }
                }
            }
        }
        catch {
            Write-Warning "Import-OSDCloudWinPEStartupWifiProfiles: Failed to discover Wi-Fi profiles in '$Path'."
        }
    )
    $result.Found = $profileFiles.Count
    if (-not $profileFiles.Count) {
        return $result
    }

    try {
        $service = Get-Service -Name 'WlanSvc' -ErrorAction Stop
        if ($service.Status -ne [System.ServiceProcess.ServiceControllerStatus]::Running) {
            Write-OSDCloudWinPEStartupStatus -Status WAIT -Stage 'Wi-Fi' -Message 'Starting the wireless service (up to 30s)'
            Start-Service -Name 'WlanSvc' -ErrorAction Stop
            $service.WaitForStatus([System.ServiceProcess.ServiceControllerStatus]::Running, [TimeSpan]::FromSeconds(30))
            Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Wi-Fi' -Message 'Wireless service started'
        }
    }
    catch {
        Write-Warning "Import-OSDCloudWinPEStartupWifiProfiles: The WLAN AutoConfig service (WlanSvc) did not start. Wi-Fi profiles were not added: $($_.Exception.Message)"
        Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Wi-Fi' -Message 'Wireless service did not start; continuing'
        return $result
    }

    $imported = [System.Collections.Generic.List[object]]::new()
    $allSucceeded = $true
    foreach ($file in $profileFiles) {
        $profileName = ''
        $connectionMode = 'auto'
        try {
            $settings = [System.Xml.XmlReaderSettings]::new()
            $settings.DtdProcessing = [System.Xml.DtdProcessing]::Prohibit
            $settings.XmlResolver = $null
            $reader = [System.Xml.XmlReader]::Create($file.FullName, $settings)
            try {
                $document = [System.Xml.XmlDocument]::new()
                $document.Load($reader)
            }
            finally { $reader.Dispose() }
            $manager = [System.Xml.XmlNamespaceManager]::new($document.NameTable)
            $manager.AddNamespace('w', 'http://www.microsoft.com/networking/WLAN/profile/v1')
            $nameNode = $document.SelectSingleNode('/w:WLANProfile/w:name', $manager)
            $modeNode = $document.SelectSingleNode('/w:WLANProfile/w:connectionMode', $manager)
            if ($nameNode) { $profileName = $nameNode.InnerText.Trim() }
            if ($modeNode) { $connectionMode = $modeNode.InnerText.Trim() }
            if (-not $profileName) { throw 'The file is not a WLAN profile.' }
        }
        catch {
            $allSucceeded = $false
            Write-Warning "Import-OSDCloudWinPEStartupWifiProfiles: '$($file.FullName)' is not a valid WLAN profile."
            continue
        }

        $null = netsh wlan add profile filename="$($file.FullName)" user=all 2>&1
        if ($LASTEXITCODE -ne 0) {
            $allSucceeded = $false
            Write-Warning "Import-OSDCloudWinPEStartupWifiProfiles: netsh could not add Wi-Fi profile '$profileName' (exit code $LASTEXITCODE)."
            continue
        }
        $imported.Add([pscustomobject]@{ Name = $profileName; ConnectionMode = $connectionMode })
    }
    $result.Imported = @($imported | ForEach-Object { $_.Name })
    $status = if ($allSucceeded) { 'PASS' } else { 'WARN' }
    Write-OSDCloudWinPEStartupStatus -Status $status -Stage 'Wi-Fi Profiles' `
        -Message ("Saved Wi-Fi profiles added: {0} of {1}" -f $imported.Count, $profileFiles.Count) -Detail $result.Imported

    if (-not $Connect) {
        return $result
    }
    foreach ($wifiProfile in @($imported | Where-Object { $_.ConnectionMode -ne 'manual' })) {
        Write-OSDCloudWinPEStartupStatus -Status WAIT -Stage 'Wi-Fi' -Message "Connecting to $($wifiProfile.Name) (up to ${TimeoutSeconds}s; Esc cancels)"
        $profileTimer = [System.Diagnostics.Stopwatch]::StartNew()
        $null = netsh wlan connect name="$($wifiProfile.Name)" 2>&1
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Import-OSDCloudWinPEStartupWifiProfiles: netsh could not connect with Wi-Fi profile '$($wifiProfile.Name)' (exit code $LASTEXITCODE)."
            continue
        }
        do {
            if (Test-OSDCloudWinPEStartupEscapeKey) {
                $result.Cancelled = $true
                Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Wi-Fi' -Message 'Wi-Fi connection cancelled'
                return $result
            }
            $remainingTime = $TimeoutSeconds - $profileTimer.Elapsed.TotalSeconds
            if ($remainingTime -le 0) { break }
            $remainingSeconds = [int][Math]::Ceiling($remainingTime)
            $probeTimeout = [Math]::Min(3, $remainingSeconds)
            if (Test-OSDCloudWinPEInternetConnection -Uri 'http://www.msftconnecttest.com/connecttest.txt' -TimeoutSec $probeTimeout) {
                $result.Connected = $wifiProfile.Name
                Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Wi-Fi' -Message "Internet is reachable with $($wifiProfile.Name)"
                return $result
            }
            for ($tick = 0; $tick -lt 8 -and $profileTimer.Elapsed.TotalSeconds -lt $TimeoutSeconds; $tick++) {
                $remainingMilliseconds = [Math]::Max(1, [Math]::Ceiling(($TimeoutSeconds - $profileTimer.Elapsed.TotalSeconds) * 1000))
                Start-Sleep -Milliseconds ([Math]::Min(250, $remainingMilliseconds))
                if (Test-OSDCloudWinPEStartupEscapeKey) {
                    $result.Cancelled = $true
                    Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Wi-Fi' -Message 'Wi-Fi connection cancelled'
                    return $result
                }
            }
        } while ($profileTimer.Elapsed.TotalSeconds -lt $TimeoutSeconds)
        Write-Warning "Import-OSDCloudWinPEStartupWifiProfiles: No internet connection with Wi-Fi profile '$($wifiProfile.Name)' after $TimeoutSeconds seconds."
    }
    $result
}

function Test-OSDCloudWinPEStartupEscapeKey {
    <#
    .SYNOPSIS
        Returns $true when Esc was pressed in the console.

    .DESCRIPTION
        Reads pending console keys without echoing them. Returns $false when there
        is no interactive console, for example when input is redirected.

    .OUTPUTS
        System.Boolean
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param ()

    $escapePressed = $false
    try {
        while ([Console]::KeyAvailable) {
            if ([Console]::ReadKey($true).Key -eq [ConsoleKey]::Escape) { $escapePressed = $true }
        }
    }
    catch {
        Write-Verbose '[Test-OSDCloudWinPEStartupEscapeKey] Console input is not available.'
    }
    $escapePressed
}
