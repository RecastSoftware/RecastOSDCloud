BeforeAll {
    Add-Type -AssemblyName PresentationFramework
    . "$PSScriptRoot\..\private\disk\OSDCloudTargetDiskSelection.ps1"
    $script:realTargetDiskCandidates = (Get-Command Get-OSDCloudTargetDiskCandidates).ScriptBlock
    function Get-OSDCloudModuleVersion { 'test' }
    function Get-OSDCoreOperatingSystemCacheObject { param ($OperatingSystemCloudObject) }
    function Get-OSDCoreDriverPackCacheObject { param ($DriverPackCloudObject) }
    function Set-OSDCloudModelDriversCacheObject {}
    function Get-OSDCloudPreinstallDiskInventory { param ([switch]$IgnoreSavedUsb) }
    $stateNames = @('OSDCloudDeploy', 'OSDCoreDevice', 'OSDCoreOperatingSystems', 'OSDCoreDriverPacks', 'OSDCloudWorkflowSettingsUser')
    $originalState = @{}
    foreach ($name in $stateNames) {
        $originalState[$name] = Get-Variable -Name $name -Scope Global -ErrorAction SilentlyContinue
    }
}

AfterAll {
    foreach ($name in $stateNames) {
        if ($originalState[$name]) { Set-Variable -Name $name -Value $originalState[$name].Value -Scope Global }
        else { Remove-Variable -Name $name -Scope Global -ErrorAction SilentlyContinue }
    }
}

Describe 'Target disk selection in deployment windows' {
    BeforeEach {
        $script:choices = @(
            [pscustomobject]@{ Number = 0; PNPDeviceID = 'PCI\0'; SerialNumber = 'zero'; Size = 100GB; DisplayName = 'Disk 0 - SSD - 100 GB'; Disk = [pscustomobject]@{ Number = 0; Size = 100GB } }
            [pscustomobject]@{ Number = 1; PNPDeviceID = 'PCI\1'; SerialNumber = 'one'; Size = 200GB; DisplayName = 'Disk 1 - SSD - 200 GB'; Disk = [pscustomobject]@{ Number = 1; Size = 200GB } }
        )
        $global:OSDCoreDevice = [pscustomobject]@{
            OSDManufacturer = 'Test'; OSDModel = 'Device'; OSDProduct = 'Model'; BiosVersion = '1'
            BiosReleaseDate = '2026'; ComputerSystemSKU = 'Test'; IsAutopilotSpec = 'True'; IsTpmSpec = 'True'
            SerialNumber = 'Test'; UUID = 'Test'; HardwareHash = ''
        }
        $os = [pscustomobject]@{
            OperatingSystem = 'Windows 11'; OSActivation = 'Retail'; OSLanguageCode = 'en-us'
            OSLanguage = 'English'; OSBuild = '1'; OSBuildVersion = '1.0'; OSVersion = 'Test'
            Id = 'Test'; FileName = 'test.esd'
        }
        $global:OSDCoreOperatingSystems = @($os)
        $global:OSDCoreDriverPacks = @()
        $global:OSDCloudWorkflowSettingsUser = [pscustomobject]@{ RecoveryPartition = [pscustomobject]@{ Force = $false; Skip = $false } }
        $global:OSDCloudDeploy = [pscustomobject]@{
            DeploymentDisk = $script:choices[0].Disk; DeploymentDiskNumber = 0
            WorkflowName = 'default'; WorkflowTasks = @(
                [pscustomobject]@{ Name = 'OSDCloud'; steps = @() }
                [pscustomobject]@{ Name = 'Other'; steps = @() }
            )
            WorkflowTaskName = $null; WorkflowTaskObject = $null; OSArchitecture = 'amd64'
            OperatingSystem = 'Windows 11'; OperatingSystemValues = @('Windows 11')
            OperatingSystemCloudObject = $os; OperatingSystemCacheObject = $null
            OSEdition = 'Pro'; OSEditionId = 'Professional'
            OSEditionValues = @([pscustomobject]@{ Edition = 'Pro'; EditionId = 'Professional' })
            OSActivation = 'Retail'; OSActivationValues = @('Retail', 'Volume')
            OSLanguageCode = 'en-us'; OSLanguageCodeValues = @('en-us')
            OSBuild = '1'; OSBuildVersion = '1.0'; OSVersion = 'Test'
            DriverPackName = 'None'; DriverPackCloudObject = $null; DriverPackCacheObject = $null
            ModelDriversCacheObject = $null; TimeStart = $null
            PostAction = 'Quit'; PostActionValues = @('Quit', 'Restart', 'Shutdown', 'Exit'); PostActionSpecified = $true
            PreOOBEWindowsUpdateOS = $true; PreOOBEWindowsUpdateDrivers = $true
        }
        Mock Get-OSDCloudTargetDiskCandidates { $script:choices }
        Mock Get-OSDCoreOperatingSystemCacheObject {}
        Mock Get-OSDCoreDriverPackCacheObject {}
        Mock Set-OSDCloudModelDriversCacheObject {}
        Mock Out-File {}
    }

    It '<Workflow> preselects disk zero and commits an alternate on Start' -TestCases @(
        @{ Workflow = 'default' }
        @{ Workflow = 'recast' }
    ) {
        param ($Workflow)
        $script:UiTestRoot = if ($Workflow -eq 'default') { "$PSScriptRoot\default\ux" } else { "$PSScriptRoot\recast\ui" }
        $script:UiTestHook = {
            param ($window)
            $combo = $window.FindName('TargetDiskCombo')
            $combo.SelectedItem.Number | Should -Be 0
            $combo.SelectedIndex = 1
            $window.FindName('StartButton').IsEnabled | Should -BeTrue
            $window.FindName('StartButton').RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        }
        $text = Get-Content -Raw (Join-Path $script:UiTestRoot 'MainWindow.ps1')
        $text = $text.Replace('$PSScriptRoot', '${script:UiTestRoot}').Replace('$null = $window.ShowDialog()', '& $script:UiTestHook $window')
        $text = $text.Replace('$window.DialogResult = $true', '$null = $true').Replace('[System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()', '$false')
        & ([scriptblock]::Create($text))
        $global:OSDCloudDeploy.DeploymentDiskNumber | Should -Be 1
        $global:OSDCloudDeploy.DeploymentDisk.Number | Should -Be 1
        $global:OSDCloudDeploy.GuiTargetDiskSelected | Should -BeTrue
        $global:OSDCloudDeploy.TimeStart | Should -Not -BeNullOrEmpty
    }

    It '<Workflow> defaults to the initialized nonzero target and preserves it when the task changes' -TestCases @(
        @{ Workflow = 'default' }
        @{ Workflow = 'recast' }
    ) {
        param ($Workflow)
        $global:OSDCloudDeploy.DeploymentDisk = $script:choices[1].Disk
        $global:OSDCloudDeploy.DeploymentDiskNumber = 1
        $script:UiTestRoot = if ($Workflow -eq 'default') { "$PSScriptRoot\default\ux" } else { "$PSScriptRoot\recast\ui" }
        $script:UiTestHook = {
            param ($window)
            $combo = $window.FindName('TargetDiskCombo')
            $combo.SelectedItem.Number | Should -Be 1
            $window.FindName('TaskSequenceCombo').SelectedIndex = 1
            $combo.SelectedItem.Number | Should -Be 1
            $window.FindName('StartButton').RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
        }
        $text = Get-Content -Raw (Join-Path $script:UiTestRoot 'MainWindow.ps1')
        $text = $text.Replace('$PSScriptRoot', '${script:UiTestRoot}').Replace('$null = $window.ShowDialog()', '& $script:UiTestHook $window')
        $text = $text.Replace('$window.DialogResult = $true', '$null = $true').Replace('[System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()', '$false')
        & ([scriptblock]::Create($text))
        $global:OSDCloudDeploy.DeploymentDiskNumber | Should -Be 1
        $global:OSDCloudDeploy.TimeStart | Should -Not -BeNullOrEmpty
    }

    It '<Workflow> preselects and changes the full Windows target' -TestCases @(
        @{ Workflow = 'default' }
        @{ Workflow = 'recast' }
    ) {
        param ($Workflow)
        $originalDrive = $env:SystemDrive
        try {
            $env:SystemDrive = 'C:'
            $global:OSDCoreDevice | Add-Member LocalDisk @(
                [pscustomobject]@{ Number = 0; Size = (100GB + 2MB); FriendlyName = 'First SSD' }
                [pscustomobject]@{ Number = 1; Size = (200GB + 2MB); FriendlyName = 'Second SSD' }
            )
            $global:OSDCoreDevice | Add-Member DiskDrives @(
                [pscustomobject]@{ Index = 0; DeviceID = '\\.\PHYSICALDRIVE0'; PNPDeviceID = 'PCI\0'; SerialNumber = 'zero'; Size = 100GB }
                [pscustomobject]@{ Index = 1; DeviceID = '\\.\PHYSICALDRIVE1'; PNPDeviceID = 'PCI\1'; SerialNumber = 'one'; Size = 200GB }
            )
            $global:OSDCloudDeploy.DeploymentDisk = $global:OSDCoreDevice.LocalDisk[1]
            $global:OSDCloudDeploy.DeploymentDiskNumber = 1
            Mock Get-CimInstance { $global:OSDCoreDevice.DiskDrives }
            Mock Get-OSDCloudPreinstallDiskInventory { throw 'WinPE inventory must not be used in full Windows.' }
            Mock Get-OSDCloudTargetDiskCandidates { & $script:realTargetDiskCandidates -Task $Task }
            $script:UiTestRoot = if ($Workflow -eq 'default') { "$PSScriptRoot\default\ux" } else { "$PSScriptRoot\recast\ui" }
            $script:UiTestHook = {
                param ($window)
                $combo = $window.FindName('TargetDiskCombo')
                @($combo.ItemsSource).Count | Should -Be 2
                $combo.SelectedItem.Number | Should -Be 1
                $window.FindName('StartButton').IsEnabled | Should -BeTrue
                $combo.SelectedIndex = 0
                $window.FindName('StartButton').RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            }
            $text = Get-Content -Raw (Join-Path $script:UiTestRoot 'MainWindow.ps1')
            $text = $text.Replace('$PSScriptRoot', '${script:UiTestRoot}').Replace('$null = $window.ShowDialog()', '& $script:UiTestHook $window')
            $text = $text.Replace('$window.DialogResult = $true', '$null = $true').Replace('[System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()', '$false')
            & ([scriptblock]::Create($text))
            $global:OSDCloudDeploy.DeploymentDiskNumber | Should -Be 0
            $global:OSDCloudDeploy.TimeStart | Should -Not -BeNullOrEmpty
            Should -Invoke Get-OSDCloudPreinstallDiskInventory -Times 0 -Exactly
        }
        finally {
            $env:SystemDrive = $originalDrive
        }
    }

    It '<Workflow> requires a choice if the initial disk is not eligible and cancellation does not commit' -TestCases @(
        @{ Workflow = 'default' }
        @{ Workflow = 'recast' }
    ) {
        param ($Workflow)
        $script:choices = @($script:choices[1])
        $script:UiTestRoot = if ($Workflow -eq 'default') { "$PSScriptRoot\default\ux" } else { "$PSScriptRoot\recast\ui" }
        $script:UiTestHook = {
            param ($window)
            $combo = $window.FindName('TargetDiskCombo')
            $combo.SelectedItem | Should -BeNullOrEmpty
            $combo.IsEnabled | Should -BeTrue
            $window.FindName('StartButton').IsEnabled | Should -BeFalse
            $combo.SelectedIndex = 0
            $window.FindName('StartButton').IsEnabled | Should -BeTrue
            $window.Close()
        }
        $text = Get-Content -Raw (Join-Path $script:UiTestRoot 'MainWindow.ps1')
        $text = $text.Replace('$PSScriptRoot', '${script:UiTestRoot}').Replace('$null = $window.ShowDialog()', '& $script:UiTestHook $window')
        $text = $text.Replace('[System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()', '$false')
        & ([scriptblock]::Create($text))
        $global:OSDCloudDeploy.DeploymentDiskNumber | Should -Be 0
        $global:OSDCloudDeploy.TimeStart | Should -BeNullOrEmpty
        $global:OSDCloudDeploy.PSObject.Properties['GuiTargetDiskSelected'] | Should -BeNullOrEmpty
    }

    It '<Workflow> disables Start with an explanation when no eligible disk is available' -TestCases @(
        @{ Workflow = 'default' }
        @{ Workflow = 'recast' }
    ) {
        param ($Workflow)
        $script:choices = @()
        $script:UiTestRoot = if ($Workflow -eq 'default') { "$PSScriptRoot\default\ux" } else { "$PSScriptRoot\recast\ui" }
        $script:UiTestHook = {
            param ($window)
            $window.FindName('TargetDiskCombo').SelectedItem | Should -BeNullOrEmpty
            $window.FindName('TargetDiskStatus').Text | Should -Match 'No eligible target disks'
            $window.FindName('StartButton').IsEnabled | Should -BeFalse
            $window.Close()
        }
        $text = Get-Content -Raw (Join-Path $script:UiTestRoot 'MainWindow.ps1')
        $text = $text.Replace('$PSScriptRoot', '${script:UiTestRoot}').Replace('$null = $window.ShowDialog()', '& $script:UiTestHook $window')
        $text = $text.Replace('[System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()', '$false')
        & ([scriptblock]::Create($text))
        $global:OSDCloudDeploy.TimeStart | Should -BeNullOrEmpty
    }

    It '<Workflow> keeps the sole eligible initialized disk selected' -TestCases @(
        @{ Workflow = 'default' }
        @{ Workflow = 'recast' }
    ) {
        param ($Workflow)
        $script:choices = @($script:choices[0])
        $script:UiTestRoot = if ($Workflow -eq 'default') { "$PSScriptRoot\default\ux" } else { "$PSScriptRoot\recast\ui" }
        $script:UiTestHook = {
            param ($window)
            $combo = $window.FindName('TargetDiskCombo')
            $combo.SelectedItem.Number | Should -Be 0
            $combo.IsEnabled | Should -BeFalse
            $window.FindName('StartButton').IsEnabled | Should -BeTrue
            $window.Close()
        }
        $text = Get-Content -Raw (Join-Path $script:UiTestRoot 'MainWindow.ps1')
        $text = $text.Replace('$PSScriptRoot', '${script:UiTestRoot}').Replace('$null = $window.ShowDialog()', '& $script:UiTestHook $window')
        $text = $text.Replace('[System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()', '$false')
        & ([scriptblock]::Create($text))
        $global:OSDCloudDeploy.TimeStart | Should -BeNullOrEmpty
    }

    It '<Workflow> rejects a disk that changes before Start' -TestCases @(
        @{ Workflow = 'default' }
        @{ Workflow = 'recast' }
    ) {
        param ($Workflow)
        $script:candidateCalls = 0
        $script:UiError = $null
        Mock Get-OSDCloudTargetDiskCandidates {
            $script:candidateCalls++
            if ($script:candidateCalls -eq 1) { $script:choices }
        }
        $script:UiTestRoot = if ($Workflow -eq 'default') { "$PSScriptRoot\default\ux" } else { "$PSScriptRoot\recast\ui" }
        $script:UiTestHook = {
            param ($window)
            $window.FindName('StartButton').RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Primitives.ButtonBase]::ClickEvent))
            $script:UiError | Should -Match 'no longer eligible'
            $window.FindName('StartButton').IsEnabled | Should -BeFalse
            $window.Close()
        }
        $text = Get-Content -Raw (Join-Path $script:UiTestRoot 'MainWindow.ps1')
        $text = $text.Replace('$PSScriptRoot', '${script:UiTestRoot}').Replace('$null = $window.ShowDialog()', '& $script:UiTestHook $window')
        $text = $text.Replace('[System.Net.NetworkInformation.NetworkInterface]::GetIsNetworkAvailable()', '$false')
        $text = $text.Replace("[System.Windows.MessageBox]::Show(`$window, `$_.Exception.Message, 'Target Disk', 'OK', 'Error') | Out-Null", '$script:UiError = $_.Exception.Message')
        $text = $text.Replace("Show-MainWindowMessage -Message `$_.Exception.Message -Caption 'Target Disk' -Image Error", '$script:UiError = $_.Exception.Message')
        & ([scriptblock]::Create($text))
        $global:OSDCloudDeploy.TimeStart | Should -BeNullOrEmpty
        $global:OSDCloudDeploy.DeploymentDiskNumber | Should -Be 0
    }

    It '<Workflow> preserves window dimensions and puts the disk immediately after the task' -TestCases @(
        @{ Workflow = 'default'; Width = 800; Height = 700 }
        @{ Workflow = 'recast'; Width = 1000; Height = 760 }
    ) {
        param ($Workflow, $Width, $Height)
        $path = if ($Workflow -eq 'default') { "$PSScriptRoot\default\ux\MainWindow.xaml" } else { "$PSScriptRoot\recast\ui\MainWindow.xaml" }
        $xaml = Get-Content -Raw -LiteralPath $path
        $reader = [System.Xml.XmlReader]::Create([System.IO.StringReader]::new($xaml))
        $window = [Windows.Markup.XamlReader]::Load($reader)
        try {
            $window.Width | Should -Be $Width
            $window.Height | Should -Be $Height
            $task = $window.FindName('TaskSequenceCombo')
            $disk = $window.FindName('TargetDiskCombo')
            [System.Windows.Controls.Grid]::GetRow($disk) | Should -Be ([System.Windows.Controls.Grid]::GetRow($task) + 1)
            [System.Windows.Automation.AutomationProperties]::GetName($disk) | Should -Be 'Target Disk'
            if ($Workflow -eq 'default') {
                $window.FindName('DriverPackUrlText').Text = 'https://example.invalid/drivers/hp-z2-mini-g9/driverpack-example-2026.cab'
            }
            $window.Show()
            $window.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle)
            $ancestor = [System.Windows.Media.VisualTreeHelper]::GetParent($disk)
            while ($ancestor -and $ancestor -isnot [System.Windows.Controls.ScrollViewer]) {
                $ancestor = [System.Windows.Media.VisualTreeHelper]::GetParent($ancestor)
            }
            $ancestor | Should -Not -BeNullOrEmpty
            $ancestor.VerticalScrollBarVisibility | Should -Be 'Auto'
            $start = $window.FindName('StartButton')
            $point = $start.TranslatePoint([System.Windows.Point]::new(0, 0), $window)
            ($point.Y + $start.ActualHeight) | Should -BeLessOrEqual $window.ActualHeight
            if ($Workflow -eq 'default') {
                $ancestor.ScrollableHeight | Should -Be 0
                $ancestor.ComputedVerticalScrollBarVisibility | Should -Be 'Collapsed'
                $url = $window.FindName('DriverPackUrlText')
                $urlPoint = $url.TranslatePoint([System.Windows.Point]::new(0, 0), $ancestor)
                ($urlPoint.Y + $url.ActualHeight) | Should -BeLessOrEqual $ancestor.ActualHeight

                $window.Height = 500
                $window.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle)
                $ancestor.ScrollableHeight | Should -BeGreaterThan 0
                $ancestor.ScrollToEnd()
                $window.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle)
                $urlPoint = $url.TranslatePoint([System.Windows.Point]::new(0, 0), $ancestor)
                ($urlPoint.Y + $url.ActualHeight) | Should -BeLessOrEqual $ancestor.ActualHeight
                $point = $start.TranslatePoint([System.Windows.Point]::new(0, 0), $window)
                ($point.Y + $start.ActualHeight) | Should -BeLessOrEqual $window.ActualHeight
            }
            else {
                $window.Width = 760
                $window.Height = 560
                $window.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle)
                $point = $start.TranslatePoint([System.Windows.Point]::new(0, 0), $window)
                ($point.Y + $start.ActualHeight) | Should -BeLessOrEqual $window.ActualHeight
            }
        }
        finally { $window.Close() }
    }

    It '<Workflow> shows the example disk and a longer task without overlapping disk status' -TestCases @(
        @{ Workflow = 'default' }
        @{ Workflow = 'recast' }
    ) {
        param ($Workflow)
        $path = if ($Workflow -eq 'default') { "$PSScriptRoot\default\ux\MainWindow.xaml" } else { "$PSScriptRoot\recast\ui\MainWindow.xaml" }
        $xaml = Get-Content -Raw -LiteralPath $path
        $reader = [System.Xml.XmlReader]::Create([System.IO.StringReader]::new($xaml))
        $window = [Windows.Markup.XamlReader]::Load($reader)
        try {
            $task = $window.FindName('TaskSequenceCombo')
            $disk = $window.FindName('TargetDiskCombo')
            $status = $window.FindName('TargetDiskStatus')
            $null = $task.Items.Add('OSDCloud - Windows 11 Enterprise Deployment')
            $null = $disk.Items.Add('Disk 0 - Samsung SSD 990 PRO 2TB - 1863.01 GB')
            $task.SelectedIndex = 0
            $disk.SelectedIndex = 0
            $status.Text = 'Select an eligible disk.'
            $window.Show()
            $window.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle)

            $sizes = if ($Workflow -eq 'recast') {
                @(@{ Width = 1000; Height = 760 }, @{ Width = 760; Height = 560 })
            }
            else {
                @(@{ Width = 800; Height = 700 })
            }
            foreach ($size in $sizes) {
                $window.Width = $size.Width
                $window.Height = $size.Height
                $window.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::ApplicationIdle)
                foreach ($combo in @($task, $disk)) {
                    $typeface = [System.Windows.Media.Typeface]::new($combo.FontFamily, $combo.FontStyle, $combo.FontWeight, $combo.FontStretch)
                    $text = [System.Windows.Media.FormattedText]::new(
                        [string]$combo.SelectedItem, [System.Globalization.CultureInfo]::CurrentUICulture,
                        $combo.FlowDirection, $typeface, $combo.FontSize, [System.Windows.Media.Brushes]::Black)
                    ($text.WidthIncludingTrailingWhitespace + 36) | Should -BeLessOrEqual $combo.ActualWidth
                }
                $diskPoint = $disk.TranslatePoint([System.Windows.Point]::new(0, 0), $window)
                $statusPoint = $status.TranslatePoint([System.Windows.Point]::new(0, 0), $window)
                ($diskPoint.X + $disk.ActualWidth) | Should -BeLessOrEqual $statusPoint.X
                $status.ActualWidth | Should -BeGreaterThan 70
                ($statusPoint.X + $status.ActualWidth) | Should -BeLessOrEqual $window.ActualWidth
            }
        }
        finally { $window.Close() }
    }
}
