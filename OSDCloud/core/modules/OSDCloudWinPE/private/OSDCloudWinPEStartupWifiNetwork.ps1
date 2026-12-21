#requires -Version 5.1

function Get-OSDCloudWinPEWifiNetwork {
    <#
    .SYNOPSIS
        Lists the wireless networks that are in range.

    .DESCRIPTION
        Starts the WLAN AutoConfig service when it is stopped, then parses
        netsh wlan show networks mode=bssid. Hidden networks (no SSID) are
        skipped. Each network is returned once, with its strongest signal, sorted
        from strongest to weakest.

    .EXAMPLE
        PS> Get-OSDCloudWinPEWifiNetwork

        Lists the wireless networks with their authentication and signal strength.

    .INPUTS
        None. This function does not accept pipeline input.

    .OUTPUTS
        System.Management.Automation.PSCustomObject. SSID, Authentication,
        Encryption, and Signal (percent).

    .NOTES
        Author:  David Segura
        Company: Recast Software
        Module:  OSDCloudWinPE
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ()

    $wlanService = Get-Service -Name 'WlanSvc' -ErrorAction SilentlyContinue
    if ($wlanService -and $wlanService.Status -ne 'Running') {
        Start-Service -Name 'WlanSvc' -ErrorAction Stop
        Start-Sleep -Seconds 2
    }

    $output = @(netsh wlan show networks mode=bssid 2>&1 | ForEach-Object { [string]$_ })
    if ($LASTEXITCODE -ne 0) {
        throw ("netsh could not list wireless networks: {0}" -f (($output | Where-Object { $_.Trim() }) -join ' ').Trim())
    }

    $networks = [ordered]@{}
    $current = $null
    foreach ($line in $output) {
        if ($line -match '^SSID\s+\d+\s*:\s*(.*)$') {
            $ssid = $Matches[1].Trim()
            $current = $null
            if (-not $ssid) { continue }
            if (-not $networks.Contains($ssid)) {
                $networks[$ssid] = [pscustomobject]@{ SSID = $ssid; Authentication = ''; Encryption = ''; Signal = 0 }
            }
            $current = $networks[$ssid]
            continue
        }
        if (-not $current) { continue }
        if ($line -match '^\s+Authentication\s*:\s*(.+)$') { $current.Authentication = $Matches[1].Trim() }
        elseif ($line -match '^\s+Encryption\s*:\s*(.+)$') { $current.Encryption = $Matches[1].Trim() }
        elseif ($line -match '^\s+Signal\s*:\s*(\d+)\s*%') { $current.Signal = [Math]::Max($current.Signal, [int]$Matches[1]) }
    }
    $networks.Values | Sort-Object -Property @{ Expression = 'Signal'; Descending = $true }, SSID
}

function Get-OSDCloudWinPEWifiConnection {
    <#
    .SYNOPSIS
        Gets wireless connection and IP configuration details

    .DESCRIPTION
        Returns netsh WLAN interface information and ipconfig /all output,
        including SSID, connection state, security, signal, link rates, IP
        addresses, gateways, DNS servers, and DHCP configuration. IP information
        includes all adapters. Connected wireless adapter names identify the
        interfaces available to disconnect. ConnectedSSIDs lists the distinct
        network names reported by the wireless interfaces.

    .EXAMPLE
        PS> Get-OSDCloudWinPEWifiConnection

        Returns a read-only snapshot of the current network configuration.

    .INPUTS
        None. This function does not accept pipeline input.

    .OUTPUTS
        System.Management.Automation.PSCustomObject. InterfaceNames, ConnectedSSIDs,
        ConnectionInformation, and IPInformation.

    .NOTES
        Author:  David Segura
        Company: Recast Software
        Version: 1.0.0
        Date:    2026-12-10
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param ()

    $connection = @(netsh wlan show interfaces 2>&1 | ForEach-Object { [string]$_ })
    if ($LASTEXITCODE -ne 0) {
        throw "Unable to read wireless connection information: $($connection -join ' ')"
    }
    $ip = @(ipconfig /all 2>&1 | ForEach-Object { [string]$_ })
    if ($LASTEXITCODE -ne 0) {
        throw "Unable to read IP information: $($ip -join ' ')"
    }
    $connectedSSIDs = foreach ($line in $connection) {
        if ($line -match '^\s*SSID\s*:\s*(\S.*?)\s*$') { $Matches[1] }
    }
    $interfaces = @([System.Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() |
        Where-Object {
            $_.NetworkInterfaceType -eq [System.Net.NetworkInformation.NetworkInterfaceType]::Wireless80211 -and
            $_.OperationalStatus -eq [System.Net.NetworkInformation.OperationalStatus]::Up
        } | ForEach-Object { $_.Name })
    [pscustomobject]@{
        InterfaceNames = $interfaces
        ConnectedSSIDs = @($connectedSSIDs | Select-Object -Unique)
        ConnectionInformation = ($connection -join "`r`n").Trim()
        IPInformation = ($ip -join "`r`n").Trim()
    }
}

function Disconnect-OSDCloudWinPEWifiNetwork {
    <#
    .SYNOPSIS
        Disconnects a wireless adapter without removing its profiles

    .DESCRIPTION
        Runs netsh wlan disconnect for the specified interface. Throws when
        netsh fails. Saved profiles remain available for later connections.

    .PARAMETER InterfaceName
        Specifies the wireless interface name from Get-OSDCloudWinPEWifiConnection.

    .EXAMPLE
        PS> Disconnect-OSDCloudWinPEWifiNetwork -InterfaceName 'Wi-Fi'

        Disconnects the Wi-Fi adapter while preserving its saved profiles.

    .INPUTS
        None. This function does not accept pipeline input.

    .OUTPUTS
        None.

    .NOTES
        Author:  David Segura
        Company: Recast Software
        Version: 1.0.0
        Date:    2026-12-10
    #>
    [CmdletBinding()]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$InterfaceName
    )

    $output = @(netsh wlan disconnect interface="$InterfaceName" 2>&1 | ForEach-Object { [string]$_ })
    if ($LASTEXITCODE -ne 0) {
        throw "Unable to disconnect wireless interface '${InterfaceName}': $($output -join ' ')"
    }
}

function Connect-OSDCloudWinPEWifiNetwork {
    <#
    .SYNOPSIS
        Connects to a wireless network without prompting.

    .DESCRIPTION
        Creates a WLAN profile for the network, adds it with netsh, and connects.
        Waits up to -TimeoutSeconds for an internet connection. When the
        connection fails, the profile is removed so a corrected password can be
        tried. Open, WPA-Personal, WPA2-Personal, and WPA3-Personal networks are
        supported; enterprise networks need a Wi-Fi profile in the boot image.

    .PARAMETER SSID
        Name of the wireless network.

    .PARAMETER Authentication
        Authentication reported by Get-OSDCloudWinPEWifiNetwork, for example
        WPA2-Personal or Open.

    .PARAMETER Password
        Network password. Not used for open networks.

    .PARAMETER TimeoutSeconds
        Seconds to wait for an internet connection. Default is 30.

    .EXAMPLE
        PS> Connect-OSDCloudWinPEWifiNetwork -SSID 'Contoso' -Authentication 'WPA2-Personal' -Password $securePassword

        Connects to Contoso and returns whether the internet is reachable.

    .INPUTS
        None. This function does not accept pipeline input.

    .OUTPUTS
        System.Management.Automation.PSCustomObject. Connected and Message.

    .NOTES
        Author:  David Segura
        Company: Recast Software
        Module:  OSDCloudWinPE
    #>
    [CmdletBinding()]
    [OutputType([pscustomobject])]
    param (
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$SSID,

        [string]$Authentication = 'WPA2-Personal',

        [securestring]$Password,

        [ValidateRange(1, 600)]
        [int]$TimeoutSeconds = 30
    )

    $open = $Authentication -eq 'Open'
    switch -Regex ($Authentication) {
        '^Open$' { $authMode = 'open'; $encryption = 'none' }
        '^WPA3-Personal$' {
            $authMode = if (netsh wlan show drivers 2>$null | Select-String -SimpleMatch 'WPA3-Personal') { 'WPA3SAE' } else { 'WPA2PSK' }
            $encryption = 'AES'
        }
        '^WPA2-Personal$' { $authMode = 'WPA2PSK'; $encryption = 'AES' }
        '^WPA-Personal$' { $authMode = 'WPAPSK'; $encryption = 'AES' }
        default {
            return [pscustomobject]@{ Connected = $false; Message = "$SSID uses $Authentication. Add a Wi-Fi profile for this network to the boot image." }
        }
    }

    $key = ''
    if (-not $open) {
        if ($Password) { $key = [System.Net.NetworkCredential]::new('', $Password).Password }
        if ($key.Length -lt 8 -or $key.Length -gt 63) {
            return [pscustomobject]@{ Connected = $false; Message = "Enter the password for $SSID (8 to 63 characters)." }
        }
    }

    $escapedSsid = [System.Security.SecurityElement]::Escape($SSID)
    $sharedKey = if ($open) { '' } else {
        "<sharedKey><keyType>passPhrase</keyType><protected>false</protected><keyMaterial>$([System.Security.SecurityElement]::Escape($key))</keyMaterial></sharedKey>"
    }
    $profileXml = @"
<?xml version="1.0"?>
<WLANProfile xmlns="http://www.microsoft.com/networking/WLAN/profile/v1">
    <name>$escapedSsid</name>
    <SSIDConfig><SSID><name>$escapedSsid</name></SSID></SSIDConfig>
    <connectionType>ESS</connectionType>
    <connectionMode>auto</connectionMode>
    <MSM><security>
        <authEncryption><authentication>$authMode</authentication><encryption>$encryption</encryption><useOneX>false</useOneX></authEncryption>
        $sharedKey
    </security></MSM>
</WLANProfile>
"@

    $profilePath = Join-Path ([System.IO.Path]::GetTempPath()) ("wifi-{0}.xml" -f [guid]::NewGuid())
    try {
        $wlanService = Get-Service -Name 'WlanSvc' -ErrorAction SilentlyContinue
        if ($wlanService -and $wlanService.Status -ne 'Running') {
            Start-Service -Name 'WlanSvc' -ErrorAction Stop
        }
        [System.IO.File]::WriteAllText($profilePath, $profileXml, [System.Text.UTF8Encoding]::new($false))
        $netshOutput = netsh wlan add profile filename="$profilePath" user=all 2>&1
        if ($LASTEXITCODE -ne 0) {
            return [pscustomobject]@{ Connected = $false; Message = "Unable to add the Wi-Fi profile for ${SSID}: $(($netshOutput | Out-String).Trim())" }
        }
    }
    finally {
        Remove-Item -LiteralPath $profilePath -Force -ErrorAction SilentlyContinue
    }

    $netshOutput = netsh wlan connect name="$SSID" 2>&1
    if ($LASTEXITCODE -eq 0) {
        $deadline = [datetime]::UtcNow.AddSeconds($TimeoutSeconds)
        do {
            Start-Sleep -Seconds 2
            if (Test-OSDCloudWinPEStartupNetworkConnected) {
                return [pscustomobject]@{ Connected = $true; Message = "Connected to $SSID." }
            }
        } while ([datetime]::UtcNow -lt $deadline)
        $message = "No internet connection with $SSID after $TimeoutSeconds seconds. Check the password and try again."
    }
    else {
        $message = "Unable to connect to ${SSID}: $(($netshOutput | Out-String).Trim())"
    }
    $null = netsh wlan delete profile name="$SSID" 2>&1
    [pscustomobject]@{ Connected = $false; Message = $message }
}
