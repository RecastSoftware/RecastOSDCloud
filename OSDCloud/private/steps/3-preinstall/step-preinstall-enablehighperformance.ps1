function step-preinstall-enablehighperformance {
    [CmdletBinding()]
    param ()
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] IsOnBattery: $($global:OSDCoreDevice.IsOnBattery)"

    if ($global:OSDCoreDevice.IsOnBattery -eq $true) {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Device is on battery; skipping high performance power plan."
        $classWin32Battery = (Get-CimInstance -ClassName Win32_Battery -ErrorAction SilentlyContinue | Select-Object -Property *)
        if ($classWin32Battery.BatteryStatus -eq 1) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] BatteryStatus: $($classWin32Battery.BatteryStatus); EstimatedChargeRemaining: $($classWin32Battery.EstimatedChargeRemaining)"
            Write-OSDCloudStatus -Status INFO -Message "Battery remaining: $($classWin32Battery.EstimatedChargeRemaining)%"
        }
        Write-OSDCloudStatus -Status INFO -Message 'High Performance power plan is not enabled on battery'
    }
    else {
        # Write-Host -ForegroundColor DarkGray "[$(Get-Date -format s)] powercfg.exe -SetActive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c"
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Running powercfg.exe -SetActive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c"
        $powercfgOutput = & powercfg.exe -SetActive 8c5e7fda-e8bf-4a96-9a85-a6e23a8c635c
        if ($LASTEXITCODE -eq 0) {
            Write-OSDCloudStatus -Status PASS -Message 'High Performance power plan enabled'
        }
        else {
            Write-OSDCloudStatus -Status WARN -Message "High Performance power plan could not be enabled (exit code $LASTEXITCODE)" -Detail ($powercfgOutput | Out-String)
        }
    }
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
