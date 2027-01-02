function step-update-setupdisplayedeula {
    [CmdletBinding()]
    param ()
    #=================================================
    $Error.Clear()
    $ProgressPhase = 'Preparing to update the offline SetupDisplayedEula value'
    $HiveLoaded = $false

    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
        $Step = $global:OSDCloudCurrentStep
        $SoftwareHivePath = 'C:\Windows\System32\Config\SOFTWARE'
        $HiveMount = 'HKLM\TempSOFTWARE'
        $OobeKey = 'HKLM\TempSOFTWARE\Microsoft\Windows\CurrentVersion\Setup\OOBE'

        Write-OSDCloudStatus -Status INFO -Message 'Setting OOBE SetupDisplayedEula' -LogOnly
        Write-OSDCloudStatus -Status INFO -Message "Loading offline SOFTWARE hive: $SoftwareHivePath" -LogOnly

        $ProgressPhase = 'Loading the offline SOFTWARE registry hive'
        & reg.exe load $HiveMount $SoftwareHivePath | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "reg.exe load returned exit code $LASTEXITCODE."
        }
        $HiveLoaded = $true

        $ProgressPhase = 'Setting SetupDisplayedEula in the offline registry'
        Write-OSDCloudStatus -Status INFO -Message "Setting SetupDisplayedEula to 1: $OobeKey" -LogOnly
        & reg.exe add $OobeKey /v SetupDisplayedEula /t REG_DWORD /d 0x00000001 /f | Out-Null
        if ($LASTEXITCODE -ne 0) {
            throw "reg.exe add returned exit code $LASTEXITCODE."
        }
        Write-OSDCloudStatus -Status PASS -Message 'SetupDisplayedEula set in the Windows registry'
    }
    catch {
        Write-OSDCloudStatus -Status FAIL -Message "SetupDisplayedEula update failed during '$ProgressPhase': $($_.Exception.Message)"
    }
    finally {
        if ($HiveLoaded) {
            try {
                Write-OSDCloudStatus -Status INFO -Message 'Unloading offline SOFTWARE hive' -LogOnly
                & reg.exe unload $HiveMount | Out-Null
                if ($LASTEXITCODE -ne 0) {
                    Write-OSDCloudStatus -Status FAIL -Message "reg.exe unload failed (exit code $LASTEXITCODE)" -Detail $HiveMount
                }
            }
            catch {
                Write-OSDCloudStatus -Status FAIL -Message "Could not unload offline SOFTWARE hive: $($_.Exception.Message)"
            }
        }
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    }
    #=================================================
}
