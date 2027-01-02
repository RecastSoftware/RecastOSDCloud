function Invoke-OSDCloudWinPEStartupModuleUpdate {
    [CmdletBinding()]
    param (
        [Parameter(Mandatory = $true, Position = 0)]
        [System.String]
        $Name,

        [Parameter(Mandatory = $false)]
        [ValidateSet('Normal', 'Minimized', 'Maximized', 'Hidden')]
        [System.String]
        $WindowStyle = 'Normal',

        [Parameter(Mandatory = $false)]
        [ValidateSet('Asynchronous', 'Synchronous')]
        [System.String]
        $Run = 'Synchronous',

		[switch]
		$NoExit,

		[switch]
		$Wait
	)
    #=================================================
    $Error.Clear()
    #=================================================
    Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Modules' -Message "Checking PowerShell module: $Name"
	# Are we on the last version of the module?
    $InstalledModule = Get-Module -Name $Name -ListAvailable -ErrorAction Ignore | Sort-Object Version -Descending | Select-Object -First 1
    $GalleryPSModule = Find-Module -Name $Name -ErrorAction Ignore -WarningAction Ignore
    #=================================================
    # Install the OSD module if it is not installed or if the version is older than the gallery version
    if ($GalleryPSModule) {
        if (($GalleryPSModule.Version -as [version]) -le ($InstalledModule.Version -as [version])) {
            Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Modules' -Message "PowerShell module is current: $Name $($InstalledModule.Version)"
			return
        }
    }
    #=================================================
	<#
	# Make sure we are online and can reach the PowerShell Gallery
	try {
		$WebRequest = Invoke-WebRequest -Uri "https://www.powershellgallery.com/packages/$Name" -UseBasicParsing -Method Head
	}
	catch {
		return
    }
	#>
    #=================================================
	# https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-setup-runasynchronous
	# https://learn.microsoft.com/en-us/windows-hardware/customize/desktop/unattend/microsoft-windows-setup-runsynchronous

	if ($NoExit) {
		$PSNoExit = '-NoExit '
	} else {
		$PSNoExit = $null
	}

    $escapedName = $Name.Replace("'", "''")
    $childCommand = New-OSDCloudWinPEChildCommand -Command "Update-OSDCloudWinPEStartupModule -Name '$escapedName'" -Private
    $encodedCommand = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($childCommand))
    $description = [System.Security.SecurityElement]::Escape("Update PowerShell Module $Name")

$Unattend = @"
<?xml version="1.0" encoding="utf-8"?>
<unattend xmlns="urn:schemas-microsoft-com:unattend">
	<settings pass="windowsPE">
		<component name="Microsoft-Windows-Setup" processorArchitecture="amd64"
			publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS"
			xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State"
			xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
			<Run$($Run)>
				<Run$($Run)Command wcm:action="add">
					<Order>1</Order>
					<Description>$description</Description>
					<Path>powershell.exe -NoLogo -NoProfile -WindowStyle $WindowStyle $PSNoExit-EncodedCommand $encodedCommand</Path>
				</Run$($Run)Command>
			</Run$($Run)>
		</component>
		<component name="Microsoft-Windows-Setup" processorArchitecture="arm64"
			publicKeyToken="31bf3856ad364e35" language="neutral" versionScope="nonSxS"
			xmlns:wcm="http://schemas.microsoft.com/WMIConfig/2002/State"
			xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
			<Run$($Run)>
				<Run$($Run)Command wcm:action="add">
					<Order>1</Order>
					<Description>$description</Description>
					<Path>powershell.exe -NoLogo -NoProfile -WindowStyle $WindowStyle $PSNoExit-EncodedCommand $encodedCommand</Path>
				</Run$($Run)Command>
			</Run$($Run)>
		</component>
	</settings>
</unattend>
"@

	$Unattend | Out-File -FilePath "$env:Temp\UpdatePSModule$Name.xml" -Encoding utf8 -Force

    Write-OSDCloudWinPEStartupStatus -Status INFO -Stage 'Modules' -Message "Updating PowerShell module: $Name $($GalleryPSModule.Version)"
	if ($Wait) {
		Start-Process -FilePath wpeinit -Wait -ArgumentList "-unattend:$env:Temp\UpdatePSModule$Name.xml"
        # The update window can be closed to cancel, so compare the installed version.
        $currentModule = Get-Module -Name $Name -ListAvailable -ErrorAction Ignore | Sort-Object Version -Descending | Select-Object -First 1
        if ($currentModule -and ($currentModule.Version -as [version]) -gt ($InstalledModule.Version -as [version])) {
            Write-OSDCloudWinPEStartupStatus -Status PASS -Stage 'Modules' -Message "PowerShell module updated: $Name $($currentModule.Version)"
        }
        else {
            Write-OSDCloudWinPEStartupStatus -Status WARN -Stage 'Modules' -Message "PowerShell module was not updated: $Name"
        }
	}
	else {
		Start-Process -FilePath wpeinit -ArgumentList "-unattend:$env:Temp\UpdatePSModule$Name.xml"
	}

    #=================================================
    Write-Verbose "[$($MyInvocation.MyCommand.Name)] End"
    #=================================================
}
