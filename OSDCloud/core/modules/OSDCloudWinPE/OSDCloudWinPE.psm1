$script:OSDCloudWinPEModulePath = Join-Path $PSScriptRoot 'OSDCloudWinPE.psd1'
$script:OSDCloudWinPEDefaultsPath = Join-Path $PSScriptRoot 'core\PSDefaultParameterValues.json'
$moduleFiles = (Import-PowerShellDataFile -LiteralPath $script:OSDCloudWinPEModulePath -ErrorAction Stop).FileList

foreach ($directory in @('private', 'public')) {
    foreach ($source in @($moduleFiles | Where-Object { $_ -like "$directory\*.ps1" -and $_ -notlike '*.Tests.ps1' } | Sort-Object)) {
        . (Join-Path $PSScriptRoot $source)
    }
}

Export-ModuleMember -Function Invoke-OSDCloudWinPE, Test-OSDCloudWinPE, Protect-OSDCloudWinPEProfileString, Unprotect-OSDCloudWinPEProfileString
