#requires -Version 5.1

function Invoke-OSDCloudWinPE {
    <#
    .SYNOPSIS
        Selects and runs an OSDCloud WinPE profile

    .DESCRIPTION
        Executes the OSDCloud WinPE sequence from a single entry point.
        The function can optionally load defaults from module JSON, discover and
        apply a startup profile, and then run startup steps in order including
        environment setup, drivers, files, hardware checks, connectivity, module
        updates, script execution, and optional URL/command invocations.
        Set OSDCLOUDWINPE_STARTUP_VERBOSE to true to enable verbose output for
        this function and its startup helpers without passing -Verbose. The
        setting is off when the variable is missing or has any other value;
        explicitly passing -Verbose remains supported.
        Concise startup progress is written to the console and transcript at
        X:\Windows\Temp\osdcloudwinpe.log. Wait messages state their purpose
        and limit; stage durations help identify slow startup steps.

        Discovers only OSDCloud\winpe-profiles\<id>\osdcloudwinpeprofile.json on attached
        drives. Each folder name matches info.id; info.name is the display name.
        osdcloudBoot contains build-time
        requirements and module injection settings;         osdcloudWinPE controls
        runtime checks and startup/main/shutdown commands. Active profiles require
        at least one Main command; empty Startup and Shutdown phases are skipped.
        Deployment can be configured directly in osdcloudWinPE.main.commands. With no profiles,
        Deploy-OSDCloud runs after the standard startup checks.
        Legacy winpestartup.json and Invoke-WinpeStartup remain separate.

        Import OSDCloudWinPE before calling this command. All startup helpers,
        defaults, licensing helpers, and UI resources belong to this module.
        Child command sessions explicitly import the running OSDCloud WinPE manifest.
        OSDCloud-specific profile commands require OSDCloud; ordinary startup does
        not import it. Requested OSDCloud updates still run.

        When more than one profile is found, a profile selection window is
        shown. Use -CLI to select from a numbered console prompt instead. A
        single profile is selected automatically.

        Wi-Fi profiles in the boot image (X:\WinpeStartup\core\*\wlan-profiles)
        connect automatically during Initialize network, before the OSDCloud WinPE
        opens. Wi-Fi requires a WinRE based boot image with the wireless
        components and a wireless adapter. When the device is still offline, the
        profile selection window opens on its Wi-Fi page. The Wi-Fi page also
        disconnects wireless adapters (saved profiles are kept) and shows
        connection and IP information. With -CLI, when the
        window cannot be shown, or when no window is shown (no or one profile),
        the console Wi-Fi selector opens instead.
        A profile with a password token requires a successful masked password
        prompt before its assets or commands run, including single-profile startup.
        The WPF password dialog retries incorrect entries; -CLI uses console entry.
        Cancelling the password prompt returns to profile selection, including
        after single-profile auto-selection. Profile selection requires a choice;
        the runtime window has no Cancel action and cannot be closed or escaped.
        An empty supplied ProfilePassword stops startup without deployment.
        This gates normal selection only; profile JSON and scripts are not encrypted.

        Environment setup imports literal NAME=VALUE entries from
        X:\WinpeStartup\core\*\*.env, including hidden .env files, in sorted
        full-path order without searching deeper folders. Core entries are
        process-scoped defaults; shell profile variables take precedence.
        Blank lines and full-line # comments are ignored, matching outer quotes
        are removed, and expressions are not evaluated. Invalid entries and
        file failures warn and continue without logging values.

        Environment setup also imports X:\WinpeStartup\core\*\winpe-reg\*.reg
        into the WinPE registry using reg.exe import, then adds certificates from
        X:\WinpeStartup\core\*\winpe-root-cer\*.cer to the local machine Root
        store using certutil.exe -addstore root. Files are sorted by full path
        within each type; discovery and import failures warn and continue.

        A selected profile may include an env object. String
        values are assigned to the current
        process, overwriting existing values. Child PowerShell command sessions
        inherit the resulting environment.

        Optional encryptedEnv maps names to tokens from Protect-OSDCloudWinPEProfileString.
        After profile selection, a masked console prompt unlocks all entries using
        one shared password. Authentication failures retry; empty input or Ctrl+C
        cancels without running selected-profile assets or commands. Malformed tokens
        stop execution. Existing system-wide initialization precedes profile selection.
        Unlocked variables override selected-profile .env entries before command
        phases run. Original parent-process values are restored
        when this function exits; children retain their inherited values. Values are
        plaintext in memory and must not be printed by consuming scripts.

        After valid profile JSON and its environment section are applied, a
        selected folder-based profile imports immediate *.env files (including
        hidden .env), winpe-reg\*.reg, and winpe-root-cer\*.cer using the same
        rules as Core. Profile environment files override Core, shell defaults,
        and profile JSON environment values. Profile registry imports follow
        Core imports and can overwrite their keys; root certificates are added
        to the same machine Root store. Other profiles are not processed.

        Core and selected-profile asset files require a valid Recast license
        (Get-OSDCloudWinPECoreLicense IsValid). Without one, asset discovery and imports
        are skipped without errors, warnings, or asset summaries. Profile JSON
        loading, its env section, and built-in shell setup are not
        license-gated.

        This function only runs in WinPE where SystemDrive is X:. If it is called
        outside WinPE, it writes a warning and exits without running startup steps.

    .PARAMETER CLI
        Uses the numbered console prompt to select a profile when more than one
        profile is found. By default, a profile selection window is shown. If
        the window cannot be displayed, the console prompt is used.

    .PARAMETER SkipOnScreenKeyboard
        Skips launching the on-screen keyboard check.

    .PARAMETER ShowPnpDevices
        Shows the Plug and Play device hardware window (`Show-OSDCloudWinPEStartupDevices`). By default this window is not displayed.

    .PARAMETER ShowPnpErrors
        Shows the Plug and Play device error window (`Show-OSDCloudWinPEStartupDeviceErrors`). By default this window is not displayed.


    .PARAMETER SkipIPConfig
        Skips displaying IP configuration details.

    .PARAMETER SkipUpdateOSDCloud
        Skips updating the OSDCloud module. Profiles always set this and list
        OSDCloud in UpdateModule when it should be updated.

    .PARAMETER InstallModule
        One or more module names to install from the PowerShell Gallery during
        startup when no version is installed. An installed module is not updated.

    .PARAMETER UpdateModule
        One or more module names to install or update to the latest PowerShell
        Gallery version during startup. A name in both InstallModule and
        UpdateModule is only updated.

    .PARAMETER InvokeStartupCommand
        One or more PowerShell command lines or URLs to execute during startup in a
        single child PowerShell process. Entries beginning with 'http://' or 'https://'
        are automatically wrapped as 'Invoke-RestMethod -Uri <url> | Invoke-Expression'.
        Each nonblank entry runs in order in the phase's child process. Profile
        editor lines become separate entries; legacy multiline entries remain one block.
        Nonzero exit codes are checked when the command directly invokes a native
        application; exit codes left by native operations inside PowerShell functions
        do not fail the phase.

    .PARAMETER InvokeStartupCommandNoExit
        When specified, the child PowerShell window remains at an interactive prompt
        after commands complete. This pauses later phases until the window closes;
        the original command result is retained.

    .PARAMETER InvokeStartupCommandEA
        Controls command failure handling. 'Continue' reports the error, runs remaining
        commands, and proceeds to later phases. 'Stop' stops remaining commands and
        terminates the profile before later phases. Default is 'Continue'.

    .PARAMETER InvokeMainCommand
        One or more PowerShell command lines or URLs to execute during the main phase
        in a single child PowerShell process. Entries beginning with 'http://' or
        'https://' are automatically wrapped as
        'Invoke-RestMethod -Uri <url> | Invoke-Expression'. Each nonblank entry runs
        in order in one child process. Profile editor lines become separate entries;
        legacy multiline entries remain one block. Nonzero exit codes are checked
        when the command directly invokes a native application; exit codes left by
        native operations inside PowerShell functions do not fail the phase.

    .PARAMETER InvokeMainCommandNoExit
        When specified, the child PowerShell window remains at an interactive prompt
        after commands complete. This pauses later phases until the window closes;
        the original command result is retained.

    .PARAMETER InvokeMainCommandEA
        Controls command failure handling. 'Continue' reports the error, runs remaining
        commands, and proceeds to later phases. 'Stop' stops remaining commands and
        terminates the profile before later phases. Default is 'Continue'.

    .PARAMETER InvokeShutdownCommand
        One or more PowerShell command lines or URLs to execute during the shutdown
        phase in a single child PowerShell process. Entries beginning with 'http://'
        or         'https://' are automatically wrapped as
        'Invoke-RestMethod -Uri <url> | Invoke-Expression'. Each nonblank entry runs
        in order in one child process. Profile editor lines become separate entries;
        legacy multiline entries remain one block. Nonzero exit codes are checked
        when the command directly invokes a native application; exit codes left by
        native operations inside PowerShell functions do not fail the phase.

    .PARAMETER InvokeShutdownCommandNoExit
        When specified, the child PowerShell window remains at an interactive prompt
        after commands complete. This pauses profile completion until the window closes;
        the original command result is retained.

    .PARAMETER InvokeShutdownCommandEA
        Controls command failure handling. 'Continue' reports the error and runs remaining
        commands. 'Stop' stops the remaining Shutdown commands. Default is 'Continue'.

    .PARAMETER EnvironmentPassword
        Supplies a SecureString password for the selected profile's encryptedEnv.
        Omit it for masked console entry with retries. A supplied incorrect or empty
        password stops execution without prompting. The caller owns the SecureString.
        This parameter cannot be set in profile JSON.

    .PARAMETER ProfilePassword
        Supplies a SecureString for a password-protected profile without prompting.
        An incorrect password terminates; empty input cancels. Independent of
        EnvironmentPassword, which unlocks encryptedEnv. The caller owns it.

    .EXAMPLE
        PS> Invoke-OSDCloudWinPE

        Runs the startup workflow with default behavior.

    .EXAMPLE
        PS> Invoke-OSDCloudWinPE -Verbose

        Runs the startup workflow and writes verbose progress details.

    .EXAMPLE
        PS> Invoke-OSDCloudWinPE -SkipIPConfig

        Runs startup but skips the IP configuration display step.

    .EXAMPLE
        PS> Invoke-OSDCloudWinPE -CLI

        Runs startup and selects a profile with the numbered console prompt
        instead of the profile selection window.

    .INPUTS
        None. This function does not accept pipeline input.

    .OUTPUTS
        None.

    .NOTES
        Author:  David Segura
        Company: Recast Software
        Version: 1.0.0
        Date:    2026-11-04
        Module:  OSDCloudWinPE
        This function is intended for WinPE scenarios.
    #>
    [CmdletBinding()]
    [OutputType([void])]
    param (
        [Parameter()]
        [switch]$CLI,

        [Parameter()]
        [switch]$SkipOnScreenKeyboard,

        [Parameter()]
        [switch]$ShowPnpDevices,

        [Parameter()]
        [switch]$ShowPnpErrors,


        [Parameter()]
        [switch]$SkipIPConfig,

        [Parameter()]
        [switch]$SkipUpdateOSDCloud,

        [Parameter()]
        [string[]]$InstallModule,

        [Parameter()]
        [string[]]$UpdateModule,

        [Parameter()]
        [string[]]$InvokeStartupCommand,

        [Parameter()]
        [switch]$InvokeStartupCommandNoExit,

        [Parameter()]
        [ValidateSet('Continue', 'Stop')]
        [string]$InvokeStartupCommandEA = 'Continue',

        [Parameter()]
        [string[]]$InvokeMainCommand,

        [Parameter()]
        [switch]$InvokeMainCommandNoExit,

        [Parameter()]
        [ValidateSet('Continue', 'Stop')]
        [string]$InvokeMainCommandEA = 'Continue',

        [Parameter()]
        [string[]]$InvokeShutdownCommand,

        [Parameter()]
        [switch]$InvokeShutdownCommandNoExit,

        [Parameter()]
        [ValidateSet('Continue', 'Stop')]
        [string]$InvokeShutdownCommandEA = 'Continue',

        [Parameter()]
        [System.Security.SecureString]$EnvironmentPassword,

        [Parameter()]
        [System.Security.SecureString]$ProfilePassword
    )

    if ([string]::Equals($env:OSDCLOUDWINPE_STARTUP_VERBOSE, 'true', [System.StringComparison]::OrdinalIgnoreCase)) {
        $VerbosePreference = 'Continue'
        Write-Verbose '[Invoke-OSDCloudWinPE] Verbose startup output is enabled by OSDCLOUDWINPE_STARTUP_VERBOSE.'
    }

    $Error.Clear()
    $skipExecution = $false
    $startupTranscriptStarted = $false
    $originalEncryptedEnvironment = [ordered]@{}
    $unlockedEnvironment = $null
    try {

        if ($env:SystemDrive -ne 'X:') {
            Write-Warning 'Invoke-OSDCloudWinPE: Not running in WinPE (SystemDrive is not X:). Exiting.'
            $skipExecution = $true
            return
        }

        $startupSystemDrive = $env:SystemDrive
        $startupStopwatch = [System.Diagnostics.Stopwatch]::StartNew()
        $startupLogPath = 'X:\Windows\Temp\osdcloudwinpe.log'
        try {
            $startupLogDirectory = Split-Path -Path $startupLogPath -Parent
            if (-not (Test-Path -LiteralPath $startupLogDirectory -PathType Container)) {
                New-Item -Path $startupLogDirectory -ItemType Directory -Force -ErrorAction Stop | Out-Null
            }

            $null = Start-Transcript -Path $startupLogPath -Force -ErrorAction Stop
            $startupTranscriptStarted = $true
        }
        catch {
            Write-Warning "Invoke-OSDCloudWinPE: Failed to start log '$startupLogPath': $($_.Exception.Message)"
        }

        $switchLikeParameters = @(
            'SkipOnScreenKeyboard',
            'ShowPnpDevices',
            'ShowPnpErrors',
            'SkipIPConfig',
            'SkipUpdateOSDCloud',
            'InvokeStartupCommandNoExit',
            'InvokeMainCommandNoExit',
            'InvokeShutdownCommandNoExit'
        )

        $arrayParameters = @(
            'InstallModule',
            'UpdateModule',
            'InvokeStartupCommand',
            'InvokeMainCommand',
            'InvokeShutdownCommand'
        )

        $stringParameters = @(
            'InvokeStartupCommandEA',
            'InvokeMainCommandEA',
            'InvokeShutdownCommandEA'
        )

        $knownParameters = @($switchLikeParameters + $arrayParameters + $stringParameters)
        $defaultsPrefix = 'Invoke-OSDCloudWinPE:'
        $resolvedDefaults = [ordered]@{}
        $selectedProfile = $null
        $profileEnvironment = $null

        # Snapshot the parameter names that were pre-bound via $global:PSDefaultParameterValues.
        # These must not block profile overrides — only truly explicit caller args should win.
        $globalPreBoundParameters = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($globalKey in $global:PSDefaultParameterValues.Keys) {
            if ($globalKey -like "$($defaultsPrefix)*") {
                [void]$globalPreBoundParameters.Add($globalKey.Substring($defaultsPrefix.Length))
            }
        }

        function ConvertFrom-WinpeStartupJsonContent {
            [CmdletBinding()]
            param (
                [Parameter(Mandatory = $true)]
                [string]$RawContent
            )

            $sanitizedJson = $RawContent -replace '(?m)(?<=^([^"]|"[^"]*")*)//.*' -replace '(?ms)/\*.*?\*/'
            return (ConvertFrom-Json -InputObject $sanitizedJson -ErrorAction Stop)
        }

        function ConvertTo-WinpeStartupBoolean {
            [CmdletBinding()]
            param (
                [Parameter()]
                $Value
            )

            if ($Value -is [bool]) {
                return $Value
            }

            if ($Value -is [System.Management.Automation.SwitchParameter]) {
                return $Value.IsPresent
            }

            if ($Value -is [string]) {
                switch -Regex ($Value.Trim()) {
                    '^(?i:true|1|yes|y|on)$' {
                        return $true
                    }
                    '^(?i:false|0|no|n|off)$' {
                        return $false
                    }
                    default {
                        return [bool]$Value
                    }
                }
            }

            if ($null -eq $Value) {
                return $false
            }

            return [bool]$Value
        }

        function ConvertTo-WinpeStartupStringArray {
            [CmdletBinding()]
            param (
                [Parameter()]
                $Value
            )

            if ($null -eq $Value) {
                return @()
            }

            if ($Value -is [string]) {
                return @(
                    ($Value -split "(`r`n|`n|`r)") |
                        Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
                )
            }

            if ($Value -is [System.Collections.IEnumerable] -and $Value -isnot [string]) {
                return @(
                    $Value |
                        ForEach-Object { [string]$_ } |
                        Where-Object { -not [string]::IsNullOrWhiteSpace($_) }
                )
            }

            return @([string]$Value)
        }

        function Set-WinpeStartupProfileEnvironment {
            [CmdletBinding()]
            param (
                [Parameter()]
                $InputObject,

                [Parameter(Mandatory = $true)]
                [string]$SourceName
            )

            if ($InputObject -isnot [System.Management.Automation.PSCustomObject] -and $InputObject -isnot [System.Collections.IDictionary]) {
                Write-Warning "Invoke-OSDCloudWinPE: Skipping invalid Environment section from '$SourceName'. Expected a JSON object."
                return
            }

            $entries = @()

            if ($InputObject -is [System.Collections.IDictionary]) {
                foreach ($entry in $InputObject.GetEnumerator()) {
                    $entries += [pscustomobject]@{
                        Name  = [string]$entry.Key
                        Value = $entry.Value
                    }
                }
            }
            else {
                foreach ($property in $InputObject.PSObject.Properties) {
                    $entries += [pscustomobject]@{
                        Name  = [string]$property.Name
                        Value = $property.Value
                    }
                }
            }

            foreach ($entry in $entries) {
                if ([string]::IsNullOrWhiteSpace($entry.Name) -or $entry.Name.Contains('=') -or $entry.Name.Contains([char]0)) {
                    Write-Warning "Invoke-OSDCloudWinPE: Skipping invalid environment variable name from '$SourceName'."
                    continue
                }

                if ($null -eq $entry.Value -or $entry.Value -isnot [System.IConvertible]) {
                    Write-Warning "Invoke-OSDCloudWinPE: Skipping unsupported value for environment variable '$($entry.Name)' from '$SourceName'. Expected a string, number, or boolean."
                    continue
                }

                try {
                    $environmentValue = [System.Convert]::ToString($entry.Value, [System.Globalization.CultureInfo]::InvariantCulture)
                    [System.Environment]::SetEnvironmentVariable($entry.Name, $environmentValue, [System.EnvironmentVariableTarget]::Process)
                    Write-Verbose "[Invoke-OSDCloudWinPE] Set process environment variable '$($entry.Name)' from '$SourceName'."
                }
                catch {
                    Write-Warning "Invoke-OSDCloudWinPE: Failed to set environment variable '$($entry.Name)' from '$SourceName': $($_.Exception.Message)"
                }
            }
        }

        function Add-WinpeStartupDefaults {
            [CmdletBinding()]
            param (
                [Parameter(Mandatory = $true)]
                $InputObject,

                [Parameter(Mandatory = $true)]
                [string]$SourceName,

                [Parameter(Mandatory = $true)]
                [ValidateSet('Prefixed', 'Splat', 'Any')]
                [string]$KeyFormat
            )

            $entries = @()

            if ($InputObject -is [System.Collections.IDictionary]) {
                foreach ($entry in $InputObject.GetEnumerator()) {
                    $entries += [pscustomobject]@{
                        Name  = [string]$entry.Key
                        Value = $entry.Value
                    }
                }
            }
            else {
                foreach ($property in $InputObject.PSObject.Properties) {
                    $entries += [pscustomobject]@{
                        Name  = [string]$property.Name
                        Value = $property.Value
                    }
                }
            }

            foreach ($entry in $entries) {
                if ([string]::IsNullOrWhiteSpace($entry.Name)) {
                    Write-Warning "Invoke-OSDCloudWinPE: Skipping empty key from '$SourceName'."
                    continue
                }

                if ($KeyFormat -eq 'Any' -and $entry.Name -in @('env', 'encryptedEnv', 'password')) {
                    continue
                }

                if ($entry.Value -is [System.Management.Automation.PSCustomObject] -or $entry.Value -is [System.Collections.IDictionary]) {
                    Write-Warning "Invoke-OSDCloudWinPE: Skipping nested object value for '$($entry.Name)' from '$SourceName'. Profiles and defaults must be flat key-value maps."
                    continue
                }

                $parameterName = $entry.Name
                $hasPrefix = $parameterName.StartsWith($defaultsPrefix, [System.StringComparison]::OrdinalIgnoreCase)

                if ($KeyFormat -eq 'Prefixed' -and -not $hasPrefix) {
                    Write-Verbose "[Invoke-OSDCloudWinPE] Ignoring non-prefixed key '$($entry.Name)' from '$SourceName'."
                    continue
                }

                if ($KeyFormat -eq 'Splat' -and $hasPrefix) {
                    Write-Verbose "[Invoke-OSDCloudWinPE] Ignoring prefixed key '$($entry.Name)' from '$SourceName'."
                    continue
                }

                if ($hasPrefix) {
                    $parameterName = $parameterName.Substring($defaultsPrefix.Length)
                }

                if ([string]::IsNullOrWhiteSpace($parameterName)) {
                    continue
                }

                if ($knownParameters -notcontains $parameterName) {
                    Write-Verbose "[Invoke-OSDCloudWinPE] Ignoring unknown default key '$($entry.Name)' from '$SourceName'."
                    continue
                }

                $resolvedDefaults[$parameterName] = $entry.Value
            }
        }

        if (Test-Path -LiteralPath $script:OSDCloudWinPEDefaultsPath -PathType Leaf) {
            try {
                $rawDefaults = Get-Content -LiteralPath $script:OSDCloudWinPEDefaultsPath -Raw -ErrorAction Stop
                $moduleDefaults = ConvertFrom-WinpeStartupJsonContent -RawContent $rawDefaults
                Add-WinpeStartupDefaults -InputObject $moduleDefaults -SourceName $script:OSDCloudWinPEDefaultsPath -KeyFormat Prefixed
            }
            catch {
                Write-Warning "Invoke-OSDCloudWinPE: Failed to load defaults from '$script:OSDCloudWinPEDefaultsPath': $($_.Exception.Message)"
            }
        }

        $stageTimer = [System.Diagnostics.Stopwatch]::StartNew()
        Write-OSDCloudWinPEStartupStatus -Status HEADING -Stage 'WinPE' -Message 'Preparing WinPE'
        Write-OSDCloudWinPEStartupStatus -Status START -Stage 'Environment' -Message 'Setting up WinPE' -LogOnly
        Initialize-OSDCloudWinPEStartupEnvironment
        $stageTimer.Stop()
        Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Environment' -Message ('Setup finished ({0:N1}s)' -f $stageTimer.Elapsed.TotalSeconds) -LogOnly

        $stageTimer.Restart()
        Write-OSDCloudWinPEStartupStatus -Status START -Stage 'Drivers' -Message 'Loading startup drivers' -LogOnly
        Initialize-OSDCloudWinPEStartupDrivers
        $stageTimer.Stop()
        Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Drivers' -Message ('Setup finished ({0:N1}s)' -f $stageTimer.Elapsed.TotalSeconds) -LogOnly

        $stageTimer.Restart()
        Write-OSDCloudWinPEStartupStatus -Status START -Stage 'Files' -Message 'Copying startup files' -LogOnly
        Initialize-OSDCloudWinPEStartupFiles
        $stageTimer.Stop()
        Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Files' -Message ('Setup finished ({0:N1}s)' -f $stageTimer.Elapsed.TotalSeconds) -LogOnly

        $stageTimer.Restart()
        Write-OSDCloudWinPEStartupStatus -Status START -Stage 'WinPE' -Message 'Initializing devices and network' -LogOnly
        Initialize-OSDCloudWinPEStartupMain
        $stageTimer.Stop()
        Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'WinPE' -Message ('Setup finished ({0:N1}s)' -f $stageTimer.Elapsed.TotalSeconds) -LogOnly
        Start-Sleep -Seconds 3

        $stageTimer.Restart()
        try {
            Write-OSDCloudWinPEStartupStatus -Status HEADING -Stage 'Profiles' -Message 'Selecting a startup profile'
            $candidateProfiles = @(Get-OSDCloudWinPEProfileCandidates -ErrorAction Stop)
            $stageTimer.Stop()
            Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Profiles' -Message "Startup profiles found: $($candidateProfiles.Count)" `
                -Detail @(@($candidateProfiles | ForEach-Object { $_.Path }) + ('Discovery took {0:N1}s' -f $stageTimer.Elapsed.TotalSeconds)) `
                -LogOnly:($candidateProfiles.Count -lt 2)
        }
        catch {
            $stageTimer.Stop()
            Write-Warning "Invoke-OSDCloudWinPE: Profile discovery failed: $($_.Exception.Message)"
            Write-OSDCloudWinPEStartupStatus -Status FAIL -Stage 'Profiles' `
                -Message ('Startup profile discovery failed ({0:N1}s)' -f $stageTimer.Elapsed.TotalSeconds)
            $skipExecution = $true
            return
        }
        $useConsolePrompt = $false
        $wifiOffered = $false

        if ($candidateProfiles.Count -gt 0) {
            # Force array semantics so .Count and indexing behave reliably on PS 5.1 even with a single item.
            $orderedProfiles = @($candidateProfiles | Sort-Object RootIndex, OrderIndex, Profile, Path)
            $currentIndex = 1

            foreach ($menuEntry in $orderedProfiles) {
                $menuEntry.Index = $currentIndex
                $currentIndex += 1
            }

            if ($candidateProfiles.Count -eq 1) {
                $selectedProfile = $orderedProfiles[0]
                Write-Verbose "[Invoke-OSDCloudWinPE] Auto-selected only available profile '$($selectedProfile.Path)'"
            }
            $useConsolePrompt = [bool]$CLI
            $windowWifi = $null
            do {
                if (-not $selectedProfile -and -not $useConsolePrompt) {
                    try {
                        if ($null -eq $windowWifi) {
                            # The Wi-Fi page is shown only on WinRE with the wireless components and a wireless adapter
                            $windowWifiAvailable = [bool](Test-OSDCloudWinPEStartupWifiAvailable)
                            $windowWifi = @{
                                WifiAvailable    = $windowWifiAvailable
                                NetworkConnected = (-not $windowWifiAvailable) -or [bool](Test-OSDCloudWinPEStartupNetworkConnected)
                            }
                        }
                        Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'OSDCloud WinPE' -Message 'Opening the profile selector'
                        $selectedProfile = Show-OSDCloudWinPEProfileWindow -Profiles $orderedProfiles @windowWifi `
                            -StartupStopwatch $startupStopwatch -ErrorAction Stop
                        $wifiOffered = $true
                        if (-not $selectedProfile) {
                            Write-Warning 'Invoke-OSDCloudWinPE: Select a profile to continue.'
                            continue
                        }
                    }
                    catch {
                        Write-Warning "Invoke-OSDCloudWinPE: Profile selection window unavailable, using console prompt: $($_.Exception.Message)"
                        $useConsolePrompt = $true
                    }
                }
                if (-not $selectedProfile -and $useConsolePrompt) {
                    Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Profiles' `
                        -Message ('Console selector ready ({0:N1}s)' -f $startupStopwatch.Elapsed.TotalSeconds) -LogOnly
                    if (-not $wifiOffered) {
                        Invoke-OSDCloudWinPEStartupManager WiFi
                        $wifiOffered = $true
                    }
                    Write-Host ''
                    Write-Host -ForegroundColor DarkCyan 'OSDCloud WinPE profiles'
                    $orderedProfiles |
                        Select-Object Index, Profile |
                        Format-Table -AutoSize | Out-String | Write-Host

                    while (-not $selectedProfile) {
                        $selection = Read-Host 'Select a profile by number'

                        $selectedIndex = 0
                        if ([int]::TryParse($selection, [ref]$selectedIndex)) {
                            $selectedProfile = $orderedProfiles | Where-Object { $_.Index -eq $selectedIndex } | Select-Object -First 1
                        }

                        if (-not $selectedProfile) {
                            Write-Warning "Invoke-OSDCloudWinPE: Invalid selection '$selection'."
                        }
                    }
                }
                try {
                    $profileDefaults = ConvertFrom-OSDCloudWinPEProfile -Path $selectedProfile.Path
                }
                catch {
                    Write-Warning "Invoke-OSDCloudWinPE: Failed to load profile '$($selectedProfile.Path)': $($_.Exception.Message)"
                    $skipExecution = $true
                    return
                }
                if ($profileDefaults.Contains('password')) {
                    $passwordParameters = @{ Token = $profileDefaults['password']; CLI = $useConsolePrompt }
                    if ($PSBoundParameters.ContainsKey('ProfilePassword')) { $passwordParameters.Password = $ProfilePassword }
                    if (-not (Confirm-OSDCloudWinPEProfilePassword @passwordParameters)) {
                        if ($PSBoundParameters.ContainsKey('ProfilePassword')) {
                            Write-Warning 'Invoke-OSDCloudWinPE: Profile password entry cancelled. No profile commands will run.'
                            $skipExecution = $true
                            return
                        }
                        Write-Warning 'Invoke-OSDCloudWinPE: Profile unlock cancelled. Returning to profile selection.'
                        $selectedProfile = $null
                    }
                }
            } while (-not $selectedProfile)
        }

        if ($selectedProfile) {
            Write-Verbose "[Invoke-OSDCloudWinPE] Selected profile '$($selectedProfile.Path)'"
            try {
                $environmentProperty = $profileDefaults.Contains('env')
                if ($environmentProperty) { $profileEnvironment = $profileDefaults['env'] }

                Add-WinpeStartupDefaults -InputObject $profileDefaults -SourceName $selectedProfile.Path -KeyFormat Any
                Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Profiles' -Message "Startup profile selected: $($selectedProfile.Profile)" -Detail $selectedProfile.Path
                Write-Verbose "[Invoke-OSDCloudWinPE] Selected profile path '$($selectedProfile.Path)'"
            }
            catch {
                Write-Warning "Invoke-OSDCloudWinPE: Failed to load profile '$($selectedProfile.Path)': $($_.Exception.Message)"
                $skipExecution = $true
                return
            }
        }
        else {
            Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Profiles' `
                -Message 'No startup profiles found; OSDCloud deployment will start' `
                -Detail ('Startup has taken {0:N1}s' -f $startupStopwatch.Elapsed.TotalSeconds)
            $resolvedDefaults['InvokeMainCommand'] = @('Import-Module -Name OSDCloud -DisableNameChecking -ErrorAction Stop', 'Deploy-OSDCloud')
        }

        if ($selectedProfile -and $profileDefaults.Contains('encryptedEnv')) {
            $unlockParameters = @{ Environment = $profileDefaults['encryptedEnv'] }
            if ($PSBoundParameters.ContainsKey('EnvironmentPassword')) { $unlockParameters.Password = $EnvironmentPassword }
            try {
                $unlockedEnvironment = Unlock-OSDCloudWinPEEnvironment @unlockParameters
            }
            catch [System.OperationCanceledException] {
                Write-Warning 'Invoke-OSDCloudWinPE: Profile environment unlock cancelled. No profile commands will run.'
                $skipExecution = $true
                return
            }
            foreach ($name in $unlockedEnvironment.Keys) {
                $originalEncryptedEnvironment[$name] = [Environment]::GetEnvironmentVariable($name, 'Process')
            }
        }

        foreach ($parameterName in $knownParameters) {
            if ($PSBoundParameters.ContainsKey($parameterName) -and -not $globalPreBoundParameters.Contains($parameterName)) {
                Write-Verbose "[Invoke-OSDCloudWinPE] Skipping JSON default '$parameterName' because it is already bound."
                continue
            }

            if (-not $resolvedDefaults.Contains($parameterName)) {
                continue
            }

            $parameterValue = $resolvedDefaults[$parameterName]

            switch ($parameterName) {
                'SkipOnScreenKeyboard' {
                    $SkipOnScreenKeyboard = ConvertTo-WinpeStartupBoolean -Value $parameterValue
                }
                'ShowPnpDevices' {
                    $ShowPnpDevices = ConvertTo-WinpeStartupBoolean -Value $parameterValue
                }
                'ShowPnpErrors' {
                    $ShowPnpErrors = ConvertTo-WinpeStartupBoolean -Value $parameterValue
                }

                'SkipIPConfig' {
                    $SkipIPConfig = ConvertTo-WinpeStartupBoolean -Value $parameterValue
                }
                'SkipUpdateOSDCloud' {
                    $SkipUpdateOSDCloud = ConvertTo-WinpeStartupBoolean -Value $parameterValue
                }
                'InstallModule' {
                    $InstallModule = ConvertTo-WinpeStartupStringArray -Value $parameterValue
                }
                'UpdateModule' {
                    $UpdateModule = ConvertTo-WinpeStartupStringArray -Value $parameterValue
                }
                'InvokeStartupCommand' {
                    $InvokeStartupCommand = ConvertTo-WinpeStartupStringArray -Value $parameterValue
                }
                'InvokeMainCommand' {
                    $InvokeMainCommand = ConvertTo-WinpeStartupStringArray -Value $parameterValue
                }
                'InvokeShutdownCommand' {
                    $InvokeShutdownCommand = ConvertTo-WinpeStartupStringArray -Value $parameterValue
                }
                'InvokeStartupCommandNoExit' {
                    $InvokeStartupCommandNoExit = ConvertTo-WinpeStartupBoolean -Value $parameterValue
                }
                'InvokeMainCommandNoExit' {
                    $InvokeMainCommandNoExit = ConvertTo-WinpeStartupBoolean -Value $parameterValue
                }
                'InvokeShutdownCommandNoExit' {
                    $InvokeShutdownCommandNoExit = ConvertTo-WinpeStartupBoolean -Value $parameterValue
                }
                'InvokeStartupCommandEA' {
                    if ($parameterValue -notin @('Continue', 'Stop')) {
                        Write-Warning "Invoke-OSDCloudWinPE: Invalid value '$parameterValue' for 'InvokeStartupCommandEA' from JSON. Expected 'Continue' or 'Stop'. Skipping."
                    }
                    else {
                        $InvokeStartupCommandEA = [string]$parameterValue
                    }
                }
                'InvokeMainCommandEA' {
                    if ($parameterValue -notin @('Continue', 'Stop')) {
                        Write-Warning "Invoke-OSDCloudWinPE: Invalid value '$parameterValue' for 'InvokeMainCommandEA' from JSON. Expected 'Continue' or 'Stop'. Skipping."
                    }
                    else {
                        $InvokeMainCommandEA = [string]$parameterValue
                    }
                }
                'InvokeShutdownCommandEA' {
                    if ($parameterValue -notin @('Continue', 'Stop')) {
                        Write-Warning "Invoke-OSDCloudWinPE: Invalid value '$parameterValue' for 'InvokeShutdownCommandEA' from JSON. Expected 'Continue' or 'Stop'. Skipping."
                    }
                    else {
                        $InvokeShutdownCommandEA = [string]$parameterValue
                    }
                }
            }

            Write-Verbose "[Invoke-OSDCloudWinPE] Applied default '$parameterName' from JSON configuration."
        }

        if ($selectedProfile -and $environmentProperty) {
            Set-WinpeStartupProfileEnvironment -InputObject $profileEnvironment -SourceName $selectedProfile.Path
        }

        if ($selectedProfile -and $selectedProfile.AssetPath) {
            Import-OSDCloudWinPEStartupAssets -Path $selectedProfile.AssetPath -SystemDrive $startupSystemDrive
        }

        if ($unlockedEnvironment) {
            foreach ($name in $unlockedEnvironment.Keys) {
                [Environment]::SetEnvironmentVariable($name, $unlockedEnvironment[$name], 'Process')
            }
            $unlockedEnvironment.Clear()
        }

        Write-Verbose '[Invoke-OSDCloudWinPE] Starting full WinpeStartup sequence'
        Write-OSDCloudWinPEStartupStatus -Status HEADING -Stage 'Startup' -Message 'Checking input, network and modules'
        # On Screen Keyboard if one is not detected
        if (-not $SkipOnScreenKeyboard) {
            Invoke-OSDCloudWinPEStartupManager OSK
        }

        if ($ShowPnpDevices) {
            Invoke-OSDCloudWinPEStartupManager DeviceHardware
        }

        if ($ShowPnpErrors) {
            Invoke-OSDCloudWinPEStartupManager DeviceErrors
        }

        # Without the OSDCloud WinPE window (no or one profile), offer the console Wi-Fi selector when offline
        if (-not $wifiOffered) {
            Invoke-OSDCloudWinPEStartupManager WiFi
        }

        if (-not $SkipIPConfig) {
            Invoke-OSDCloudWinPEStartupManager IPConfig
        }

        # Update wins over install for a module in both lists; OSDCloud is updated once.
        $updateModuleNames = [System.Collections.Generic.List[string]]::new()
        $seenModuleNames = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($module in @($UpdateModule)) {
            if (-not [string]::IsNullOrWhiteSpace($module) -and $seenModuleNames.Add($module)) { $updateModuleNames.Add($module) }
        }
        if (-not $SkipUpdateOSDCloud -and $seenModuleNames.Add('OSDCloud')) { $updateModuleNames.Add('OSDCloud') }

        foreach ($module in @($InstallModule)) {
            if (-not [string]::IsNullOrWhiteSpace($module) -and $seenModuleNames.Add($module)) {
                Invoke-OSDCloudWinPEStartupManager InstallModule -Value $module
            }
        }

        foreach ($module in $updateModuleNames) {
            Invoke-OSDCloudWinPEStartupManager UpdateModule -Value $module
        }

        $newChildCommand = ${function:New-OSDCloudWinPEChildCommand}
        $runCommandPhase = {
            param (
                [string]$StepName,
                [int]$StepNumber,
                [string[]]$Commands,
                [bool]$NoExit,
                [string]$ErrorAction,
                [scriptblock]$ChildCommandFactory
            )
            $commandList = @($Commands | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            if (-not $commandList.Count) { return }

            $statusPath = Join-Path $env:TEMP ('OSDCloudWinPE-' + [guid]::NewGuid().ToString('N') + '.status')
            $commandPayload = ConvertTo-Json -InputObject @($commandList) -Compress
            $encodedPayload = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($commandPayload))
            $escapedStatusPath = $statusPath.Replace("'", "''")
            $phaseScript = @"
`$ErrorActionPreference = 'Stop'
`$commandJson = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String('$encodedPayload'))
`$phaseCommands = [string[]](ConvertFrom-Json -InputObject `$commandJson)
`$phaseFailed = `$false
foreach (`$phaseCommand in `$phaseCommands) {
    try {
        `$commandText = [string]`$phaseCommand
        if (`$commandText -match '^https?://') {
            `$escapedUrl = `$commandText.Replace("'", "''")
            `$commandText = "Invoke-RestMethod -Uri '`$escapedUrl' | Invoke-Expression"
        }
        # A PowerShell function can leave LASTEXITCODE set by an internal native command.
        `$commandTokens = `$null
        `$commandParseErrors = `$null
        `$commandAst = [System.Management.Automation.Language.Parser]::ParseInput(
            `$commandText, [ref]`$commandTokens, [ref]`$commandParseErrors)
        `$hasNativeCommand = `$false
        foreach (`$commandNode in `$commandAst.FindAll({ param (`$node) `$node -is [System.Management.Automation.Language.CommandAst] }, `$true)) {
            `$commandName = `$commandNode.GetCommandName()
            if (`$commandName -and (Get-Command -Name `$commandName -CommandType Application -ErrorAction SilentlyContinue)) {
                `$hasNativeCommand = `$true
                break
            }
        }
        `$global:LASTEXITCODE = `$null
        Invoke-Expression -Command `$commandText -ErrorAction Stop
        if (`$hasNativeCommand -and `$null -ne `$global:LASTEXITCODE -and `$global:LASTEXITCODE -ne 0) {
            throw "Native command exited with code `$global:LASTEXITCODE."
        }
    }
    catch {
        `$phaseFailed = `$true
        Write-Error -ErrorRecord `$_ -ErrorAction Continue
        if ('$ErrorAction' -eq 'Stop') { break }
    }
}
[IO.File]::WriteAllText('$escapedStatusPath', [string][int]`$phaseFailed)
"@
            $commandFailed = $null
            try {
                $invokeCommand = & $ChildCommandFactory -Command $phaseScript -StatusPath $statusPath -NoExit:$NoExit
                $encodedCommand = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($invokeCommand))
                $psArgs = [System.Collections.Generic.List[string]]::new()
                [void]$psArgs.Add('-NoLogo')
                [void]$psArgs.Add('-NoProfile')
                [void]$psArgs.Add('-ExecutionPolicy')
                [void]$psArgs.Add('Bypass')
                if ($NoExit) { [void]$psArgs.Add('-NoExit') }
                [void]$psArgs.Add('-EncodedCommand')
                [void]$psArgs.Add($encodedCommand)
                $process = Start-Process -FilePath 'powershell.exe' -ArgumentList $psArgs -PassThru -Wait -ErrorAction Stop

                if (Test-Path -LiteralPath $statusPath -PathType Leaf) {
                    $phaseStatus = [IO.File]::ReadAllText($statusPath)
                    if ($phaseStatus -ne '0') {
                        $commandFailed = "Step ${StepNumber}: $StepName reported one or more failed commands."
                    }
                }
                elseif ($process.ExitCode -ne 0) {
                    $commandFailed = "Step ${StepNumber}: $StepName child session exited with code $($process.ExitCode)."
                }
            }
            catch {
                $commandFailed = "Step ${StepNumber}: Failed $StepName child session. $_"
            }
            finally {
                if (Test-Path -LiteralPath $statusPath -PathType Leaf) {
                    Remove-Item -LiteralPath $statusPath -Force -ErrorAction Stop
                }
            }
            return $commandFailed
        }

        $phaseLabels = @{ InvokeStartupCommand = 'Startup'; InvokeMainCommand = 'Main'; InvokeShutdownCommand = 'Shutdown' }
        $commandHeadingShown = $false
        foreach ($phase in @(
            @{ Name = 'InvokeStartupCommand'; Number = 11; Commands = $InvokeStartupCommand; NoExit = [bool]$InvokeStartupCommandNoExit; ErrorAction = $InvokeStartupCommandEA },
            @{ Name = 'InvokeMainCommand'; Number = 15; Commands = $InvokeMainCommand; NoExit = [bool]$InvokeMainCommandNoExit; ErrorAction = $InvokeMainCommandEA },
            @{ Name = 'InvokeShutdownCommand'; Number = 20; Commands = $InvokeShutdownCommand; NoExit = [bool]$InvokeShutdownCommandNoExit; ErrorAction = $InvokeShutdownCommandEA }
        )) {
            $commandList = @($phase.Commands | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
            if (-not $commandList.Count) { continue }
            if (-not $commandHeadingShown) {
                Write-OSDCloudWinPEStartupStatus -Status HEADING -Stage 'Commands' -Message 'Running commands'
                $commandHeadingShown = $true
            }
            $phaseLabel = $phaseLabels[$phase.Name]
            Write-OSDCloudWinPEStartupStatus -Status START -Stage 'Commands' -Message "$phaseLabel commands started: $($commandList.Count)"
            $commandFailed = & $runCommandPhase -StepName $phase.Name -StepNumber $phase.Number `
                -Commands $commandList -NoExit $phase.NoExit -ErrorAction $phase.ErrorAction `
                -ChildCommandFactory $newChildCommand
            if ($commandFailed) {
                if ($phase.ErrorAction -eq 'Stop') {
                    Write-OSDCloudWinPEStartupStatus -Status FAIL -Stage 'Commands' `
                        -Message "$phaseLabel commands failed" -Detail $commandFailed
                    $errorRecord = [System.Management.Automation.ErrorRecord]::new(
                        [System.Exception]::new($commandFailed),
                        "$($phase.Name)Failed",
                        [System.Management.Automation.ErrorCategory]::InvalidOperation,
                        $commandList
                    )
                    $PSCmdlet.ThrowTerminatingError($errorRecord)
                }
                # -1073741510 (0xC000013A) is the exit code of a console that was closed or stopped with Ctrl+C.
                $failureMessage = if ($commandFailed -match 'exited with code -1073741510\.') {
                    "$phaseLabel commands stopped: the window was closed or Ctrl+C was pressed"
                }
                else {
                    "$phaseLabel commands did not finish successfully; continuing"
                }
                Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Commands' -Message $failureMessage -Detail $commandFailed
            }
            else {
                Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Commands' -Message "$phaseLabel commands finished"
            }
        }
        if (-not $skipExecution) {
            Write-Verbose '[Invoke-OSDCloudWinPE] Complete'
        }
    }
    finally {
        if ($null -ne $unlockedEnvironment) { $unlockedEnvironment.Clear() }
        foreach ($name in $originalEncryptedEnvironment.Keys) {
            [Environment]::SetEnvironmentVariable($name, $originalEncryptedEnvironment[$name], 'Process')
        }
        if ($startupTranscriptStarted) {
            try {
                $null = Stop-Transcript -ErrorAction Stop
            }
            catch {
                Write-Warning "Invoke-OSDCloudWinPE: Failed to stop log '$startupLogPath': $($_.Exception.Message)"
            }
            $startupTranscriptStarted = $false
        }
    }
}
