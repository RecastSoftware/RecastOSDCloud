#requires -Version 5.1

$script:OSDCloudStatusLogPath = $null

function Write-OSDCloudStatus {
    <#
    .SYNOPSIS
        Writes one Deploy-OSDCloud status line and records it in the deployment log.

    .DESCRIPTION
        Shows a short line with a colored mark and no time stamp. The line, the time and any Detail are also written
        to osdcloud-deploy.log in $env:TEMP\osdcloud-logs when that folder exists. After WinPE log collection,
        subsequent lines go to the copied log on the target volume. A log failure never stops a deployment.

        The marks are the square root sign, the multiplication sign and the ellipsis because the WinPE console
        fonts (Consolas, Lucida Console) have no check mark or ballot cross.

    .PARAMETER Status
        Specifies HEADING for the title of a phase or step, PASS after something succeeded, WARN when deployment
        continues without the expected result, FAIL for a failure, and INFO for work under way or a fact.

    .PARAMETER Message
        Specifies the short text for the console and the log. Line breaks are replaced with spaces on the console.

    .PARAMETER Detail
        Specifies extra text, such as paths, URLs and tool output, for the log only. Do not pass passwords or keys.

    .PARAMETER LogOnly
        Writes to the log and shows nothing.

    .EXAMPLE
        Write-OSDCloudStatus -Status PASS -Message 'Windows image is in the local cache' -Detail 'D:\OSDCloud\OS\install.esd'

        Shows a green mark with the message and logs the path.

    .OUTPUTS
        None.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param (
        [Parameter(Mandatory)]
        [ValidateSet('HEADING', 'PASS', 'INFO', 'WARN', 'FAIL')]
        [string]$Status,

        [Parameter(Mandatory)]
        [AllowEmptyString()]
        [string]$Message,

        [Parameter()]
        [AllowNull()]
        [AllowEmptyCollection()]
        [AllowEmptyString()]
        [string[]]$Detail,

        [Parameter()]
        [switch]$LogOnly
    )

    # A status line must never end a deployment, so an empty message is ignored.
    if ([string]::IsNullOrWhiteSpace($Message)) { return }

    if (-not $LogOnly) {
        $text = ($Message -replace '\s*[\r\n]+\s*', ' ').Trim()
        if ($Status -eq 'HEADING') {
            Write-Host -Object $text -ForegroundColor DarkCyan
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
            Write-Host -Object $text
        }
    }

    try {
        # The folder is not created here, so a step that removes the logs does not get them back.
        $logsPath = if ($script:OSDCloudStatusLogPath) {
            $script:OSDCloudStatusLogPath
        }
        else {
            [IO.Path]::Combine($env:TEMP, 'osdcloud-logs')
        }
        if (-not [IO.Directory]::Exists($logsPath)) { return }
        $prefix = '[{0:s}] [{1}] ' -f [datetime]::Now, $Status
        $lines = @(@($Message) + @($Detail) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } |
            ForEach-Object { $_ -split '\r?\n' } | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $logText = ($lines | ForEach-Object { $prefix + $_.TrimEnd() + "`r`n" }) -join ''
        [IO.File]::AppendAllText([IO.Path]::Combine($logsPath, 'osdcloud-deploy.log'), $logText)
    }
    catch {
        Write-Verbose "[Write-OSDCloudStatus] Could not write the deployment log: $($_.Exception.Message)"
    }
}
