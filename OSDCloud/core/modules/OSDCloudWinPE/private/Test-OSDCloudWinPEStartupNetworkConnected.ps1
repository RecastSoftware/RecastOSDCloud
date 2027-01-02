#requires -Version 5.1

function Test-OSDCloudWinPEStartupNetworkConnected {
    <#
    .SYNOPSIS
        Tests whether WinPE has an internet connection.

    .DESCRIPTION
        Checks TCP 1.1.1.1:80, then the Microsoft NCSI URL and a generic HTTP
        address. The total check is bounded by TimeoutSeconds.

    .PARAMETER TimeoutSeconds
        Maximum duration for all connection checks.

    .EXAMPLE
        PS> Test-OSDCloudWinPEStartupNetworkConnected

        Returns $true when any of the checks reaches the internet.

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
        [Parameter()]
        [ValidateRange(1, 30)]
        [int]$TimeoutSeconds = 6
    )

    $timer = [System.Diagnostics.Stopwatch]::StartNew()
    Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Network' -Message 'Checking internet' -LogOnly
    $tcpClient = $null
    $asyncResult = $null
    try {
        $tcpClient = [System.Net.Sockets.TcpClient]::new()
        $asyncResult = $tcpClient.BeginConnect('1.1.1.1', 80, $null, $null)
        $waitMilliseconds = [int][Math]::Min(2000, [Math]::Max(1, [Math]::Floor($TimeoutSeconds * 1000 - $timer.Elapsed.TotalMilliseconds)))
        if ($asyncResult.AsyncWaitHandle.WaitOne($waitMilliseconds, $false)) {
            $tcpClient.EndConnect($asyncResult)
            $timer.Stop()
            Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Network' -Message ('Internet is reachable ({0:N1}s)' -f $timer.Elapsed.TotalSeconds)
            return $true
        }
        Write-Verbose '[Test-OSDCloudWinPEStartupNetworkConnected] TCP probe timed out.'
    }
    catch {
        Write-Verbose '[Test-OSDCloudWinPEStartupNetworkConnected] TCP 1.1.1.1:80 is not reachable.'
    }
    finally {
        if ($asyncResult) { $asyncResult.AsyncWaitHandle.Close() }
        if ($tcpClient) { $tcpClient.Close() }
    }

    foreach ($uri in @('http://www.msftconnecttest.com/connecttest.txt', 'google.com')) {
        $remainingSeconds = [int][Math]::Floor($TimeoutSeconds - $timer.Elapsed.TotalSeconds)
        if ($remainingSeconds -lt 1) { break }
        $probeTimeout = [Math]::Min(2, $remainingSeconds)
        if (Test-OSDCloudWinPEInternetConnection -Uri $uri -TimeoutSec $probeTimeout) {
            $timer.Stop()
            Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Network' -Message ('Internet is reachable ({0:N1}s)' -f $timer.Elapsed.TotalSeconds)
            return $true
        }
    }

    $timer.Stop()
    Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Network' -Message ('Internet is not reachable ({0:N1}s)' -f $timer.Elapsed.TotalSeconds)
    return $false
}
