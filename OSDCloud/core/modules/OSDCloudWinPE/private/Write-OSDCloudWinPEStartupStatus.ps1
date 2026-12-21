#requires -Version 5.1

function Write-OSDCloudWinPEStartupStatus {
    [CmdletBinding()]
    [OutputType([void])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('START', 'WAIT', 'PASS', 'INFO', 'WARN', 'FAIL', 'SKIP')]
        [string]$Status,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Stage,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Message
    )

    $color = switch ($Status) {
        { $_ -in 'START', 'INFO', 'SKIP' } { 'DarkGray' }
        'WAIT' { 'Cyan' }
        'PASS' { 'Green' }
        'WARN' { 'Yellow' }
        'FAIL' { 'Red' }
    }

    $line = '[{0:s}] {1}: {2}' -f (Get-Date), $Stage, $Message
    Write-Host -Object $line -ForegroundColor $color
}
