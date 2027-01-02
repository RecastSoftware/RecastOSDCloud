<#
.SYNOPSIS
Validates driver pack availability for an OSDCloud workflow task.

.DESCRIPTION
Checks the selected driver pack before driver download and injection steps run.
When ModelDrivers are selected in the workflow snapshot, validates that the same
source volume and folder remain available and are not on any disk eligible for
clearing, then bypasses OEM URL and archive validation.
The step treats DriverPackName values of None and Microsoft Update Catalog as
valid bypass states when ModelDrivers are not selected. When a driver pack object is present, it validates that the
object has a Url, then checks whether that URL responds online or whether the
matching driver pack file is already available under OSDCloud\DriverPacks on a
local file system drive.

When a selected Microsoft Surface driver pack URL is unavailable, the step
refreshes that selected catalog entry and retries the latest URL once before
checking for offline content.

If the driver pack cannot be validated online or offline, the workflow continues
without a driver pack by clearing the driver pack values in the deployment state
and workflow invocation snapshot.

.PARAMETER DriverPackName
Name of the selected driver pack. Defaults to
$global:OSDCloudWorkflowInvoke.DriverPackName.

.PARAMETER DriverPackCloudObject
Driver pack metadata object used for URL and file-name validation. Defaults to
$global:OSDCloudWorkflowInvoke.DriverPackCloudObject.

.EXAMPLE
step-test-targetdriverpack

Validates the driver pack configured in the workflow invocation snapshot.

.NOTES
Internal workflow step used by OSDCloud deployment tasks.

.OUTPUTS
None. This function does not return objects.
#>
function step-test-targetdriverpack {
    [CmdletBinding()]
    param (
        [System.String]
        $DriverPackName = $global:OSDCloudWorkflowInvoke.DriverPackName,

        $DriverPackCloudObject = $global:OSDCloudWorkflowInvoke.DriverPackCloudObject
    )
    #=================================================
    $Error.Clear()
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Start"
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPackName: $DriverPackName"
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPackCloudObject.Url: $($DriverPackCloudObject.Url)"

    if ($global:OSDCloudWorkflowInvoke.ModelDriversCacheObject) {
        $modelDriversPath = Resolve-OSDCoreModelDriversPath -CacheObject $global:OSDCloudWorkflowInvoke.ModelDriversCacheObject
        if (-not $modelDriversPath) {
            throw 'The selected ModelDrivers source is unavailable or unsafe. Stopping before disk clearing.'
        }
        Write-OSDCloudStatus -Status PASS -Message 'ModelDrivers are available' -Detail $modelDriversPath
        return
    }

    # Is DriverPackName set to None?
    if ($DriverPackName -eq 'None') {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPackName bypass is None."
        Write-OSDCloudStatus -Status INFO -Message 'Driver pack: None'
        return
    }
    #=================================================
    # Is DriverPackName set to Microsoft Update Catalog?
    if ($DriverPackName -eq 'Microsoft Update Catalog') {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPackName bypass is Microsoft Update Catalog."
        Write-OSDCloudStatus -Status INFO -Message 'Driver pack: Microsoft Update Catalog'
        return
    }
    #=================================================
    # Is there a DriverPack Object?
    if (-not ($DriverPackCloudObject)) {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPackCloudObject was not provided."
        Write-OSDCloudStatus -Status INFO -Message 'Driver pack: Not selected'
        return
    }
    #=================================================
    # Is there a URL?
    if (-not $($DriverPackCloudObject.Url)) {
        Write-OSDCloudStatus -Status FAIL -Message 'The selected driver pack has no download URL'
        Write-OSDCloudStatus -Status INFO -Message 'Press Ctrl+C to exit OSDCloud'
        Start-Sleep -Seconds 86400
        exit
    }
    #=================================================
    # Is it reachable online?
    Write-OSDCloudStatus -Status INFO -Message 'Testing the driver pack URL' -LogOnly -Detail "$($DriverPackCloudObject.Url)"
    try {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Testing DriverPack URL with HEAD request."
        $WebRequest = Invoke-WebRequest -Uri $DriverPackCloudObject.Url -UseBasicParsing -Method Head
        if ($WebRequest.StatusCode -eq 200) {
            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] DriverPack URL is reachable online."
            Write-OSDCloudStatus -Status PASS -Message 'Driver pack is available online'
            return
        }
    }
    catch {
        Write-OSDCloudStatus -Status INFO -Message 'Driver pack is not available online'
    }
    #=================================================
    # Refresh a selected Microsoft Surface DriverPack and retry the latest URL
    if ($DriverPackCloudObject.Manufacturer -eq 'Microsoft' -and $DriverPackCloudObject.SystemId) {
        $surfaceOSDProduct = $DriverPackCloudObject.SystemId | Where-Object {
            -not [System.String]::IsNullOrWhiteSpace([System.String]$_)
        } | Select-Object -First 1

        if ($surfaceOSDProduct) {
            try {
                Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Refreshing selected Surface DriverPack for OSDProduct '$surfaceOSDProduct'."
                $refreshedDriverPackCloudObject = Update-OSDCoreDriverPackCloudObjectSurface -OSDProduct $surfaceOSDProduct -ErrorAction Stop
                if ($refreshedDriverPackCloudObject) {
                    $DriverPackCloudObject = $refreshedDriverPackCloudObject
                    $DriverPackName = $refreshedDriverPackCloudObject.Name
                    $driverPackCacheObject = Get-OSDCoreDriverPackCacheObject -DriverPackCloudObject $refreshedDriverPackCloudObject

                    if ($global:OSDCloudDeploy) {
                        $global:OSDCloudDeploy.DriverPackCacheObject = $driverPackCacheObject
                        $global:OSDCloudDeploy.DriverPackCloudObject = $refreshedDriverPackCloudObject
                        $global:OSDCloudDeploy.DriverPackName = $refreshedDriverPackCloudObject.Name
                    }
                    if ($global:OSDCloudWorkflowInvoke) {
                        $global:OSDCloudWorkflowInvoke.DriverPackCacheObject = $driverPackCacheObject
                        $global:OSDCloudWorkflowInvoke.DriverPackCloudObject = $refreshedDriverPackCloudObject
                        $global:OSDCloudWorkflowInvoke.DriverPackName = $refreshedDriverPackCloudObject.Name
                    }

                    Write-OSDCloudStatus -Status INFO -Message 'Retrying with a refreshed driver pack URL' -Detail "$($refreshedDriverPackCloudObject.Url)"
                    try {
                        $WebRequest = Invoke-WebRequest -Uri $refreshedDriverPackCloudObject.Url -UseBasicParsing -Method Head
                        if ($WebRequest.StatusCode -eq 200) {
                            Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Refreshed Surface DriverPack URL is reachable online."
                            Write-OSDCloudStatus -Status PASS -Message 'Driver pack is available online'
                            return
                        }
                    }
                    catch {
                        Write-OSDCloudStatus -Status INFO -Message 'Driver pack is not available online'
                    }
                }
                else {
                    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] No refreshed Surface DriverPack matched OSDProduct '$surfaceOSDProduct'."
                }
            }
            catch {
                Write-OSDCloudStatus -Status WARN -Message "Surface driver pack could not be refreshed; using the existing entry: $($_.Exception.Message)"
            }
        }
    }
    #=================================================
    # Does the file exist on a Drive?
    $FileName = Split-Path $DriverPackCloudObject.Url -Leaf
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Searching local drives for DriverPack file: $FileName"
    $MatchingFiles = @()
    $driveMap = @(Get-OSDCloudDriveMap)
    $MatchingFiles = Get-PSDrive -PSProvider FileSystem | Where-Object {
        $driveLetter = $_.Name
        -not @($driveMap | Where-Object { $_.DriveLetter -in @($driveLetter, '*') -and -not $_.IsUsable }).Count
    } | ForEach-Object {
        Get-ChildItem "$($_.Name):\OSDCloud\DriverPacks\" -Include "$FileName" -File -Recurse -Force -ErrorAction Ignore
    }
    if ($MatchingFiles) {
        Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Offline DriverPack matches found: $(@($MatchingFiles).Count)"
        Write-OSDCloudStatus -Status PASS -Message 'Driver pack is in the local cache' -Detail "$($MatchingFiles[0].FullName)"
        return
    }
    else {
        Write-OSDCloudStatus -Status INFO -Message 'Driver pack is not in the local cache'
    }
    #=================================================
    # DriverPack does not exist
    Write-OSDCloudStatus -Status WARN -Message 'Driver pack is not available online or in the local cache'
    Write-OSDCloudStatus -Status WARN -Message 'OSDCloud continues without a driver pack'
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] Clearing driver pack values from deployment and workflow state."
    $global:OSDCloudDeploy.DriverPackCacheObject = $null
    $global:OSDCloudDeploy.DriverPackCloudObject = $null
    $global:OSDCloudDeploy.DriverPackName = 'None'
    if ($global:OSDCloudWorkflowInvoke) {
        $global:OSDCloudWorkflowInvoke.DriverPackCacheObject = $null
        $global:OSDCloudWorkflowInvoke.DriverPackCloudObject = $null
        $global:OSDCloudWorkflowInvoke.DriverPackName = 'None'
    }
    Write-OSDCloudStatus -Status INFO -Message 'Continuing in 5 seconds. Press Ctrl+C to exit.'
    Start-Sleep -Seconds 5
    #endregion
    #=================================================
    Write-Verbose -Message "[$(Get-Date -format s)] [$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
