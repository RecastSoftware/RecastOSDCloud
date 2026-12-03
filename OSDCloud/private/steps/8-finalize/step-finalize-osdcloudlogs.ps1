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
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Collecting OSDCloud logs to:"
        Write-Host -ForegroundColor DarkGray "  $LogsPath"

        if (-not (Test-Path -LiteralPath $LogsPath -PathType Container -ErrorAction Stop)) {
            $ProgressPhase = 'Creating the OSDCloud log directory'
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Creating directory:"
            Write-Host -ForegroundColor DarkGray "  $LogsPath"
            New-Item -Path $LogsPath -ItemType Directory -Force -ErrorAction Stop | Out-Null
        }

        $DismLogSource = Join-Path $env:SystemRoot 'logs\dism\dism.log'
        $DismLogDestination = Join-Path $LogsPath 'dism.log'
        $ProgressPhase = 'Collecting the DISM log'
        if (Test-Path -LiteralPath $DismLogSource -PathType Leaf -ErrorAction Stop) {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Copying DISM log:"
            Write-Host -ForegroundColor DarkGray "  $DismLogSource"
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] to:"
            Write-Host -ForegroundColor DarkGray "  $DismLogDestination"
            Copy-Item -LiteralPath $DismLogSource -Destination $DismLogDestination -Force -ErrorAction Stop
        }
        else {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] DISM log not found:"
            Write-Host -ForegroundColor DarkGray "  $DismLogSource"
        }

        $ProgressPhase = 'Stopping the PowerShell transcript'
        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Stopping transcript"
        try {
            $null = Stop-Transcript -ErrorAction Stop
        }
        catch {
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] No active transcript: $($_.Exception.Message)"
        }

        if ($env:SystemDrive -eq 'X:') {
            $WinPELogsPath = 'X:\Windows\Temp\osdcloud-logs'
            $ProgressPhase = 'Copying WinPE logs to the target Windows volume'
            if (Test-Path -LiteralPath $WinPELogsPath -PathType Container -ErrorAction Stop) {
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Copying WinPE logs from:"
                Write-Host -ForegroundColor DarkGray "  $WinPELogsPath"
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] to:"
                Write-Host -ForegroundColor DarkGray "  $LogsPath"
                & robocopy.exe $WinPELogsPath $LogsPath '*.*' /e /ndl /nfl /njh /njs /r:0 /w:0
                $RobocopyExitCode = $LASTEXITCODE
                if ($RobocopyExitCode -ge 8) {
                    Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] WinPE log copy failed (robocopy exit code $RobocopyExitCode)"
                }
                else {
                    Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] WinPE logs copied"
                }
            }
            else {
                Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] WinPE logs not found:"
                Write-Host -ForegroundColor DarkGray "  $WinPELogsPath"
            }
        }
        else {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] SystemDrive is $env:SystemDrive; skipping WinPE log copy."
            Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Skipping WinPE log copy. SystemDrive is $env:SystemDrive."
        }

        Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Log collection complete"
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-Host -ForegroundColor DarkRed "[$(Get-Date -format s)] [ERROR] Log collection failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
