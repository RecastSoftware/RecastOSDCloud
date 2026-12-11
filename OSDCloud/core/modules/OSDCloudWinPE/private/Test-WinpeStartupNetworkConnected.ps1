#requires -Version 5.1

function Test-WinpeStartupNetworkConnected {
    <#
    .SYNOPSIS
        Tests whether WinPE has an internet connection.

    .DESCRIPTION
        Opens a TCP connection to 1.1.1.1:80 first because Test-NetConnection is
        not available in WinPE. When that fails, requests the Microsoft NCSI test
        URL (plain HTTP, what Windows uses natively) and then a generic HTTP
        address with Test-OSDCloudInternetConnection.

    .EXAMPLE
        PS> Test-WinpeStartupNetworkConnected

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
    param ()

    $tcpClient = $null
    try {
        $tcpClient = [System.Net.Sockets.TcpClient]::new('1.1.1.1', 80)
        return $true
    }
    catch {
        Write-Verbose 'Test-WinpeStartupNetworkConnected: TCP 1.1.1.1:80 is not reachable.'
    }
    finally {
        if ($tcpClient) { $tcpClient.Close() }
    }

    if (Test-OSDCloudInternetConnection -Uri 'http://www.msftconnecttest.com/connecttest.txt') {
        return $true
    }
    [bool](Test-OSDCloudInternetConnection)
}
