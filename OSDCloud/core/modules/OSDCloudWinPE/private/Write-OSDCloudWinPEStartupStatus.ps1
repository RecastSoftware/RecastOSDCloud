#requires -Version 5.1

function Write-OSDCloudWinPEStartupStatus {
    <#
    .SYNOPSIS
        Writes one OSDCloud WinPE status line and records it in the startup log.

    .DESCRIPTION
        Shows a short line with a colored mark and no time stamp. In WinPE the line, its stage, the time and any
        Detail are also written to X:\Windows\Temp\osdcloudwinpe-startup.log. A log failure never stops startup.

        The marks are the square root sign, the multiplication sign and the ellipsis because the WinPE console
        fonts (Consolas, Lucida Console) have no check mark or ballot cross.

    .PARAMETER Status
        Specifies HEADING for the title of a phase, PASS after a step succeeded, WARN when startup continues without
        the expected result, FAIL for a failed step, and START, WAIT, INFO or SKIP for a step under way or a fact.

    .PARAMETER Stage
        Specifies the component. It is written to the log only, so the Message must be clear without it.

    .PARAMETER Message
        Specifies the short text for the console and the log.

    .PARAMETER Detail
        Specifies extra lines, such as paths, for the log only. Do not pass passwords or keys.

    .PARAMETER LogOnly
        Writes to the log and shows nothing.

    .EXAMPLE
        Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Files' -Message 'Startup files copied: D:' -Detail 'D:\WinpeStartup'

        Shows a green mark with the message and logs the folder.

    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('HEADING', 'START', 'WAIT', 'PASS', 'INFO', 'WARN', 'FAIL', 'SKIP')]
        [string]$Status,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Stage,

        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$Message,

        [Parameter()]
        [AllowNull()]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]]$Detail,

        [Parameter()]
        [switch]$LogOnly
    )

    if (-not $LogOnly) {
        if ($Status -eq 'HEADING') {
            Write-Host -Object $Message -ForegroundColor DarkCyan
        }
        else {
            # Character codes keep this file ASCII for Windows PowerShell 5.1.
            switch ($Status) {
                'PASS' { $mark = [char]0x221A; $color = 'Green' }
                'WARN' { $mark = '!'; $color = 'Yellow' }
                'FAIL' { $mark = [char]0x00D7; $color = 'Red' }
                default { $mark = [char]0x2026; $color = 'DarkGray' }
            }
            Write-Host -Object "  $mark " -ForegroundColor $color -NoNewline
            Write-Host -Object $Message
        }
    }

    if ($env:SystemDrive -ne 'X:') { return }
    try {
        $prefix = '[{0:s}] [{1}] {2}: ' -f (Get-Date), $Status, $Stage
        $lines = @($Message) + @($Detail | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $text = ($lines | ForEach-Object { $prefix + $_ + [Environment]::NewLine }) -join ''
        $mutex = [System.Threading.Mutex]::new($false, 'Local\OSDCloudWinPEStartupLog')
        $lockTaken = $false
        try {
            try {
                $lockTaken = $mutex.WaitOne(5000)
            }
            catch [System.Threading.AbandonedMutexException] {
                $lockTaken = $true
            }
            if (-not $lockTaken) {
                throw 'Timed out waiting to write the startup log.'
            }
            [IO.File]::AppendAllText('X:\Windows\Temp\osdcloudwinpe-startup.log', $text)
        }
        finally {
            if ($lockTaken) { $mutex.ReleaseMutex() }
            $mutex.Dispose()
        }
    }
    catch {
        Write-Verbose "[Write-OSDCloudWinPEStartupStatus] Could not write the startup log: $($_.Exception.Message)"
    }
}
