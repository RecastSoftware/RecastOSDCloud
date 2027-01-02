function Deploy-OSDCloud {
    <#
    .SYNOPSIS
        Starts an OSDCloud operating system deployment.

    .DESCRIPTION
        Initializes and runs an OSDCloud deployment workflow. By default, launches the
        graphical UI (UX) so the operator can configure deployment settings before
        starting. Use -CLI to skip the UI and immediately begin the workflow in the
        current console session.

        In addition to the static parameters documented here, workflow-specific runtime
        parameters are added dynamically from the selected workflow definition.

        DiskLabelOS, DiskLabelRecovery, DiskSizeSystem, DiskSizeOS, and
        DiskSizeRecovery require a valid Recast license through Test-OSDCoreLicense
        (the selected Get-OSDCoreLicense result must have IsValid equal to true).
        Otherwise, explicitly supplied customization parameters trigger
        one warning and deployment uses default partition labels and sizes.
        DiskNumber remains available without a license. Parameter-binding
        validation still applies before the license check.

        Preinstall validates disk identity, Plug and Play ancestry, native disk
        attributes, and partition information without Storage cmdlets. USB,
        offline, read-only, uncertain, and most virtual disks are not cleared.
        A Hyper-V guest disk with verified VMBUS ancestry may be eligible.
        The WinPE boot source disk is protected; the source must map to a disk
        or be identified by WinPE as optical. An existing boot partition
        on another eligible target does not prevent reimaging. Partitioning
        requires a successful clear in the same workflow and free C: and S:
        letters, plus R: when recovery is enabled. USB letters are temporarily
        removed and then restored.

        The default and recast graphical interfaces allow selection of an
        eligible target disk, initially using the disk identified during
        initialization or specified by DiskNumber. In full Windows, the picker
        uses the initialized local disks for testing; selection does not establish
        WinPE eligibility. Clearing and partitioning are restricted to WinPE,
        but other workflow steps can still run in full Windows.
        A confirmed GUI selection overrides DiskNumber
        parameters in the standard clear and partition steps. CLI workflow
        parameters retain their existing precedence. Standard disk steps with
        inline or positional arguments, or a script block, are rejected when
        using the picker. Custom disk commands must honor the selected target
        themselves.

        OSDCloud collects anonymous analytic data about the deployment environment and
        system configuration to help improve the product. No personally identifiable
        information (PII) is collected. By using OSDCloud you consent to this collection
        as described in the privacy policy:
        https://github.com/OSDeploy/OSDCloud/blob/main/PRIVACY.md

    .PARAMETER WorkflowName
        The name of the OSDCloud workflow to run. Defaults to 'default'.
        Available workflows are located in the module's workflow folder.

    .PARAMETER CLI
        Skips the graphical UX and runs the deployment workflow immediately in the
        current console session.

    .PARAMETER Incognito
        Simulates no Recast license by forcing IsRegistered to false and making
        Get-OSDCoreLicense return no license without reading saved licenses. Does not
        modify the saved license or disable analytics. Applies to CLI and GUI
        launches; the next launch without this switch reloads normal license state.

    .PARAMETER PostAction
        Specifies what to do after the workflow completes successfully. Restart and
        Shutdown are available only in WinPE. Exit closes the PowerShell session.
        Restart, Shutdown, and Exit run after a 10-second delay. Defaults to Quit,
        which returns without taking further action. In the GUI, this value is the
        initial WinPE Post Action selection; a workflow UI that offers the choice
        can change it before Start. When omitted, the recast workflow UI selects
        Restart.

    .PARAMETER Force
        Suppresses supported confirmation prompts for destructive workflow steps.

    .PARAMETER DiskNumber
        Specifies the local disk number to use for deployment. The disk number must
        exist in the local disk inventory detected by OSDCloud.

    .PARAMETER DiskLabelOS
        NTFS volume label for the Windows partition. Defaults to 'OS'.
        Must be nonblank, at most 32 characters, and contain no invalid label characters.
        Customization requires a valid Recast license; otherwise the default is used.

    .PARAMETER DiskLabelRecovery
        NTFS volume label for the recovery partition. Defaults to 'Recovery'.
        Does not enable a recovery partition when recovery is skipped.
        Customization requires a valid Recast license; otherwise the default is used.

    .PARAMETER DiskSizeSystem
        System partition size in bytes, from 100MB through 3000MB. Defaults to 500MB.
        Customization requires a valid Recast license; otherwise the default is used.

    .PARAMETER DiskSizeOS
        Fixed Windows partition size in bytes, at least 32GB. When omitted, Windows
        uses the remaining space after reserving recovery. When supplied, excess
        space remains unallocated and recovery uses DiskSizeRecovery.
        Customization requires a valid Recast license; otherwise automatic sizing is used.

    .PARAMETER DiskSizeRecovery
        Recovery partition size in bytes, from 350MB through 80000MB. Defaults to
        2000MB. Does not change the workflow's recovery skip/force rules.
        Customization requires a valid Recast license; otherwise the default is used.

    .PARAMETER KeyboardLayout
        Overrides the detected keyboard layout value used to infer OSLanguageCode
        when OSLanguageCode is not explicitly provided. Automatic inference requires
        a valid Recast license through Test-OSDCoreLicense; otherwise en-US is used
        without a warning. Explicit OSLanguageCode selection does not require a license.

    .PARAMETER ProcessorArchitecture
        Mock/testing processor architecture override used to validate ARM64 workflow
        behavior on AMD64 devices. When supplied, overrides
        OSDCoreDevice.ProcessorArchitecture before deployment OSArchitecture is
        derived.

    .PARAMETER SkipWorkflowVerification
        Skips the custom-workflow warning prompt and continues immediately.

    .EXAMPLE
        Deploy-OSDCloud

        Launches the OSDCloud graphical UX for the default workflow. The deployment
        starts only after the operator clicks Start in the UI.

    .EXAMPLE
        Deploy-OSDCloud -CLI

        Runs the default OSDCloud workflow immediately without the graphical UX.

    .EXAMPLE
        Deploy-OSDCloud -CLI -Incognito

        Runs the default workflow with no license available, exercising
        unregistered behavior without changing the saved license.

    .EXAMPLE
        Deploy-OSDCloud -CLI -PostAction Restart

        Runs the default workflow and restarts WinPE 10 seconds after it completes.

    .EXAMPLE
        Deploy-OSDCloud -WorkflowName 'latest'

        Launches the graphical UX for the 'latest' workflow.

    .EXAMPLE
        Deploy-OSDCloud -CLI -OperatingSystem 'Windows 11 24H2' -OSEdition 'Enterprise'

        Runs in CLI mode using dynamic runtime overrides from the selected workflow.

    .EXAMPLE
        Deploy-OSDCloud -CLI -DiskNumber 1

        Runs the default OSDCloud workflow immediately and deploys to local disk 1.

    .EXAMPLE
        Deploy-OSDCloud -CLI -DiskLabelOS 'Windows' -DiskLabelRecovery 'WinRE' -DiskSizeSystem 1GB -DiskSizeOS 100GB -DiskSizeRecovery 2GB

        With a valid Recast license, customizes the partition labels and sizes,
        leaving excess space unallocated. Unlicensed devices warn and use defaults.
        Size expressions use PowerShell binary units. The same parameters work
        without -CLI; no new graphical controls are added.

    .EXAMPLE
        Deploy-OSDCloud -WorkflowName 'latest' -SkipWorkflowVerification

        Runs with a non-default workflow without showing the verification prompt.

    .OUTPUTS
        System.Void

    .NOTES
        This command writes deployment status to the host and starts workflow tasks.
        In GUI mode, workflow execution starts only after the operator clicks Start.
        Runtime parameters are provided by Get-OSDCloudWorkflowRuntimeParameter.
        Creates global OSDCloudResults with reduced metadata, lifecycle status, and
        whole-second workflow totalDurationRAW (excluding UI selection and PostAction).
        stepOSCopy/Download/Expand and stepDriverPackCopy/Download/Expand
        measure individual operations. stepClearDisk measures confirmation wait
        only; totalDuration subtracts that wait from totalDurationRAW. sizeOS and
        sizeDriverPack measure acquired content. totalSizeDownloadMB, totalSizeCacheMB,
        and totalSizeCopyMB separately sum local downloads, USB-cache downloads, and
        copied/reused original bytes before rounding (1MB = 1,048,576 bytes). IsComplete
        marks workflow return, not proof that every step succeeded. Results are saved
        as OSDCloudResults.clixml in current TEMP and, when available, the deployed
        Windows Temp before PostAction. Started runs also send a terminal
        OSDCloudResults analytics event; the existing start event is unchanged.
        stepOSCache and stepDriverPackCache measure downloads to USB instead of
        the Download phases. rateOSDownload/Cache/Copy/Expand and matching DriverPack
        rates divide reported MB by step seconds, rounded to whole MB/s; unavailable
        rates are null. timeDownload, timeCache, timeCopy, and timeExpand combine
        matching OS and driver-pack steps. timeCloud combines download and cache
        time, while timeOther is totalDurationRAW minus every step* value.
        ContentInternet is totalSizeCacheMB plus totalSizeDownloadMB. ContentLocal
        counts only copied/reused content not downloaded during this deployment,
        excluding downloads to USB cache and direct downloads even if later copied.
        It sums eligible original bytes before rounding once. Both are whole MB
        and remain null until content is acquired.
        totalSizeMB is sizeOS plus sizeDriverPack, counting each acquired content
        item once using its rounded MB size, not summing transfer traffic. OS size
        is the acquired image file size, not the expanded Windows footprint.
        Content downloaded and then copied contributes to ContentInternet, not
        ContentLocal, and only once to totalSizeMB. totalMBps divides totalSizeMB
        by totalDuration and is null when totalDuration is unavailable or zero.
        OSFileName and DriverPackFileName identify the selected content files.
        For ModelDrivers, DriverPackFileName is null and sizeDriverPack measures
        all files in the local staging folder after copying from USB cache.
        The final console summary shows deployment identity, module/workflow/launch
        metadata, device manufacturer/model/product, completion status, UTC start/end
        times, totalDuration, ContentSource, ContentInternet, and ContentLocal in that
        order. Saved results and analytics retain the full reporting properties.
        Network is Wired or Wireless, or null if unavailable or ambiguous.
        ContentSource is Cloud for newly downloaded content (including USB downloads),
        Cache for pre-existing content, or Mixed for both OS/driver origins. It uses
        only obtained content and is null when origin is unknown or no content exists.

    .LINK
        https://github.com/OSDeploy/OSDCloud/blob/main/PRIVACY.md
    #>
    [CmdletBinding()]
    param (
        [Parameter(
            Position = 0,
            ValueFromPipelineByPropertyName = $true)]
        [Alias('Name')]
        [System.String]
        $WorkflowName = 'default',

        [System.Management.Automation.SwitchParameter]
        $CLI,

        [Parameter(Mandatory = $false, HelpMessage = 'Forces unregistered license state for testing.')]
        [System.Management.Automation.SwitchParameter]
        $Incognito,

        [Parameter(Mandatory = $false, HelpMessage = 'Action to take after the workflow completes successfully.')]
        [ValidateSet('Restart', 'Shutdown', 'Quit', 'Exit')]
        [System.String]
        $PostAction = 'Quit',

        [Parameter(Mandatory = $false, HelpMessage = 'Optional local disk number to use as the deployment target.')]
        [System.UInt32]
        $DiskNumber,

        [ValidateLength(1, 32)]
        [ValidatePattern('^(?!\s*$)[^\x00-\x1f\\/:*?"<>|+,;=\[\]]+$')]
        [System.String]
        $DiskLabelOS = 'OS',

        [ValidateLength(1, 32)]
        [ValidatePattern('^(?!\s*$)[^\x00-\x1f\\/:*?"<>|+,;=\[\]]+$')]
        [System.String]
        $DiskLabelRecovery = 'Recovery',

        [ValidateRange(100MB, 3000MB)]
        [System.UInt64]
        $DiskSizeSystem = 500MB,

        [ValidateRange(32GB, [System.UInt64]::MaxValue)]
        [System.UInt64]
        $DiskSizeOS,

        [ValidateRange(350MB, 80000MB)]
        [System.UInt64]
        $DiskSizeRecovery = 2000MB,

        [Parameter(Mandatory = $false)]
        [System.Management.Automation.SwitchParameter]
        $Force,

        [Parameter(Mandatory = $false, HelpMessage = 'Skips the custom workflow verification prompt.')]
        [System.Management.Automation.SwitchParameter]
        $SkipWorkflowVerification,

        [Parameter(Mandatory = $false, HelpMessage = 'Optional manufacturer override used for driver pack selection.')]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $OSDManufacturer,

        [Parameter(Mandatory = $false, HelpMessage = 'Optional model override used for driver pack selection.')]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $OSDModel,

        [Parameter(Mandatory = $false, HelpMessage = 'Optional product/system ID override used for driver pack selection.')]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $OSDProduct,

        [Parameter(Mandatory = $false, HelpMessage = 'Mock/testing processor architecture override used for deployment selection.')]
        [ValidateNotNullOrEmpty()]
        [ValidateSet('amd64', 'arm64')]
        [System.String]
        $ProcessorArchitecture,

        [Parameter(Mandatory = $false, HelpMessage = 'Optional keyboard layout value used to infer OSLanguageCode.')]
        [ValidateNotNullOrEmpty()]
        [System.String]
        $KeyboardLayout
    )

    dynamicparam {
        $moduleBase = $($MyInvocation.MyCommand.Module.ModuleBase)
        $resolvedWorkflowName = if ($PSBoundParameters.ContainsKey('WorkflowName')) { [System.String]$PSBoundParameters['WorkflowName'] } else { 'default' }
        $workflowRuntimeParameter = @{
            ModuleBase    = $moduleBase
            WorkflowName  = $resolvedWorkflowName
        }
        if ($PSBoundParameters.ContainsKey('ProcessorArchitecture')) {
            $workflowRuntimeParameter['ProcessorArchitecture'] = [System.String]$PSBoundParameters['ProcessorArchitecture']
        }
        return Get-OSDCloudWorkflowRuntimeParameter @workflowRuntimeParameter
    }

    end {
        $Error.Clear()
        $launchMethod = if ($CLI.IsPresent) { 'CLI' } else { 'GUI' }
        Initialize-OSDCloudResults -ModuleVersion ([string]$MyInvocation.MyCommand.Module.Version) `
            -WorkflowName $WorkflowName -LaunchMethod $launchMethod
        $resultsTimer = $null
        $workflowCompleted = $false
        $workflowStarted = $false
        try {
            #=================================================
            # Set the osdcloud-logs Path. Write-OSDCloudStatus logs only when this folder exists.
            $script:OSDCloudStatusLogPath = $null
            $LogsPath = "$env:TEMP\osdcloud-logs"
            if (-not (Test-Path -Path $LogsPath)) {
                New-Item -Path $LogsPath -ItemType Directory -Force | Out-Null
            }
            #=================================================
            $ModuleVersion = $($MyInvocation.MyCommand.Module.Version)
            Write-OSDCloudStatus -Status HEADING -Message "Starting $($MyInvocation.MyCommand.ModuleName) $ModuleVersion"
            <#
        Write-Host -ForegroundColor DarkCyan 'OSDCloud collects analytic data during the deployment process to help improve the product and user experience.'
        Write-Host -ForegroundColor DarkCyan 'No personally identifiable information (PII) is collected, and all data is anonymized to protect user privacy.'
        Write-Host -ForegroundColor DarkCyan 'Collected data includes information about the deployment environment and system configuration.'
        Write-Host -ForegroundColor DarkCyan 'By using OSDCloud, you consent to the collection of analytic data as outlined in the privacy policy:'
        Write-Host -ForegroundColor DarkGray 'https://github.com/OSDeploy/OSDCloud/blob/main/PRIVACY.md'
        Write-Host
        #>
            #=================================================
            # Workflow Verification and Warning
            if ($WorkflowName -ne 'default' -and -not $SkipWorkflowVerification.IsPresent) {
                Write-OSDCloudStatus -Status WARN -Message "Custom workflow: $WorkflowName"
                Write-OSDCloudStatus -Status WARN -Message 'Custom workflows are not recommended and may cause errors'
                Write-OSDCloudStatus -Status WARN -Message 'Contact OSDCloud support for assistance with custom workflows'
                Write-OSDCloudStatus -Status INFO -Message 'Press any key to continue'
                if ($Host -and $Host.UI -and $Host.UI.RawUI) {
                    $null = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown')
                }
                else {
                    Write-OSDCloudStatus -Status WARN -Message 'This console cannot read a key press; continuing without confirmation'
                }
            }
            elseif ($WorkflowName -ne 'default' -and $SkipWorkflowVerification.IsPresent) {
                Write-OSDCloudStatus -Status WARN -Message "Custom workflow: $WorkflowName"
                Write-OSDCloudStatus -Status INFO -Message 'Continuing without confirmation (-SkipWorkflowVerification)'
            }
            else {
                Write-OSDCloudStatus -Status INFO -Message 'Workflow: default'
            }
            #=================================================
            # Populate variables from environment and profile settings, and apply any parameter overrides.
            $envParameters = @{}
            if (Get-Command -Name 'ConvertTo-OSDCloudEnvParameter' -ErrorAction Ignore) {
                $envParameters = ConvertTo-OSDCloudEnvParameter -BoundParameters $PSBoundParameters
            }
            #=================================================
            # Initialize OSD
            Initialize-OSDCoreLicense
            $global:OSDCoreLicense | Add-Member -NotePropertyName IsIncognito -NotePropertyValue $Incognito.IsPresent -Force
            if ($Incognito.IsPresent) {
                $global:OSDCoreLicense.IsRegistered = $false
                Write-OSDCloudStatus -Status WARN -Message 'Incognito: running unregistered, without a Recast license'
            }
            Write-OSDCloudStatus -Status HEADING -Message 'Checking this device'
            Initialize-OSDCoreDevice
            # Device initialization can refresh license state when license details are missing.
            if ($Incognito.IsPresent) {
                $global:OSDCoreLicense.IsRegistered = $false
                $global:OSDCoreLicense | Add-Member -NotePropertyName IsIncognito -NotePropertyValue $true -Force
            }
            #=================================================
            # OSDCoreDevice Manufacturer, Model, Product overrides
            if ($OSDManufacturer -and -not [string]::IsNullOrWhiteSpace($OSDManufacturer)) {
                $global:OSDCoreDevice.OSDManufacturer = $OSDManufacturer
            }
            if ($OSDModel -and -not [string]::IsNullOrWhiteSpace($OSDModel)) {
                $global:OSDCoreDevice.OSDModel = $OSDModel
            }
            if ($OSDProduct -and -not [string]::IsNullOrWhiteSpace($OSDProduct)) {
                $global:OSDCoreDevice.OSDProduct = $OSDProduct
            }
            if ($ProcessorArchitecture -and -not [string]::IsNullOrWhiteSpace($ProcessorArchitecture)) {
                $global:OSDCoreDevice.ProcessorArchitecture = $ProcessorArchitecture
            }
            #=================================================
            # Export OSDCoreDevice to XML and JSON for use in other scripts or workflows
            $OSDCoreDeviceClixmlPath = Join-Path -Path $LogsPath -ChildPath 'OSDCoreDevice.xml'
            if (Test-Path -LiteralPath $OSDCoreDeviceClixmlPath) {
                Remove-Item -LiteralPath $OSDCoreDeviceClixmlPath -Force -ErrorAction SilentlyContinue
            }
            $global:OSDCoreDevice | Export-Clixml -Path $OSDCoreDeviceClixmlPath -Force

            $OSDCoreDeviceJsonPath = Join-Path -Path $LogsPath -ChildPath 'OSDCoreDevice.json'
            if (Test-Path -LiteralPath $OSDCoreDeviceJsonPath) {
                Remove-Item -LiteralPath $OSDCoreDeviceJsonPath -Force -ErrorAction SilentlyContinue
            }
            $global:OSDCoreDevice | ConvertTo-Json -Depth 10 | Out-File $OSDCoreDeviceJsonPath -Force -Encoding utf8
            #=================================================
            # Automatically determine default OSLanguageCode from the detected keyboard layout if not explicitly provided.
            $resolvedOSLanguageCode = if ($PSBoundParameters.ContainsKey('OSLanguageCode')) {
                [System.String]$PSBoundParameters['OSLanguageCode']
            }
            else {
                $null
            }

            if (-not $PSBoundParameters.ContainsKey('OSLanguageCode')) {
                $canInferOSLanguage = Test-OSDCoreLicense
                $languageKeyboardLayout = if ($PSBoundParameters.ContainsKey('KeyboardLayout')) { $KeyboardLayout } else { $global:OSDCoreDevice.KeyboardLayout }

                if ($canInferOSLanguage -and $languageKeyboardLayout -and -not [string]::IsNullOrWhiteSpace($languageKeyboardLayout)) {
                    $resolvedOSLanguageCode = Convert-KeyboardLayoutToLanguageCode -KeyboardLayout $languageKeyboardLayout -FallbackLanguageCode 'en-US'
                    Write-OSDCloudStatus -Status PASS -Message "Recast: Windows language set to $resolvedOSLanguageCode from keyboard layout $languageKeyboardLayout"
                }
                else {
                    $resolvedOSLanguageCode = 'en-US'
                    if (-not $canInferOSLanguage) {
                        Write-Verbose "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Skipping OSLanguageCode keyboard conversion because no valid Recast license is available."
                    }
                }
            }
            #=================================================
            # Start Initialization of OSDCloud Deployment
            $initializeOSDCloudDeployParameters = @{
                EnvParameters         = $envParameters
                OSLanguageCode        = $resolvedOSLanguageCode
                OSDManufacturer       = $global:OSDCoreDevice.OSDManufacturer
                OSDModel              = $global:OSDCoreDevice.OSDModel
                OSDProduct            = $global:OSDCoreDevice.OSDProduct
                ProcessorArchitecture = $global:OSDCoreDevice.ProcessorArchitecture
                WorkflowName          = $WorkflowName
            }
            $initializeOSDCloudDeployCommand = Get-Command -Name 'Initialize-DeployOSDCloud' -ErrorAction Ignore
            if ($initializeOSDCloudDeployCommand) {
                $excludedCommonParameterNames = @(
                    'Verbose',
                    'Debug',
                    'ErrorAction',
                    'WarningAction',
                    'InformationAction',
                    'ErrorVariable',
                    'WarningVariable',
                    'InformationVariable',
                    'OutVariable',
                    'OutBuffer',
                    'PipelineVariable',
                    'WhatIf',
                    'Confirm'
                )

                $initializeEligibleParameterNames = @(
                    $initializeOSDCloudDeployCommand.Parameters.Keys |
                        Where-Object {
                            (-not $initializeOSDCloudDeployParameters.ContainsKey($_)) -and
                            ($_ -notin $excludedCommonParameterNames)
                        }
                )

                foreach ($parameterName in $initializeEligibleParameterNames) {
                    if (-not $PSBoundParameters.ContainsKey($parameterName)) {
                        continue
                    }
                    $parameterValue = $PSBoundParameters[$parameterName]
                    if ($null -eq $parameterValue) {
                        continue
                    }
                    if ($parameterValue -is [System.String] -and [string]::IsNullOrWhiteSpace($parameterValue)) {
                        continue
                    }

                    $initializeOSDCloudDeployParameters[$parameterName] = $parameterValue
                }
            }
            if (-not $CLI.IsPresent -and (Test-OSDCloudTargetDiskPickerWorkflow -WorkflowName $WorkflowName `
                    -WorkflowsRootPath (Join-Path $PSScriptRoot '..\..\workflow'))) {
                $initializeOSDCloudDeployParameters.DeferDiskSelection = $true
            }
            Initialize-DeployOSDCloud @initializeOSDCloudDeployParameters
            #=================================================
            # Start Deployment Workflow
            if ($CLI.IsPresent) {
                $global:OSDCloudDeploy.TimeStart = Get-Date
                Write-OSDCloudStatus -Status HEADING -Message "Starting the OSDCloud workflow: $WorkflowName" -Detail ($global:OSDCloudDeploy | Out-String)
            }
            else {
                # Prevents the workflow from starting unless the Start button is clicked in the GUI
                $global:OSDCloudDeploy.TimeStart = $null
                if ($global:OSDCloudDeploy.PSObject.Properties.Name -contains 'PostAction') {
                    $global:OSDCloudDeploy.PostAction = $PostAction
                }
                # Workflow UIs may choose their own default when -PostAction was not passed.
                $global:OSDCloudDeploy | Add-Member -NotePropertyName PostActionSpecified -NotePropertyValue $PSBoundParameters.ContainsKey('PostAction') -Force

                Invoke-OSDCloudWorkflowUI -WorkflowName $WorkflowName

                if ($null -ne $global:OSDCloudDeploy.TimeStart) {
                    if ($global:OSDCloudDeploy.PostAction -in 'Quit', 'Restart', 'Shutdown', 'Exit') {
                        $PostAction = [string]$global:OSDCloudDeploy.PostAction
                    }
                    Write-OSDCloudStatus -Status HEADING -Message "Starting the OSDCloud workflow: $WorkflowName"
                }
                else {
                    Write-OSDCloudStatus -Status WARN -Message "The OSDCloud workflow was not started: $WorkflowName"
                    $global:OSDCloudResults.Status = 'Cancelled'
                }
            }

            if ($CLI.IsPresent -or $null -ne $global:OSDCloudDeploy.TimeStart) {
                # A failure before the workflow creates its snapshot must not reuse an old target.
                $global:OSDCloudWorkflowInvoke = $null
                Update-OSDCloudResults
                $global:OSDCloudResults.Status = 'Running'
                $global:OSDCloudResults.StartTimeUtc = [datetime]::UtcNow
                Export-OSDCloudResults
                $workflowStarted = $true
                $global:OSDCloudResults.StartTimeUtc = [datetime]::UtcNow
                $resultsTimer = [System.Diagnostics.Stopwatch]::StartNew()
                try {
                    try {
                        Invoke-OSDCloudWorkflowTask
                    }
                    finally {
                        $resultsTimer.Stop()
                        $global:OSDCloudResults.EndTimeUtc = [datetime]::UtcNow
                        $global:OSDCloudResults.totalDurationRAW = [long][math]::Round($resultsTimer.Elapsed.TotalSeconds, 0, [MidpointRounding]::AwayFromZero)
                    }
                    $workflowCompleted = $true
                }
                catch {
                    $global:OSDCloudResults.Status = 'Failed'
                    Write-OSDCloudStatus -Status FAIL -Message "The OSDCloud workflow '$WorkflowName' failed: $_" -LogOnly
                    if ($CLI.IsPresent) {
                        throw
                    }
                    # The warning stream is how callers detect a failure here.
                    Write-Warning "The OSDCloud workflow '$WorkflowName' failed: $_"
                }
            }
        }
        catch {
            $global:OSDCloudResults.Status = 'Failed'
            throw
        }
        finally {
            if ($workflowCompleted) {
                $global:OSDCloudResults.Status = 'Completed'
                $global:OSDCloudResults.IsComplete = $true
            }
            if ($workflowStarted) {
                Update-OSDCloudResults
            }
            Export-OSDCloudResults -IncludeTarget:$workflowStarted
            if ($workflowStarted) {
                Send-OSDCloudResults
            }
        }

        if ($workflowCompleted) {
            Write-OSDCloudStatus -Status HEADING -Message 'Deployment results'
            $global:OSDCloudResults | Select-Object -Property @(
                'DeploymentId'
                'Status'
                'IsComplete'
                'StartTimeUtc'
                'EndTimeUtc'
                'totalDuration'
                'ContentSource'
                'ContentInternet'
                'ContentLocal'
                'ModuleVersion'
                'WorkflowName'
                'WorkflowTaskName'
                'LaunchMethod'
                'DeploymentPhase'
                'OSDManufacturer'
                'OSDModel'
                'OSDProduct'
            ) | Format-List -Property * | Out-Host

            if ($PostAction -eq 'Restart' -or $PostAction -eq 'Shutdown') {
                if ($env:SystemDrive -ne 'X:') {
                    Write-OSDCloudStatus -Status WARN -Message "PostAction '$PostAction' was skipped: it is only available in WinPE"
                }
                else {
                    $wpeutilCommand = if ($PostAction -eq 'Restart') { 'reboot' } else { 'shutdown' }
                    Write-OSDCloudStatus -Status INFO -Message "PostAction '$PostAction' will run in 10 seconds"
                    Start-Sleep -Seconds 10
                    & wpeutil.exe $wpeutilCommand
                    $wpeutilExitCode = $LASTEXITCODE
                    if ($wpeutilExitCode -ne 0) {
                        Write-Error "wpeutil.exe $wpeutilCommand failed with exit code $wpeutilExitCode."
                    }
                }
            }
            elseif ($PostAction -eq 'Exit') {
                Write-OSDCloudStatus -Status INFO -Message 'Exiting PowerShell in 10 seconds'
                Start-Sleep -Seconds 10
                exit
            }
        }
    }
}
