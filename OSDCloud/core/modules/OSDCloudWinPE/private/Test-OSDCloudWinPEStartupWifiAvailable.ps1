#requires -Version 5.1

function Test-OSDCloudWinPEStartupWifiAvailable {
    <#
    .SYNOPSIS
        Tests whether Wi-Fi can be used in this WinPE session.

    .DESCRIPTION
        Wi-Fi works only in a WinRE based boot image with the wireless components
        added and a wireless network adapter. Returns $false when any wireless
        component DLL is missing from System32 or when no physical wireless
        adapter is found (for example, in a virtual machine). When the adapters
        cannot be queried, Wi-Fi is not blocked.

    .PARAMETER ShowReason
        Writes the reason Wi-Fi is not available to the console.

    .EXAMPLE
        PS> Test-OSDCloudWinPEStartupWifiAvailable -ShowReason

        Returns $true when Wi-Fi can be used, otherwise writes why and returns $false.

    .INPUTS
        None. This function does not accept pipeline input.

    .OUTPUTS
        System.Boolean

    .NOTES
        Author:  David Segura
        Company: Recast Software
        Module:  OSDCloudWinPE
    #>
    [CmdletBinding()]
    [OutputType([bool])]
    param (
        [switch]$ShowReason
    )

    $missingWifiDlls = @('dmcmnutils.dll', 'mdmpostprocessevaluator.dll', 'mdmregistration.dll', 'raschap.dll', 'raschapext.dll', 'rastls.dll', 'rastlsext.dll') |
        Where-Object { -not (Test-Path -LiteralPath (Join-Path $env:SystemRoot "System32\$_")) }
    if ($missingWifiDlls) {
        if ($ShowReason) {
            Write-OSDCloudWinPEStartupStatus -Status SKIP -Stage 'Wi-Fi' -Message 'Wi-Fi is not available: WinPE has no wireless components' -Detail "Missing: $($missingWifiDlls -join ', ')"
            Write-Verbose "[Test-OSDCloudWinPEStartupWifiAvailable] Missing components: $($missingWifiDlls -join ', ')"
        }
        return $false
    }

    try {
        $wifiAdapters = @(Get-CimInstance -ClassName Win32_NetworkAdapter -ErrorAction Stop |
                Where-Object { $_.PhysicalAdapter -and $_.Name -match 'Wireless|Wi-?Fi|WLAN|802\.11' })
    }
    catch {
        return $true
    }
    if ($wifiAdapters.Count -eq 0) {
        if ($ShowReason) {
            Write-OSDCloudWinPEStartupStatus -Status SKIP -Stage 'Wi-Fi' -Message 'Wi-Fi is not available: no wireless adapter found'
        }
        return $false
    }
    $true
}
