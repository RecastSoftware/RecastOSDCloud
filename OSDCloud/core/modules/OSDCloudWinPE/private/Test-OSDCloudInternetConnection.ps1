<#
.SYNOPSIS
Tests a Uri with a bounded Invoke-WebRequest HEAD request.
.DESCRIPTION
Returns whether a HEAD request succeeds before the timeout.
.PARAMETER Uri
The address to test.
.PARAMETER TimeoutSec
Maximum request duration in seconds.
.LINK
https://github.com/OSDeploy/OSD/tree/master/Docs
#>
function Test-OSDCloudInternetConnection
{
    [CmdletBinding()]
    param
    (
        [Parameter(ValueFromPipeline)]
        # Uri to test
        [System.Uri]
        $Uri = 'google.com',

        [Parameter()]
        [ValidateRange(1, 30)]
        [int]$TimeoutSec = 5
    )
    $Params = @{
        Method = 'Head'
        Uri = $Uri
        UseBasicParsing = $true
        TimeoutSec = $TimeoutSec
        Headers = @{'Cache-Control'='no-cache'}
    }

    try {
        Write-Verbose "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Test-OSDCloudInternetConnection OK: $Uri"
        Invoke-WebRequest @Params | Out-Null
        $true
    }
    catch {
        Write-Verbose "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Test-OSDCloudInternetConnection FAIL: $Uri"
        $false
    }
    finally {
        $Error.Clear()
    }
}