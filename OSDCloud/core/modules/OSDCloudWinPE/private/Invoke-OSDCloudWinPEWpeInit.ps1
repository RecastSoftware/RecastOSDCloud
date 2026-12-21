#requires -Version 5.1

function Invoke-OSDCloudWinPEWpeInit {
    <#
    .SYNOPSIS
        Wrapper around wpeinit.exe for WinPE initialization

    .DESCRIPTION
        Calls wpeinit.exe to perform WinPE hardware initialization. This
        wrapper exists so that Pester tests can mock the external executable.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param ()

    $null = & wpeinit.exe 2>&1
    if ($null -ne $LASTEXITCODE -and $LASTEXITCODE -ne 0) {
        Write-Warning "Invoke-OSDCloudWinPEWpeInit: wpeinit.exe returned exit code $LASTEXITCODE."
    }
}
