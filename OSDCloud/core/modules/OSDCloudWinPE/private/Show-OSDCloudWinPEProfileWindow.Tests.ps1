BeforeAll {
    Add-Type -AssemblyName PresentationFramework
    . "$PSScriptRoot\Show-OSDCloudWinPEProfileWindow.ps1"
    . "$PSScriptRoot\Write-OSDCloudWinPEStartupStatus.ps1"
    function Get-OSDCloudWinPEWifiNetwork {
        [pscustomobject]@{ SSID = 'Nearby network'; Authentication = 'Open'; Encryption = 'None'; Signal = 99 }
        [pscustomobject]@{ SSID = 'Synthetic network'; Authentication = 'Open'; Encryption = 'None'; Signal = 76 }
    }
    function Get-OSDCloudWinPEWifiConnection {
        [pscustomobject]@{
            InterfaceNames = @('Synthetic Wi-Fi')
            ConnectedSSIDs = @('Synthetic network')
            ConnectionInformation = 'SSID: Synthetic network; State: connected; Signal: 99%'
            IPInformation = 'IPv4: 192.0.2.10; Gateway: 192.0.2.1; DNS: 192.0.2.53'
        }
    }
    function Disconnect-OSDCloudWinPEWifiNetwork { throw 'Preview must not disconnect an adapter' }
    function Invoke-ProfileWindowTest {
        param (
            [scriptblock]$Action,
            [switch]$TestMode,
            [switch]$WifiAvailable,
            [switch]$Disconnect,
            [switch]$MeasureStartup
        )
        $state = @{ Error = $null; DisconnectStarted = $false }
        $deadline = [datetime]::UtcNow.AddSeconds(10)
        $timer = [System.Windows.Threading.DispatcherTimer]::new()
        $timer.Interval = [TimeSpan]::FromMilliseconds(100)
        $tick = {
            $window = @([System.Windows.PresentationSource]::CurrentSources |
                ForEach-Object { $_.RootVisual } |
                Where-Object { $_ -is [System.Windows.Window] -and $_.Title -like 'OSDCloud WinPE*' })[0]
            if ($WifiAvailable -and -not $window.FindName('WifiRefreshButton').IsEnabled -and [datetime]::UtcNow -lt $deadline) { return }
            if ($Disconnect -and -not $state.DisconnectStarted) {
                $state.DisconnectStarted = $true
                $window.FindName('WifiDisconnectButton').RaiseEvent(
                    [System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
                return
            }
            $timer.Stop()
            try { & $Action $window }
            catch { $state.Error = $_ }
            finally {
                if ($window.IsVisible) {
                    $event = [System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent)
                    $window.FindName('StartButton').RaiseEvent($event)
                }
            }
        }.GetNewClosure()
        $timer.Add_Tick($tick)
        $candidate = [pscustomobject]@{ Profile = 'Synthetic profile'; Path = 'X:\Synthetic\osdcloudwinpeprofile.json'; AssetPath = $null }
        try {
            $timer.Start()
            $startupStopwatch = if ($MeasureStartup) { [System.Diagnostics.Stopwatch]::StartNew() } else { $null }
            $result = Show-OSDCloudWinPEProfileWindow -Profiles @($candidate) -TestMode:$TestMode `
                -WifiAvailable:$WifiAvailable -StartupStopwatch $startupStopwatch
            if ($state.Error) { throw $state.Error }
            $result
        }
        finally {
            $timer.Stop()
            $timer.Remove_Tick($tick)
        }
    }
}

Describe 'OSDCloud WinPE required profile selection' -Skip:([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
    BeforeEach {
        Mock Set-OSDCloudWinPEConsoleWindowState {}
        Mock Write-OSDCloudWinPEStartupStatus {}
    }

    It 'labels the startup profiles page without repeating the selection instructions' {
        Invoke-ProfileWindowTest -TestMode -Action {
            param ($window)
            $navigation = $window.FindName('ProfileNavigationItem')
            $navigation.Content.Children[1].Text | Should -BeExactly 'Startup Profiles'
            [System.Windows.Automation.AutomationProperties]::GetName($navigation) | Should -BeExactly 'Startup Profiles'
            $navigation.ToolTip | Should -BeLike 'Startup Profiles:*'
            $heading = $window.FindName('ProfilePageHeading')
            $heading.Text | Should -BeExactly 'Startup Profiles'
            $heading.Parent.Children.Count | Should -Be 4
            $window.FindName('StatusText').Text | Should -BeExactly '1 profiles found. Select a profile and press Enter to start.'
            $window.FindName('PaneToggle').RaiseEvent(
                [System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            $navigation.Content.Children[1].IsVisible | Should -BeTrue
            $navigation.ToolTip | Should -BeExactly 'Select a startup profile to start.'
            foreach ($size in @(@(640, 480), @(480, 360))) {
                $window.Width = $size[0]
                $window.Height = $size[1]
                $window.UpdateLayout()
                $window.FindName('ProfileList').ActualHeight | Should -BeGreaterThan 0
                $window.FindName('StartButton').IsVisible | Should -BeTrue
            }
        } | Out-Null
    }

    It 'blocks closing and Escape until Start selects a profile' {
        $result = Invoke-ProfileWindowTest -Action {
            param ($window)
            $window.FindName('WindowHeading').Text | Should -Be 'OSDCloud WinPE'
            [System.Windows.Automation.AutomationProperties]::GetName($window.FindName('WindowHeading')) | Should -Be 'OSDCloud WinPE'
            $window.Title | Should -BeLike 'OSDCloud WinPE *'
            Should -Invoke Set-OSDCloudWinPEConsoleWindowState -Times 1 -Exactly -ParameterFilter { $State -eq 'Minimized' }
            Should -Invoke Set-OSDCloudWinPEConsoleWindowState -Times 0 -Exactly -ParameterFilter { $State -eq 'Restored' }
            $window.FindName('CancelButton') | Should -BeNullOrEmpty
            $window.FindName('TitleBarClose').Visibility | Should -Be 'Collapsed'
            $window.Close()
            $window.IsVisible | Should -BeTrue
            $source = [System.Windows.PresentationSource]::FromVisual($window)
            $key = [System.Windows.Input.KeyEventArgs]::new(
                [System.Windows.Input.Keyboard]::PrimaryDevice, $source, 0, [System.Windows.Input.Key]::Escape)
            $key.RoutedEvent = [System.Windows.Input.Keyboard]::PreviewKeyDownEvent
            $window.RaiseEvent($key)
            $key.Handled | Should -BeTrue
            $window.IsVisible | Should -BeTrue
            $window.FindName('StartButton').RaiseEvent(
                [System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            $window.IsVisible | Should -BeFalse
        }
        $result.Profile | Should -Be 'Synthetic profile'
        Should -Invoke Set-OSDCloudWinPEConsoleWindowState -Times 1 -Exactly -ParameterFilter { $State -eq 'Restored' }
    }

    It 'restores the console if opening the window fails' {
        Mock Set-OSDCloudWinPEConsoleWindowState {
            if ($State -eq 'Minimized') { throw 'Synthetic window preparation failure' }
        }
        $candidate = [pscustomobject]@{ Profile = 'Synthetic profile'; Path = 'X:\Synthetic\osdcloudwinpeprofile.json' }
        { Show-OSDCloudWinPEProfileWindow -Profiles @($candidate) } | Should -Throw '*Synthetic window preparation failure*'
        Should -Invoke Set-OSDCloudWinPEConsoleWindowState -Times 1 -Exactly -ParameterFilter { $State -eq 'Restored' }
    }

    It 'hides Wi-Fi unless it is available' {
        Invoke-ProfileWindowTest -TestMode -Action {
            param ($window)
            $window.FindName('WifiNavigationItem').Visibility | Should -Be 'Collapsed'
            $window.FindName('WifiPage').Visibility | Should -Be 'Collapsed'
        } | Out-Null
    }

    It 'opens on the Wi-Fi page when Wi-Fi is available and the device is offline' {
        Invoke-ProfileWindowTest -TestMode -WifiAvailable -Action {
            param ($window)
            $window.FindName('WifiNavigationItem').Visibility | Should -Be 'Visible'
            $window.FindName('WifiNavigationItem').IsSelected | Should -BeTrue
            $window.FindName('WifiPage').Visibility | Should -Be 'Visible'
            $window.FindName('StartButton').IsDefault | Should -BeFalse
            $window.FindName('WifiConnectButton').IsDefault | Should -BeTrue
        } | Out-Null
    }

    It 'reports when the selector first renders during startup' {
        Invoke-ProfileWindowTest -TestMode -MeasureStartup -Action {
            param ($window)
            $window.FindName('WindowHeading').Text | Should -Be 'OSDCloud WinPE'
        } | Out-Null

        Should -Invoke Write-OSDCloudWinPEStartupStatus -Times 1 -Exactly -ParameterFilter {
            $Status -eq 'PASS' -and $Stage -eq 'OSDCloud WinPE' -and $Message -like 'Profile selector ready (*s)'
        }
    }

    It 'still allows the inert test preview to close without selecting a profile' {
        Invoke-ProfileWindowTest -TestMode -Action {
            param ($window)
            $window.FindName('TitleBarClose').Visibility | Should -Be 'Visible'
            $window.Close()
            $window.IsVisible | Should -BeFalse
        } | Should -BeNullOrEmpty
        Should -Invoke Set-OSDCloudWinPEConsoleWindowState -Times 0 -Exactly
    }

    It 'shows connection and IP details and returns to the networks list' {
        Invoke-ProfileWindowTest -TestMode -WifiAvailable -Action {
            param ($window)
            $connectionStatus = $window.FindName('WifiConnectionStatusText')
            $window.FindName('WifiNetworkList').SelectedItem.Tag.SSID | Should -Be 'Nearby network'
            $connectionStatus.IsVisible | Should -BeTrue
            $connectionStatus.Text | Should -Be 'Connected to: Synthetic network'
            $details = $window.FindName('WifiDetailsText')
            $button = $window.FindName('WifiDetailsButton')
            $button.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))

            $details.Visibility | Should -Be 'Visible'
            $details.IsReadOnly | Should -BeTrue
            $details.Text | Should -BeLike '*SSID: Synthetic network*Signal: 99%*IPv4: 192.0.2.10*Gateway: 192.0.2.1*DNS: 192.0.2.53*'
            $window.FindName('WifiNetworkList').Visibility | Should -Be 'Collapsed'
            $window.FindName('WifiConnectButton').IsEnabled | Should -BeFalse
            $connectionStatus.IsVisible | Should -BeTrue
            $button.Content | Should -Be 'Networks'

            $button.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            $details.Visibility | Should -Be 'Collapsed'
            $window.FindName('WifiNetworkList').Visibility | Should -Be 'Visible'
            $window.FindName('WifiConnectButton').IsEnabled | Should -BeTrue
        } | Out-Null
    }

    It 'keeps the connected SSID visible if the network scan fails' {
        function Get-OSDCloudWinPEWifiNetwork { throw 'Synthetic scan failure' }
        Invoke-ProfileWindowTest -TestMode -WifiAvailable -Action {
            param ($window)
            $window.FindName('WifiConnectionStatusText').Text | Should -Be 'Connected to: Synthetic network'
            $window.FindName('WifiStatusText').Text | Should -BeLike '*Synthetic scan failure*'
        } | Out-Null
    }

    It 'reports disconnect in test mode without disconnecting the adapter' {
        Invoke-ProfileWindowTest -TestMode -WifiAvailable -Action {
            param ($window)
            $disconnect = $window.FindName('WifiDisconnectButton')
            $disconnect.IsEnabled | Should -BeTrue
            $disconnect.RaiseEvent([System.Windows.RoutedEventArgs]::new([System.Windows.Controls.Button]::ClickEvent))
            $window.FindName('WifiStatusText').Text | Should -BeLike 'Test mode: would disconnect Wi-Fi (Synthetic Wi-Fi).*'
            $disconnect.IsEnabled | Should -BeTrue
        } | Out-Null
    }

    It 'keeps details scrollable and actions reachable at the minimum window size' {
        Invoke-ProfileWindowTest -TestMode -WifiAvailable -Action {
            param ($window)
            $window.Width = 480
            $window.Height = 360
            $window.UpdateLayout()
            $scroller = $window.FindName('WifiPageScroller')
            $scroller.ScrollableHeight | Should -BeGreaterThan 0
            $details = $window.FindName('WifiDetailsButton')
            $details.BringIntoView()
            $window.UpdateLayout()
            $details.ActualWidth | Should -BeGreaterThan 0
            $details.ActualHeight | Should -BeGreaterThan 0
            $point = $details.TransformToAncestor($scroller).Transform([Windows.Point]::new(0, 0))
            $point.Y | Should -BeGreaterOrEqual 0
            ($point.Y + $details.ActualHeight) | Should -BeLessOrEqual $scroller.ActualHeight
        } | Out-Null
    }

    It 'refreshes connection details and disables disconnect after disconnecting' {
        $marker = (Join-Path $TestDrive 'disconnected.txt').Replace("'", "''")
        Set-Item Function:Disconnect-OSDCloudWinPEWifiNetwork -Value ([scriptblock]::Create(@"
param (`$InterfaceName)
if (`$InterfaceName -ne 'Synthetic Wi-Fi') { throw 'Unexpected interface' }
[IO.File]::WriteAllText('$marker', 'disconnected')
"@))
        Set-Item Function:Get-OSDCloudWinPEWifiConnection -Value ([scriptblock]::Create(@"
if ([IO.File]::Exists('$marker')) {
    [pscustomobject]@{ InterfaceNames = @(); ConnectedSSIDs = @(); ConnectionInformation = 'State: disconnected'; IPInformation = 'Media disconnected' }
}
else {
    [pscustomobject]@{ InterfaceNames = @('Synthetic Wi-Fi'); ConnectedSSIDs = @('Synthetic network'); ConnectionInformation = 'State: connected'; IPInformation = 'IPv4: 192.0.2.10' }
}
"@))
        Invoke-ProfileWindowTest -WifiAvailable -Disconnect -Action {
            param ($window)
            $window.FindName('WifiDisconnectButton').IsEnabled | Should -BeFalse
            $window.FindName('WifiConnectionStatusText').Text | Should -Be 'Not connected to Wi-Fi.'
            $window.FindName('WifiDetailsText').Text | Should -BeLike '*State: disconnected*Media disconnected*'
            $window.FindName('FooterStatusText').Text | Should -Be 'Wi-Fi disconnected.'
        } | Out-Null
        Test-Path -LiteralPath $marker | Should -BeTrue
    }
}
