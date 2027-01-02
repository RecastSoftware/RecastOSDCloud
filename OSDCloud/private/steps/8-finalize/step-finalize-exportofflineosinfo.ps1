function step-finalize-exportofflineosinfo {
    [CmdletBinding()]
    param ()
    #=================================================
    $Error.Clear()
    $ProgressPhase = 'Preparing offline Windows inventory reports'

    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
        $Step = $global:OSDCloudCurrentStep
        $StepLogPath = 'C:\Windows\Temp\osdcloud-logs'
        Write-OSDCloudStatus -Status INFO -Message 'Exporting Windows inventory reports' -Detail $StepLogPath

        $ProgressPhase = 'Reading the current WinPE build number'
        $CurrentOSInfo = Get-Item -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction Stop
        $CurrentOSBuild = $CurrentOSInfo.GetValue('CurrentBuild')
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Current WinPE OS build: $CurrentOSBuild"
        Write-OSDCloudStatus -Status INFO -Message "WinPE build: $CurrentOSBuild" -LogOnly

        if (-not (Test-Path -LiteralPath $StepLogPath -PathType Container -ErrorAction Stop)) {
            $ProgressPhase = 'Creating the offline report directory'
            Write-OSDCloudStatus -Status INFO -Message "Creating directory: $StepLogPath" -LogOnly
            New-Item -Path $StepLogPath -ItemType Directory -Force -ErrorAction Stop | Out-Null
        }

        $Reports = @(
            [pscustomobject]@{
                Name = 'Get-AppxProvisionedPackage'
                FileName = 'Get-AppxProvisionedPackage.txt'
                Command = { Get-AppxProvisionedPackage -Path 'C:\' -ErrorAction Stop }
                Select = { param($Report) $Report | Sort-Object DisplayName }
            }
            [pscustomobject]@{
                Name = 'Get-WindowsCapability'
                FileName = 'Get-WindowsCapability.txt'
                Command = { Get-WindowsCapability -Path 'C:\' -ErrorAction Stop }
                Select = { param($Report) $Report | Sort-Object Name | Select-Object Name, State }
            }
            [pscustomobject]@{
                Name = 'Get-WindowsEdition'
                FileName = 'Get-WindowsEdition.txt'
                Command = { Get-WindowsEdition -Path 'C:\' -ErrorAction Stop }
                Select = { param($Report) $Report | Select-Object Edition }
            }
            [pscustomobject]@{
                Name = 'Get-WindowsOptionalFeature'
                FileName = 'Get-WindowsOptionalFeature.txt'
                Command = { Get-WindowsOptionalFeature -Path 'C:\' -ErrorAction Stop }
                Select = { param($Report) $Report | Sort-Object FeatureName | Select-Object FeatureName, State }
            }
            [pscustomobject]@{
                Name = 'Get-WindowsPackage'
                FileName = 'Get-WindowsPackage.txt'
                Command = { Get-WindowsPackage -Path 'C:\' -ErrorAction Stop }
                Select = { param($Report) $Report | Sort-Object PackageName | Select-Object PackageName, PackageState, ReleaseType }
            }
        )

        $SucceededReports = 0
        foreach ($ReportDefinition in $Reports) {
            $StepLogFile = Join-Path $StepLogPath $ReportDefinition.FileName
            $ProgressPhase = "Exporting $($ReportDefinition.Name)"
            Write-OSDCloudStatus -Status INFO -Message "Exporting $($ReportDefinition.Name)" -LogOnly -Detail $StepLogFile

            try {
                $ReportData = & $ReportDefinition.Command
                if ($ReportData) {
                    $SelectedReportData = & $ReportDefinition.Select $ReportData
                    $SelectedReportData | Out-File -FilePath $StepLogFile -Force -Encoding ascii -ErrorAction Stop
                    # Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] Records: $(@($ReportData).Count)"
                }
                else {
                    'No data returned.' | Out-File -FilePath $StepLogFile -Force -Encoding ascii -ErrorAction Stop
                    Write-OSDCloudStatus -Status INFO -Message "$($ReportDefinition.Name) returned no data"
                }
                $SucceededReports++
            }
            catch {
                Write-OSDCloudStatus -Status FAIL -Message "Could not export $($ReportDefinition.Name): $($_.Exception.Message)"
            }
        }

        $reportStatus = if ($SucceededReports -eq $Reports.Count) { 'PASS' } else { 'WARN' }
        Write-OSDCloudStatus -Status $reportStatus -Message "Windows inventory reports exported: $SucceededReports of $($Reports.Count)"
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    catch {
        Write-OSDCloudStatus -Status FAIL -Message "Offline inventory export failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    #=================================================
}
