BeforeAll {
    . "$PSScriptRoot\..\..\core\Write-OSDCloudStatus.ps1"
    . "$PSScriptRoot\step-install-getwindowsedition.ps1"
    function Get-WindowsEdition { [CmdletBinding()] param ($Path) }
    $originalWorkflowInvoke = $global:OSDCloudWorkflowInvoke
}

AfterAll {
    $global:OSDCloudWorkflowInvoke = $originalWorkflowInvoke
}

Describe 'step-install-getwindowsedition' {
    BeforeEach {
        $global:OSDCloudWorkflowInvoke = @{ WindowsEdition = $null }
        Mock Write-OSDCloudStatus {}
    }

    It 'reports the edition property and retains the complete formatted result' {
        $editionInfo = [pscustomobject][ordered]@{
            Path = 'C:\'
            Edition = 'Professional'
        }
        $expectedDetail = ($editionInfo | Out-String).Trim()
        Mock Get-WindowsEdition { $editionInfo }

        step-install-getwindowsedition

        Should -Invoke Get-WindowsEdition -Times 1 -Exactly -ParameterFilter {
            $Path -eq 'C:\' -and $ErrorAction -eq 'Stop'
        }
        Should -Invoke Write-OSDCloudStatus -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'PASS' -and $Message -eq 'Windows edition: Professional' -and $Detail -eq $expectedDetail
        }
        $global:OSDCloudWorkflowInvoke.WindowsEdition | Should -Be $expectedDetail
    }

    It 'warns and continues when the edition cannot be read' {
        Mock Get-WindowsEdition { throw 'Read failed' }

        { step-install-getwindowsedition } | Should -Not -Throw

        Should -Invoke Write-OSDCloudStatus -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'WARN' -and $Message -like '*Read failed*'
        }
        $global:OSDCloudWorkflowInvoke.WindowsEdition | Should -BeNullOrEmpty
    }
}
