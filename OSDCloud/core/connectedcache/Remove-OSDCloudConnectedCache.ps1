<#
.SYNOPSIS
Removes the temporary Delivery Optimization cache host that OSDCloud set during deployment.

.DESCRIPTION
OSDCloud copies this script to C:\Windows\Setup\Scripts of the deployed image. It
is standalone so that every workflow can run it without an OSDCloud module.

SetupComplete removes the policy immediately and is run from SetupComplete.cmd.
Register runs in the specialize pass and registers the scheduled task that covers
devices where Windows does not run SetupComplete.cmd.
Task is run by that scheduled task and removes the policy once the device is
enrolled in MDM, Windows Setup has finished, or MaximumHours have passed.

The DOCacheHost value is removed only while it still equals the value OSDCloud set.

.PARAMETER Mode
SetupComplete, Register or Task.

.PARAMETER MarkerPath
JSON file that records what OSDCloud changed.

.PARAMETER PolicyPath
Delivery Optimization policy registry key.

.PARAMETER SetupPath
Windows Setup state registry key.

.PARAMETER EnrollmentPath
MDM enrollment registry key.

.PARAMETER LogPath
Log file.

.PARAMETER MaximumHours
Longest time the policy is kept after the task is registered.

.EXAMPLE
powershell.exe -NoProfile -ExecutionPolicy Bypass -File C:\Windows\Setup\Scripts\Remove-OSDCloudConnectedCache.ps1 -Mode SetupComplete

.NOTES
Runs as SYSTEM under Windows PowerShell 5.1. The script deletes itself, the marker
and the scheduled task after the policy is handled.
#>
[CmdletBinding()]
param (
    [ValidateSet('SetupComplete', 'Register', 'Task')]
    [string]$Mode = 'SetupComplete',

    [string]$MarkerPath = (Join-Path $PSScriptRoot 'OSDCloudConnectedCache.json'),

    [string]$PolicyPath = 'HKLM:\SOFTWARE\Policies\Microsoft\Windows\DeliveryOptimization',

    [string]$SetupPath = 'HKLM:\SYSTEM\Setup',

    [string]$EnrollmentPath = 'HKLM:\SOFTWARE\Microsoft\Enrollments',

    [string]$LogPath = "$env:SystemRoot\Temp\osdcloud-logs\OSDCloudConnectedCache.log",

    [int]$MaximumHours = 12
)

$taskName = 'RecastOSDCloud-ConnectedCacheCleanup'
$scriptPath = $PSCommandPath

function Write-CacheLog {
    param ([string]$Message)
    Write-Host -ForegroundColor Green "Microsoft Connected Cache (MCC): $Message"
    try {
        $folder = Split-Path -Path $LogPath -Parent
        if (-not (Test-Path -LiteralPath $folder)) { $null = New-Item -Path $folder -ItemType Directory -Force }
        Add-Content -LiteralPath $LogPath -Value "[$(Get-Date -Format s)] [$Mode] $Message"
    }
    catch { Write-Verbose $_.Exception.Message }
}

function Get-CacheMarker {
    if (-not (Test-Path -LiteralPath $MarkerPath -PathType Leaf)) { return $null }
    Get-Content -LiteralPath $MarkerPath -Raw -ErrorAction Stop | ConvertFrom-Json -ErrorAction Stop
}

function Test-CacheRemovalDue {
    param ($Marker)
    $enrollment = Get-ChildItem -LiteralPath $EnrollmentPath -ErrorAction SilentlyContinue | Where-Object {
        $_.GetValue('ProviderID') -eq 'MS DM Server'
    }
    if ($enrollment) {
        Write-CacheLog 'The device is enrolled in MDM'
        return $true
    }
    $setup = Get-ItemProperty -LiteralPath $SetupPath -ErrorAction SilentlyContinue
    if ($null -ne $setup.SystemSetupInProgress -and $null -ne $setup.OOBEInProgress -and
        $setup.SystemSetupInProgress -eq 0 -and $setup.OOBEInProgress -eq 0) {
        Write-CacheLog 'Windows Setup has finished'
        return $true
    }
    if ($Marker.RegisteredUtc) {
        $registered = ([datetime]$Marker.RegisteredUtc).ToUniversalTime()
        if (([datetime]::UtcNow - $registered).TotalHours -ge $MaximumHours) {
            Write-CacheLog "$MaximumHours hours have passed"
            return $true
        }
    }
    return $false
}

function Remove-CachePolicy {
    param ($Marker)
    if ($Marker -and (Test-Path -LiteralPath $PolicyPath)) {
        $current = (Get-ItemProperty -LiteralPath $PolicyPath -ErrorAction Stop).DOCacheHost
        if ($null -ne $current -and $current -eq $Marker.CacheHost) {
            Remove-ItemProperty -LiteralPath $PolicyPath -Name DOCacheHost -Force -ErrorAction Stop
            Write-CacheLog "Removed DOCacheHost $current"
            $key = Get-Item -LiteralPath $PolicyPath -ErrorAction Stop
            if (-not $Marker.KeyExisted -and $key.ValueCount -eq 0 -and $key.SubKeyCount -eq 0) {
                Remove-Item -LiteralPath $PolicyPath -Force -ErrorAction Stop
            }
            try { Restart-Service -Name DoSvc -Force -ErrorAction Stop }
            catch { Write-CacheLog "Could not restart DoSvc: $($_.Exception.Message)" }
        }
        elseif ($null -ne $current) {
            Write-CacheLog "DOCacheHost was changed to $current and is left in place"
        }
    }
    Remove-Item -LiteralPath $MarkerPath -Force -ErrorAction SilentlyContinue
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction SilentlyContinue
    if ($scriptPath) { Remove-Item -LiteralPath $scriptPath -Force -ErrorAction SilentlyContinue }
}

try {
    $marker = Get-CacheMarker
    if ($Mode -eq 'SetupComplete') {
        Remove-CachePolicy -Marker $marker
    }
    elseif ($Mode -eq 'Task') {
        if (-not $marker -or (Test-CacheRemovalDue -Marker $marker)) { Remove-CachePolicy -Marker $marker }
    }
    elseif ($marker) {
        try {
            $marker | Add-Member -NotePropertyName RegisteredUtc -NotePropertyValue ([datetime]::UtcNow.ToString('o')) -Force
            $marker | ConvertTo-Json | Set-Content -LiteralPath $MarkerPath -Encoding ASCII -ErrorAction Stop
            $action = New-ScheduledTaskAction -Execute "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe" `
                -Argument "-NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$scriptPath`" -Mode Task"
            $triggers = @(
                New-ScheduledTaskTrigger -AtStartup
                New-ScheduledTaskTrigger -Once -At (Get-Date).AddMinutes(1) -RepetitionInterval (New-TimeSpan -Minutes 1)
            )
            $principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
            $settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -StartWhenAvailable
            $null = Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $triggers -Principal $principal -Settings $settings -Force -ErrorAction Stop
            Write-CacheLog "Registered scheduled task $taskName"
        }
        catch {
            # Without the backstop task the policy could stay on the device
            Write-CacheLog "Could not register the cleanup task, removing the policy now: $($_.Exception.Message)"
            Remove-CachePolicy -Marker $marker
        }
    }
}
catch {
    Write-CacheLog "Cleanup failed and will be retried: $($_.Exception.Message)"
}
exit 0
