#requires -Version 5.1

function Initialize-OSDCloudWinPEStartupFiles {
    <#
    .SYNOPSIS
        Copies content from $WinPE$ folders found on any attached drive into the WinPE RAM disk

    .DESCRIPTION
        Scans every available drive letter for a $WinPE$ folder. When found,
        uses robocopy to mirror the folder contents into the root of the
        SystemDrive (X:\ in WinPE). Existing files that are not in the source
        are preserved (extra files are not deleted). Multiple drives can
        contribute content; all matches are processed.

        This is the PowerShell equivalent of the $WinPE$ content-copy loop
        in startnet.cmd / ReStartnet.cmd.

    .PARAMETER SubfolderPath
        The relative subfolder path to search for on each drive. Defaults
        to 'WinpeStartup\Files'.

    .EXAMPLE
        Initialize-OSDCloudWinPEStartupFiles

        Scans all drive letters and copies content from every $WinPE$ folder.

    .EXAMPLE
        Initialize-OSDCloudWinPEStartupFiles -SubfolderPath 'MyContent'

        Scans all drive letters for a subfolder path MyContent instead of
        the default WinpeStartup\Files.

    .EXAMPLE
        Initialize-OSDCloudWinPEStartupFiles -Verbose

        Copies content with detailed progress showing each source drive.

    .NOTES
        Author:  David Segura
        Module:  OSDCloud
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param (
        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string]$SubfolderPath = 'WinpeStartup\Files'
    )

    begin {
        $skipExecution = $false
        if ($env:SystemDrive -ne 'X:') {
            Write-Warning 'Initialize-OSDCloudWinPEStartupFiles: Not running in WinPE (SystemDrive is not X:). Exiting.'
            $skipExecution = $true
            return
        }

        Write-Verbose '[Initialize-OSDCloudWinPEStartupFiles] Starting content scan'
    }

    process {
        if ($skipExecution) { return }
        $driveLetters = [char[]](67..90)  # C through Z
        $destination = Join-Path -Path $env:SystemDrive -ChildPath '\'

        foreach ($letter in $driveLetters) {
            $contentFolder = '{0}:\{1}' -f $letter, $SubfolderPath

            if (Test-Path -Path $contentFolder -PathType Container) {
                Write-Verbose "[$($MyInvocation.MyCommand.Name)] Found content folder: $contentFolder"

                Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Files' -Message "Copying startup files from ${letter}:" -Detail $contentFolder
                # Write-Verbose "[$($MyInvocation.MyCommand.Name)] Copying content from $contentFolder to $destination"
                $global:LASTEXITCODE = 0
                Invoke-OSDCloudWinPERobocopy -Source $contentFolder -Destination $destination
                # Robocopy reports success with exit codes 0 through 7.
                $copyExitCode = $global:LASTEXITCODE
                if ($copyExitCode -ge 8) {
                    Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Files' -Message "Some startup files were not copied from ${letter}:" -Detail "robocopy.exe exit code $copyExitCode"
                }
                else {
                    Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Files' -Message "Startup files copied from ${letter}:" -Detail "robocopy.exe exit code $copyExitCode"
                }
            }
        }
    }

    end {
        if ($skipExecution) { return }
        Write-Verbose '[Initialize-OSDCloudWinPEStartupFiles] Complete'
    }
}
