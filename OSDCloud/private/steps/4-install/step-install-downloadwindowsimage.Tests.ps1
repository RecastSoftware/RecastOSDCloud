BeforeAll {
    . "$PSScriptRoot\..\..\core\Write-OSDCloudStatus.ps1"
    . "$PSScriptRoot\step-install-downloadwindowsimage.ps1"
    . "$PSScriptRoot\..\..\Invoke-OSDCloudTimedOperation.ps1"
    function Set-OSDCloudAcquisitionResult { [CmdletBinding()] param ($Content, $Bytes) }
    $originalInvoke = $global:OSDCloudWorkflowInvoke
}

AfterAll {
    $global:OSDCloudWorkflowInvoke = $originalInvoke
}

Describe 'Cached Windows image after drive-letter reassignment' {
    BeforeEach {
        $global:OSDCloudWorkflowInvoke = [ordered]@{
            OperatingSystemCloudObject = [pscustomobject]@{
                FilePath = 'https://example.invalid/windows.esd'; FileName = 'windows.esd'
            }
            OperatingSystemCacheObject = [pscustomobject]@{ FullName = 'C:\OSDCloud\OS\windows.esd' }
            PreinstallDriveLetterReassignments = @([pscustomobject]@{
                OriginalDriveLetter = 'C:'; DriveLetter = 'H:'; Released = $true
            })
            Durations = @{}
        }
        Mock Test-Path { $true }
        Mock Get-Item { [pscustomobject]@{ FullName = $LiteralPath; Length = 1024 } }
        Mock Set-OSDCloudAcquisitionResult {}
        Mock Invoke-WebRequest { throw 'Network must not be used for the selected cached image.' }
        Mock Write-Host {}
    }

    It 'uses the replacement letter for a selected cached image' {
        step-install-downloadwindowsimage
        $global:OSDCloudWorkflowInvoke.WindowsImagePath | Should -Be 'H:\OSDCloud\OS\windows.esd'
        Should -Invoke Get-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'H:\OSDCloud\OS\windows.esd' }
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }

    It 'does not redirect a cache path when its original letter was not released' {
        $global:OSDCloudWorkflowInvoke.PreinstallDriveLetterReassignments[0].Released = $false
        step-install-downloadwindowsimage
        $global:OSDCloudWorkflowInvoke.WindowsImagePath | Should -Be 'C:\OSDCloud\OS\windows.esd'
        Should -Invoke Get-Item -Times 1 -Exactly -ParameterFilter { $LiteralPath -eq 'C:\OSDCloud\OS\windows.esd' }
    }
}
