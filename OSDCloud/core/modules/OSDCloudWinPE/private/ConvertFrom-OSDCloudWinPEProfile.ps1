#Requires -Version 5.1

function ConvertFrom-OSDCloudWinPEProfile {
    <#
    .SYNOPSIS
        Converts a standalone OSDCloud WinPE profile to runtime settings

    .DESCRIPTION
        Reads an osdcloudwinpeprofile.json file and returns the flat settings consumed by
        Invoke-OSDCloudWinPE in the boot image. Settings that are omitted stay omitted
        so runtime defaults apply. Positive profile settings such as ipConfig map
        to the Skip* settings. The legacy wifi setting is ignored: Wi-Fi profiles in
        the boot image connect before the OSDCloud WinPE opens. A disabled osdcloudWinPE section skips the
        startup checks and command stages, but retains
        environment variables. A disabled startup, main, or shutdown command section
        returns an empty command list.

        Deployment commands are configured directly in osdcloudWinPE.main.commands.

        osdcloudWinPE.installModule maps to InstallModule (install only when missing).
        osdcloudWinPE.updateModule and the legacy installModules map to UpdateModule
        (install or update). OSDCloud is updated through UpdateModule and
        SkipUpdateOSDCloud is set: the legacy updateOSDCloud adds or leaves out
        OSDCloud, and when it is not set OSDCloud is added only for a legacy profile
        without updateModule. A name in both lists is only updated.

        osdcloudWinPE.updateRequiresModule true adds the profile's required modules
        (osdcloudBoot.requiresModule and the legacy installModule) to UpdateModule:
        enabled PowerShell Gallery entries without a pinned version, except OSDCloud,
        which has its own setting. Local and repository modules are not updated,
        because the update comes from the PowerShell Gallery.

        Environment variables OSDCLOUDWINPE_PROFILE and OSDCLOUDBOOT_AUTHOR are set from
        info.name and info.author when present. Entries in the env object are added
        as environment variables and override those defaults. Optional encryptedEnv tokens
        and the profile password token are returned separately without prompting or
        decrypting. Stored commands are not executed.

    .PARAMETER Path
        Specifies the osdcloudwinpeprofile.json file or its containing profile folder.

    .EXAMPLE
        PS> ConvertFrom-OSDCloudWinPEProfile -Path 'C:\Profiles\PowerShell' | ConvertTo-Json

        Shows the WinpeStartup settings generated for the profile.

    .INPUTS
        None. This function does not accept pipeline input.

    .OUTPUTS
        System.Collections.Specialized.OrderedDictionary.

    .NOTES
        Author:  David Segura
        Company: Recast Software
        Version: 1.0.0
        Date:    2026-10-28

    .LINK
        Assert-OSDCloudWinPEProfile
    #>
    [CmdletBinding()]
    [OutputType([System.Collections.Specialized.OrderedDictionary])]
    param (
        [Parameter(Mandatory)]
        [System.String]
        $Path
    )
    if ((Get-Variable -Name OSDTraceLogSession -Scope Script -ValueOnly -ErrorAction Ignore) -and (Get-Command -Name Write-OSDTraceLog -ErrorAction SilentlyContinue)) {
        Write-OSDTraceLog -Component $script:OSDTraceLogSession.CommandName -Message 'Calling private function: ConvertFrom-OSDCloudWinPEProfile' -Parameters $PSBoundParameters
    }

    $ProfileFilePath = if (Test-Path -LiteralPath $Path -PathType Container) {
        Join-Path $Path 'osdcloudwinpeprofile.json'
    }
    else { $Path }
    Assert-OSDCloudWinPEProfile -Path $ProfileFilePath
    $profileData = Get-Content -LiteralPath $ProfileFilePath -Raw | ConvertFrom-Json

    $Result = [ordered]@{}
    if ($profileData.password) { $Result['password'] = $profileData.password }
    $Environment = [ordered]@{}
    if ($profileData.info.name) { $Environment['OSDCLOUDWINPE_PROFILE'] = $profileData.info.name }
    if ($profileData.info.author) { $Environment['OSDCLOUDBOOT_AUTHOR'] = $profileData.info.author }
    if ($profileData.env) {
        foreach ($Variable in $profileData.env.PSObject.Properties) { $Environment[$Variable.Name] = $Variable.Value }
    }
    if ($Environment.Count -gt 0) { $Result['env'] = $Environment }
    if ($profileData.encryptedEnv) {
        $EncryptedEnvironment = [ordered]@{}
        foreach ($Variable in $profileData.encryptedEnv.PSObject.Properties) { $EncryptedEnvironment[$Variable.Name] = $Variable.Value }
        if ($EncryptedEnvironment.Count -gt 0) { $Result['encryptedEnv'] = $EncryptedEnvironment }
    }

    $Startup = $profileData.osdcloudWinPE
    $StartupEnabled = $Startup -and ($null -eq $Startup.enabled -or $Startup.enabled)
    $MainCommands = [System.Collections.Generic.List[string]]::new()

    if ($StartupEnabled) {
        $Inverted = [ordered]@{
            onScreenKeyboard = 'SkipOnScreenKeyboard'
            ipConfig         = 'SkipIPConfig'
        }
        foreach ($Key in $Inverted.Keys) {
            if ($null -ne $Startup.$Key) { $Result["Invoke-OSDCloudWinPE:$($Inverted[$Key])"] = -not $Startup.$Key }
        }
        foreach ($Key in 'showPnpDevices', 'showPnpErrors') {
            if ($null -ne $Startup.$Key) { $Result["Invoke-OSDCloudWinPE:$([char]::ToUpper($Key[0]) + $Key.Substring(1))"] = $Startup.$Key }
        }
        # installModule installs a missing module; updateModule (and its legacy name installModules) installs or updates.
        # OSDCloud is updated through UpdateModule. The legacy updateOSDCloud adds or omits it; when it is not set,
        # a legacy profile (no updateModule) updates OSDCloud and a current profile updates it only when listed.
        $UpdateModules = [System.Collections.Generic.List[string]]::new()
        $SeenModules = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
        foreach ($Module in @($Startup.updateModule) + @($Startup.installModules)) {
            if (-not [string]::IsNullOrWhiteSpace($Module) -and $SeenModules.Add($Module)) { $UpdateModules.Add($Module) }
        }
        # updateRequiresModule updates the required PowerShell Gallery modules that are not pinned to a tested version.
        $UpdateRequired = $Startup.updateRequiresModule -eq $true
        if ($UpdateRequired) {
            $RequiredSeen = [System.Collections.Generic.HashSet[string]]::new([System.StringComparer]::OrdinalIgnoreCase)
            foreach ($Key in 'requiresModule', 'installModule') {
                foreach ($Entry in @($profileData.osdcloudBoot.$Key)) {
                    if ($null -eq $Entry) { continue }
                    $Name = [string]$Entry; $Source = 'PSGallery'; $Version = ''
                    if ($Entry -isnot [string]) {
                        $Name = [string]$Entry.name
                        if ($Entry.source) { $Source = [string]$Entry.source }
                        if ($Entry.version) { $Version = [string]$Entry.version }
                    }
                    # requiresModule wins over the legacy installModule for the same name.
                    if ([string]::IsNullOrWhiteSpace($Name) -or -not $RequiredSeen.Add($Name)) { continue }
                    if (($Entry -isnot [string] -and $Entry.enabled -eq $false) -or $Name -eq 'OSDCloud' -or
                        $Source -ne 'PSGallery' -or ($Version -and $Version -ne 'latest')) { continue }
                    if ($SeenModules.Add($Name)) { $UpdateModules.Add($Name) }
                }
            }
        }
        $HasUpdateModule = $null -ne $Startup.PSObject.Properties['updateModule']
        if ($HasUpdateModule -or $UpdateRequired -or $null -ne $Startup.installModules -or $null -ne $Startup.updateOSDCloud) {
            $UpdateOSDCloud = if ($null -ne $Startup.updateOSDCloud) { [bool]$Startup.updateOSDCloud } else { -not $HasUpdateModule }
            if ($UpdateOSDCloud -and $SeenModules.Add('OSDCloud')) { $UpdateModules.Add('OSDCloud') }
            $Result['Invoke-OSDCloudWinPE:SkipUpdateOSDCloud'] = $true
            $Result['Invoke-OSDCloudWinPE:UpdateModule'] = @($UpdateModules)
        }
        if ($null -ne $Startup.installModule) {
            $Result['Invoke-OSDCloudWinPE:InstallModule'] = @($Startup.installModule | Where-Object { -not [string]::IsNullOrWhiteSpace($_) -and -not $SeenModules.Contains($_) })
        }

        foreach ($Stage in 'startup', 'main', 'shutdown') {
            $Section = $Startup.$Stage
            if (-not $Section) { continue }
            $Label = [char]::ToUpper($Stage[0]) + $Stage.Substring(1)
            $Commands = if ($null -eq $Section.enabled -or $Section.enabled) { @($Section.commands) } else { @() }
            if ($Stage -eq 'main') { foreach ($Command in $Commands) { $MainCommands.Add($Command) } }
            else { $Result["Invoke-OSDCloudWinPE:Invoke${Label}Command"] = $Commands }
            if ($null -ne $Section.noExit) { $Result["Invoke-OSDCloudWinPE:Invoke${Label}CommandNoExit"] = $Section.noExit }
            if ($Section.errorAction) { $Result["Invoke-OSDCloudWinPE:Invoke${Label}CommandEA"] = $Section.errorAction }
        }
    }
    elseif ($Startup) {
        foreach ($Key in 'SkipOnScreenKeyboard', 'SkipIPConfig', 'SkipUpdateOSDCloud') {
            $Result["Invoke-OSDCloudWinPE:$Key"] = $true
        }
        foreach ($Key in 'ShowPnpDevices', 'ShowPnpErrors') { $Result["Invoke-OSDCloudWinPE:$Key"] = $false }
        $Result['Invoke-OSDCloudWinPE:InstallModule'] = @()
        $Result['Invoke-OSDCloudWinPE:UpdateModule'] = @()
        foreach ($Stage in 'Startup', 'Main', 'Shutdown') {
            $Result["Invoke-OSDCloudWinPE:Invoke${Stage}Command"] = @()
        }
    }

    if ($StartupEnabled) {
        $Result['Invoke-OSDCloudWinPE:InvokeMainCommand'] = @($MainCommands)
    }
    return $Result
}
