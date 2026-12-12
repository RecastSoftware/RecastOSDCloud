#requires -Version 5.1

function Initialize-OSDCloudWinPEStartupEnvironment {
    <#
    .SYNOPSIS
        Initializes the WinPE shell environment for OS deployment

    .DESCRIPTION
        Creates missing shell profile folders, initializes or corrects
        process-level environment variables, and initializes or corrects
        registry values needed by Windows PE before PowerShell modules or
        deployment scripts run.

        Built-in shell setup emits verbose messages only when it creates a
        missing folder or value, or corrects an existing value.

        This function is the PowerShell equivalent of the environment-setup
        section in startnet.cmd / ReStartnet.cmd and should be called early
        in the WinPE boot sequence.

        Actions performed:
          - Imports X:\WinpeStartup\core\*\*.env into the process environment
          - Creates shell profile directories under SystemDrive
          - Sets APPDATA, HOMEDRIVE, HOMEPATH, LOCALAPPDATA, USERPROFILE
          - Writes the USERDATA registry value to the Session Manager Environment key
          - Sets the PowerShell execution policy to Bypass via registry
          - Imports X:\WinpeStartup\core\*\winpe-reg\*.reg using reg.exe import
          - Adds X:\WinpeStartup\core\*\winpe-root-cer\*.cer to the machine Root store

        Core files, including hidden files named .env, are loaded from immediate
        Core subfolders in sorted full-path order. Later assignments overwrite
        earlier values. Shell profile variables, selected-profile JSON environment
        values, and then selected-profile environment files are applied afterward
        and take precedence over Core values.

        Entries use literal, single-line NAME=VALUE syntax. Blank lines and
        full-line # comments are ignored. Surrounding whitespace and matching
        outer quotes are removed; embedded equals signs are preserved. Expressions,
        variable references, escape sequences, and inline comments are not expanded.
        Multiline values and export syntax are not supported. Empty values use
        the current runtime's process environment semantics (removal on PS 5.1).
        Invalid entries and file failures warn and continue without logging values.
        Missing Core content is allowed. Imported values are not persisted.
        Environment import output is summarized by one pass or fail message when
        files are discovered or discovery fails.
        With -Verbose, Core discovery and each asset-file search report their full
        paths.

        After built-in registry setup, Core registry files are imported, followed
        by root certificates using certutil.exe -addstore root. Each file type is
        processed in sorted full-path order, including hidden files, without
        searching deeper folders. Missing import folders are allowed. Discovery,
        process launch, and nonzero exit-code failures warn and continue with
        remaining files. Registry imports may overwrite existing keys; certificates
        are trusted in the local machine Root store for the current WinPE instance.
        Registry and certificate tool output is suppressed and summarized by one
        pass or fail message for each file type.

        Core asset discovery and imports require a valid Recast license
        (Get-OSDCloudWinPECoreLicense IsValid). Missing or invalid licenses skip assets
        without errors, warnings, or asset summaries. Built-in shell setup
        remains available regardless of license state.

    .EXAMPLE
        PS> Initialize-OSDCloudWinPEStartupEnvironment

        Imports Core environment files, creates shell folders, sets environment
        variables, and writes registry keys for the current WinPE session.

    .EXAMPLE
        PS> Initialize-OSDCloudWinPEStartupEnvironment -Verbose

        Reports built-in folders and values created or corrected, if any.

    .INPUTS
        None. This function does not accept pipeline input.

    .OUTPUTS
        None.

    .NOTES
        Author:  David Segura
        Company: Recast Software
        Version: 1.0.0
        Date:    2026-10-06
        Module:  OSDCloud
        Runs only when SystemDrive is X:.
        Core imports require reg.exe and certutil.exe and permission to modify
        the WinPE registry and local machine certificate store.

    .LINK
        https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/reg-import

    .LINK
        https://learn.microsoft.com/en-us/windows-server/administration/windows-commands/certutil
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param ()

    begin {
        $skipExecution = $false
        if ($env:SystemDrive -ne 'X:') {
            Write-Warning 'Initialize-OSDCloudWinPEStartupEnvironment: Not running in WinPE (SystemDrive is not X:). Exiting.'
            $skipExecution = $true
            return
        }

        $systemDrive = $env:SystemDrive
        $profileRoot = Join-Path -Path $systemDrive -ChildPath 'windows\system32\config\systemprofile'
    }

    process {
        if ($skipExecution) { return }
        $corePath = Join-Path -Path $systemDrive -ChildPath 'WinpeStartup\core'
        $coreFolders = @()
        $coreDiscoverySucceeded = $true
        $canImportAssets = Test-OSDCloudWinPEStartupAssetLicense
        if ($canImportAssets) {
            Write-Verbose "[$($MyInvocation.MyCommand.Name)] $corePath"
            try {
                if (Test-Path -LiteralPath $corePath -PathType Container -ErrorAction Stop) {
                    $coreFolders = @(Get-ChildItem -LiteralPath $corePath -Directory -Force -ErrorAction Stop)
                }
            }
            catch {
                $coreDiscoverySucceeded = $false
                Write-Warning "Initialize-OSDCloudWinPEStartupEnvironment: Failed to discover Core folders in '$corePath'."
            }

            $assetPaths = @($coreFolders | ForEach-Object { $_.FullName })
            Import-OSDCloudWinPEStartupAssets -Path $assetPaths -AssetType Environment -DiscoverySucceeded $coreDiscoverySucceeded -SystemDrive $systemDrive
        }

        # ── Shell Folders ───────────────────────────────────────────────
        $shellFolders = @(
            Join-Path -Path $systemDrive -ChildPath 'Program Files\WindowsPowerShell\Scripts'
            Join-Path -Path $profileRoot -ChildPath 'AppData\Local'
            Join-Path -Path $profileRoot -ChildPath 'AppData\Roaming'
            Join-Path -Path $profileRoot -ChildPath 'Desktop'
            Join-Path -Path $profileRoot -ChildPath 'Documents\WindowsPowerShell'
            Join-Path -Path $systemDrive -ChildPath 'windows\system32\WindowsPowerShell\v1.0\Scripts'
        )

        foreach ($folder in $shellFolders) {
            if (-not (Test-Path -LiteralPath $folder -PathType Container -ErrorAction Stop)) {
                New-Item -Path $folder -ItemType Directory -Force -ErrorAction Stop | Out-Null
                Write-Verbose "[$($MyInvocation.MyCommand.Name)] Created shell folder because it was missing: $folder"
            }
        }

        # ── Environment Variables (process scope) ───────────────────────
        $startupEnvironment = [ordered]@{
            APPDATA      = Join-Path -Path $profileRoot -ChildPath 'AppData\Roaming'
            HOMEDRIVE    = $systemDrive
            HOMEPATH     = '\windows\system32\config\systemprofile'
            LOCALAPPDATA = Join-Path -Path $profileRoot -ChildPath 'AppData\Local'
            USERPROFILE  = $profileRoot
        }
        foreach ($name in $startupEnvironment.Keys) {
            $expectedValue = [string]$startupEnvironment[$name]
            $existingValue = [Environment]::GetEnvironmentVariable($name, [EnvironmentVariableTarget]::Process)
            if ([string]::IsNullOrWhiteSpace($existingValue)) {
                [Environment]::SetEnvironmentVariable($name, $expectedValue, [EnvironmentVariableTarget]::Process)
                Write-Verbose "[$($MyInvocation.MyCommand.Name)] Created process environment variable '$name' because it was missing: $expectedValue"
            }
            elseif ([string]::Equals($existingValue, $expectedValue, [StringComparison]::OrdinalIgnoreCase)) {
                continue
            }
            else {
                [Environment]::SetEnvironmentVariable($name, $expectedValue, [EnvironmentVariableTarget]::Process)
                Write-Verbose "[$($MyInvocation.MyCommand.Name)] Corrected process environment variable '$name' from '$existingValue' to '$expectedValue'"
            }
        }

        # ── Registry: USERDATA environment variable ─────────────────────
        $userDataPath  = Join-Path -Path $systemDrive -ChildPath 'Windows\System32\Config\SystemProfile'
        $envRegKeyPath = 'HKLM:\SYSTEM\ControlSet001\Control\Session Manager\Environment'
        $envRegistryKey = Get-Item -Path $envRegKeyPath -ErrorAction Stop
        $existingUserData = [string]$envRegistryKey.GetValue('USERDATA', '')
        if ([string]::IsNullOrWhiteSpace($existingUserData)) {
            Set-ItemProperty -Path $envRegKeyPath -Name 'USERDATA' -Value $userDataPath -Type String -Force -ErrorAction Stop
            Write-Verbose "[$($MyInvocation.MyCommand.Name)] Set registry USERDATA because it was missing: $userDataPath"
        }
        elseif (-not [string]::Equals($existingUserData, $userDataPath, [StringComparison]::OrdinalIgnoreCase)) {
            Set-ItemProperty -Path $envRegKeyPath -Name 'USERDATA' -Value $userDataPath -Type String -Force -ErrorAction Stop
            Write-Verbose "[$($MyInvocation.MyCommand.Name)] Corrected registry USERDATA from '$existingUserData' to '$userDataPath'"
        }

        # ── Registry: PowerShell execution policy ───────────────────────
        $psRegKeyPath = 'HKLM:\SOFTWARE\Microsoft\PowerShell\1\ShellIds\Microsoft.PowerShell'
        $psRegistryKey = Get-Item -Path $psRegKeyPath -ErrorAction Stop
        $existingExecutionPolicy = [string]$psRegistryKey.GetValue('ExecutionPolicy', '')
        if ([string]::IsNullOrWhiteSpace($existingExecutionPolicy)) {
            Set-ItemProperty -Path $psRegKeyPath -Name 'ExecutionPolicy' -Value 'Bypass' -Type String -Force -ErrorAction Stop
            Write-Verbose '[Initialize-OSDCloudWinPEStartupEnvironment] Set registry ExecutionPolicy because it was missing: Bypass'
        }
        elseif (-not [string]::Equals($existingExecutionPolicy, 'Bypass', [StringComparison]::OrdinalIgnoreCase)) {
            Set-ItemProperty -Path $psRegKeyPath -Name 'ExecutionPolicy' -Value 'Bypass' -Type String -Force -ErrorAction Stop
            Write-Verbose "[Initialize-OSDCloudWinPEStartupEnvironment] Corrected registry ExecutionPolicy from '$existingExecutionPolicy' to 'Bypass'"
        }

        if ($canImportAssets) {
            Import-OSDCloudWinPEStartupAssets -Path $assetPaths -AssetType Registry, Certificate -DiscoverySucceeded $coreDiscoverySucceeded -SystemDrive $systemDrive
        }
    }

    end {
        if ($skipExecution) { return }
    }
}
