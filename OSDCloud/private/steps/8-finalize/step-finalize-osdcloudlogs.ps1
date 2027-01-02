function step-finalize-osdcloudlogs {
    [CmdletBinding()]
    param ()
    #=================================================
    $Error.Clear()
    $ProgressPhase = 'Preparing the OSDCloud log directory'

    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
        $Step = $global:OSDCloudCurrentStep
        $LogsPath = 'C:\Windows\Temp\osdcloud-logs'
        Write-OSDCloudStatus -Status INFO -Message 'Collecting the OSDCloud logs' -Detail $LogsPath

        if (-not (Test-Path -LiteralPath $LogsPath -PathType Container -ErrorAction Stop)) {
            $ProgressPhase = 'Creating the OSDCloud log directory'
            Write-OSDCloudStatus -Status INFO -Message "Creating directory: $LogsPath" -LogOnly
            New-Item -Path $LogsPath -ItemType Directory -Force -ErrorAction Stop | Out-Null
        }

        $DismLogSource = Join-Path $env:SystemRoot 'logs\dism\dism.log'
        $DismLogDestination = Join-Path $LogsPath 'dism.log'
        $ProgressPhase = 'Collecting the DISM log'
        if (Test-Path -LiteralPath $DismLogSource -PathType Leaf -ErrorAction Stop) {
            Write-OSDCloudStatus -Status INFO -Message 'Copying DISM log' -LogOnly -Detail $DismLogSource, "to $DismLogDestination"
            Copy-Item -LiteralPath $DismLogSource -Destination $DismLogDestination -Force -ErrorAction Stop
        }
        else {
            Write-OSDCloudStatus -Status INFO -Message 'DISM log not found' -LogOnly -Detail $DismLogSource
        }

        $ProgressPhase = 'Stopping the PowerShell transcript'
        Write-OSDCloudStatus -Status INFO -Message 'Stopping transcript' -LogOnly
        try {
            $null = Stop-Transcript -ErrorAction Stop
        }
        catch {
            Write-OSDCloudStatus -Status INFO -Message "No active transcript: $($_.Exception.Message)" -LogOnly
        }

        if ($env:SystemDrive -eq 'X:') {
            $WinPELogsPath = 'X:\Windows\Temp\osdcloud-logs'
            $ProgressPhase = 'Copying WinPE logs to the target Windows volume'
            if (Test-Path -LiteralPath $WinPELogsPath -PathType Container -ErrorAction Stop) {
                Write-OSDCloudStatus -Status INFO -Message 'Copying the WinPE logs' -LogOnly -Detail $WinPELogsPath, "to $LogsPath"
                $RobocopyOutput = & robocopy.exe $WinPELogsPath $LogsPath '*.*' /e /ndl /nfl /njh /njs /r:0 /w:0
                $RobocopyExitCode = $LASTEXITCODE
                if ($RobocopyExitCode -ge 8) {
                    Write-OSDCloudStatus -Status FAIL -Message "WinPE logs could not be copied (robocopy exit code $RobocopyExitCode)" -Detail ($RobocopyOutput | Out-String)
                }
                else {
                    $script:OSDCloudStatusLogPath = $LogsPath
                    Write-OSDCloudStatus -Status PASS -Message 'WinPE logs copied to C:\Windows\Temp\osdcloud-logs'
                }
            }
            else {
                Write-OSDCloudStatus -Status WARN -Message 'WinPE logs were not found' -Detail $WinPELogsPath
            }
        }
        else {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] SystemDrive is $env:SystemDrive; skipping WinPE log copy."
            Write-OSDCloudStatus -Status INFO -Message 'WinPE logs are only copied in WinPE'
        }

        Write-OSDCloudStatus -Status INFO -Message 'Log collection finished' -LogOnly
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-OSDCloudStatus -Status FAIL -Message "Log collection failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
