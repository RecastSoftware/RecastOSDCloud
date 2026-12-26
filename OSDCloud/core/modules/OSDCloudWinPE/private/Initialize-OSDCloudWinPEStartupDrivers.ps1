#requires -Version 5.1

function Initialize-OSDCloudWinPEStartupDrivers {
    <#
    .SYNOPSIS
        Loads drivers from $WinPEDriver$ folders found on any attached drive

    .DESCRIPTION
        Scans every available drive letter for a $WinPEDriver$ folder. When
        found, recursively discovers all .inf files and loads each one using
        drvload.exe. Multiple drives can contribute drivers; all matches are
        processed.

        This is the PowerShell equivalent of the $WinPEDriver$ driver-loading
        loop in startnet.cmd / ReStartnet.cmd.

    .PARAMETER SubfolderPath
        The relative subfolder path to search for on each drive. Defaults
        to 'WinpeStartup\Drivers'.

    .EXAMPLE
        Initialize-OSDCloudWinPEStartupDrivers

        Scans all drive letters and loads every .inf found under $WinPEDriver$.

    .EXAMPLE
        Initialize-OSDCloudWinPEStartupDrivers -SubfolderPath 'MyDrivers'

        Scans all drive letters for a subfolder path MyDrivers instead of
        the default WinpeStartup\Drivers.

    .EXAMPLE
        Initialize-OSDCloudWinPEStartupDrivers -Verbose

        Loads drivers with detailed progress showing each drive and .inf file.

    .NOTES
        Author:  David Segura
        Module:  OSDCloud
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param (
        [Parameter(Mandatory = $false)]
        [ValidateNotNullOrEmpty()]
        [string]$SubfolderPath = 'WinpeStartup\Drivers'
    )

    begin {
        $skipExecution = $false
        if ($env:SystemDrive -ne 'X:') {
            Write-Warning 'Initialize-OSDCloudWinPEStartupDrivers: Not running in WinPE (SystemDrive is not X:). Exiting.'
            $skipExecution = $true
            return
        }

    }

    process {
        if ($skipExecution) { return }
        $driveLetters = [char[]](67..90)  # C through Z

        foreach ($letter in $driveLetters) {
            $driverFolder = '{0}:\{1}' -f $letter, $SubfolderPath
            Write-Verbose "[$($MyInvocation.MyCommand.Name)] Driver folder: $driverFolder"

            if (Test-Path -Path $driverFolder -PathType Container) {
                Write-Verbose "[$($MyInvocation.MyCommand.Name)] Found driver folder: $driverFolder"

                $infFiles = Get-ChildItem -Path $driverFolder -Filter '*.inf' -Recurse -ErrorAction SilentlyContinue |
                    Where-Object { -not $_.PSIsContainer }

                if (-not $infFiles) {
                    Write-Verbose "[$($MyInvocation.MyCommand.Name)] No .inf files found in $driverFolder"
                    continue
                }
                $infFiles = @($infFiles)
                $failedFiles = [System.Collections.Generic.List[string]]::new()
                Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Drivers' -Message "Loading startup drivers from ${letter}: ($($infFiles.Count))" -Detail $driverFolder

                foreach ($inf in $infFiles) {
                    # Write-Verbose "[$($MyInvocation.MyCommand.Name)] Loading driver: $($inf.FullName)"
                    $global:LASTEXITCODE = 0
                    $driverOutput = @(Invoke-OSDCloudWinPEDriverLoad -InfPath $inf.FullName | ForEach-Object { [string]$_ })
                    $driverExitCode = $global:LASTEXITCODE
                    if ($driverExitCode -ne 0) { $failedFiles.Add($inf.Name) }
                    Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Drivers' -Message "$($inf.FullName) (exit $driverExitCode)" -Detail $driverOutput -LogOnly
                }

                $loadedCount = $infFiles.Count - $failedFiles.Count
                if ($failedFiles.Count) {
                    Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Drivers' -Message "Startup drivers loaded from ${letter}: $loadedCount of $($infFiles.Count)" `
                        -Detail "Not loaded: $($failedFiles -join ', ')"
                }
                else {
                    Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Drivers' -Message "Startup drivers loaded from ${letter}: $loadedCount"
                }
            }
        }
    }

    end {
        if ($skipExecution) { return }
        Write-Verbose '[Initialize-OSDCloudWinPEStartupDrivers] Complete'
    }
}
