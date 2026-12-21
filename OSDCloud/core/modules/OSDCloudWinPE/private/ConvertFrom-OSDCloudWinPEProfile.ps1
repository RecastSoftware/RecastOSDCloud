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
            updateOSDCloud   = 'SkipUpdateOSDCloud'
        }
        foreach ($Key in $Inverted.Keys) {
            if ($null -ne $Startup.$Key) { $Result["Invoke-OSDCloudWinPE:$($Inverted[$Key])"] = -not $Startup.$Key }
        }
        foreach ($Key in 'showPnpDevices', 'showPnpErrors') {
            if ($null -ne $Startup.$Key) { $Result["Invoke-OSDCloudWinPE:$([char]::ToUpper($Key[0]) + $Key.Substring(1))"] = $Startup.$Key }
        }
        if ($null -ne $Startup.installModules) { $Result['Invoke-OSDCloudWinPE:InstallModule'] = @($Startup.installModules) }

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
        foreach ($Stage in 'Startup', 'Main', 'Shutdown') {
            $Result["Invoke-OSDCloudWinPE:Invoke${Stage}Command"] = @()
        }
    }

    if ($StartupEnabled) {
        $Result['Invoke-OSDCloudWinPE:InvokeMainCommand'] = @($MainCommands)
    }
    return $Result
}
