function Show-OSDCloudWinPEPasswordDialog {
    <#
    .SYNOPSIS
        Requests a masked profile password

    .DESCRIPTION
        Shows a dark WPF PasswordBox dialog with OSDCloud WinPE's custom title bar.
        Creation requires confirmation;
        unlocking verifies the supplied authenticated profile token before closing.
        Incorrect passwords remain in the dialog for retry. Cancellation returns
        nothing, allowing the runtime caller to return to profile selection.
        Passwords are never converted into managed plaintext strings.

    .PARAMETER Owner
        Specifies an optional owning WPF window.

    .PARAMETER Title
        Specifies the dialog title.

    .PARAMETER ConfirmPassword
        Requires matching nonempty password and confirmation entries.

    .PARAMETER Token
        Specifies the profile access token to verify when unlocking.

    .EXAMPLE
        PS> $password = Show-OSDCloudWinPEPasswordDialog -ConfirmPassword

        Returns a confirmed SecureString owned by the caller, or nothing on cancel.

    .INPUTS
        None. This function does not accept pipeline input.

    .OUTPUTS
        System.Security.SecureString.

    .NOTES
        Author:  David Segura
        Company: Recast Software
        Version: 1.0.0
        Date:    2026-11-05
        The caller must dispose the returned SecureString.
    #>
    [CmdletBinding()]
    [OutputType([System.Security.SecureString])]
    param (
        [System.Windows.Window]$Owner,
        [string]$Title = 'OSDCloud WinPE Profile | Unlock',
        [switch]$ConfirmPassword,
        [string]$Token
    )

    $Error.Clear()
    Write-Verbose "[$(Get-Date -Format s)] [$($MyInvocation.MyCommand.Name)] Requesting profile password"
    Add-Type -AssemblyName PresentationFramework -ErrorAction Stop
    if ($Token) { $null = ConvertTo-OSDCloudWinPEProfileStringEnvelope -Token $Token }
    [xml]$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        xmlns:shell="clr-namespace:System.Windows.Shell;assembly=PresentationFramework"
        Width="440" SizeToContent="Height" ResizeMode="NoResize" WindowStartupLocation="CenterScreen"
        Background="#161F5B" Foreground="#F5F5F5" FontFamily="Segoe UI Variable Text, Segoe UI"
        FontSize="13" ShowInTaskbar="False" UseLayoutRounding="True" SnapsToDevicePixels="True"
        BorderBrush="#000000" BorderThickness="1" Topmost="True">
    <shell:WindowChrome.WindowChrome>
        <shell:WindowChrome CaptionHeight="48" GlassFrameThickness="0,0,0,1"
                            ResizeBorderThickness="0" UseAeroCaptionButtons="False"/>
    </shell:WindowChrome.WindowChrome>
    <Window.Resources>
        <SolidColorBrush x:Key="SidebarBrush" Color="#111949"/>
        <SolidColorBrush x:Key="ControlBrush" Color="#243475"/>
        <SolidColorBrush x:Key="BorderBrush" Color="#53639C"/>
        <SolidColorBrush x:Key="AccentBrush" Color="#31D1FF"/>
        <SolidColorBrush x:Key="HoverBrush" Color="#2D4088"/>
        <Style TargetType="Button">
            <Setter Property="Background" Value="{StaticResource ControlBrush}"/>
            <Setter Property="BorderBrush" Value="{StaticResource BorderBrush}"/>
            <Setter Property="Foreground" Value="#F5F5F5"/>
            <Setter Property="Padding" Value="12,8"/>
            <Setter Property="MinWidth" Value="96"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Border" Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="1" CornerRadius="4"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Border" Property="Background" Value="{StaticResource HoverBrush}"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Border" Property="BorderBrush" Value="{StaticResource AccentBrush}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style x:Key="TitleBarCloseButtonStyle" TargetType="Button">
            <Setter Property="Width" Value="46"/>
            <Setter Property="MinWidth" Value="46"/>
            <Setter Property="Height" Value="48"/>
            <Setter Property="Padding" Value="0"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="Foreground" Value="#F5F5F5"/>
            <Setter Property="BorderThickness" Value="0"/>
            <Setter Property="shell:WindowChrome.IsHitTestVisibleInChrome" Value="True"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="CaptionBorder" Background="{TemplateBinding Background}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="CaptionBorder" Property="Background" Value="#C42B1C"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="CaptionBorder" Property="Background" Value="#A82418"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="CaptionBorder" Property="BorderBrush" Value="{StaticResource AccentBrush}"/>
                                <Setter TargetName="CaptionBorder" Property="BorderThickness" Value="1"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
        <Style TargetType="PasswordBox">
            <Setter Property="Background" Value="{StaticResource ControlBrush}"/>
            <Setter Property="Foreground" Value="#F5F5F5"/>
            <Setter Property="BorderBrush" Value="{StaticResource BorderBrush}"/>
            <Setter Property="Padding" Value="8"/>
            <Setter Property="Margin" Value="0,6,0,12"/>
        </Style>
    </Window.Resources>
    <Grid>
        <Grid.RowDefinitions>
            <RowDefinition Height="48"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>
        <Grid Background="{StaticResource SidebarBrush}" AutomationProperties.Name="OSDCloud WinPE password title bar">
            <Grid.ColumnDefinitions><ColumnDefinition Width="*"/><ColumnDefinition Width="Auto"/></Grid.ColumnDefinitions>
            <TextBlock x:Name="WindowHeading" Margin="16,0" VerticalAlignment="Center"
                       FontSize="16" FontWeight="SemiBold" TextTrimming="CharacterEllipsis"/>
            <Button x:Name="TitleBarClose" Grid.Column="1" Style="{StaticResource TitleBarCloseButtonStyle}"
                    ToolTip="Cancel" AutomationProperties.Name="Cancel password entry">
                <TextBlock Text="&#xE8BB;" FontFamily="Segoe Fluent Icons, Segoe MDL2 Assets" FontSize="12"/>
            </Button>
        </Grid>
        <StackPanel Grid.Row="1" Margin="24">
            <TextBlock x:Name="PasswordInstructions" Text="Enter the password to start this OSDCloud WinPE profile." TextWrapping="Wrap" Margin="0,0,0,16"/>
            <TextBlock Text="Password"/>
            <PasswordBox x:Name="Password" AutomationProperties.Name="Profile password"/>
            <StackPanel x:Name="Confirmation">
                <TextBlock Text="Confirm password"/>
                <PasswordBox x:Name="ConfirmPassword" AutomationProperties.Name="Confirm profile password"/>
            </StackPanel>
            <TextBlock x:Name="PasswordError" Foreground="#FFCC80" TextWrapping="Wrap" Margin="0,0,0,12"/>
            <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                <Button x:Name="CancelPassword" Content="Cancel" IsCancel="True" Margin="0,0,8,0"
                        AutomationProperties.Name="Cancel password entry"/>
                <Button x:Name="AcceptPassword" Content="Unlock" IsDefault="True"
                        Background="{StaticResource AccentBrush}" Foreground="#161F5B"/>
            </StackPanel>
        </StackPanel>
    </Grid>
</Window>
'@
    $reader = [System.Xml.XmlNodeReader]::new($xaml)
    try { $dialog = [System.Windows.Markup.XamlReader]::Load($reader) }
    finally { $reader.Dispose() }
    $dialog.Title = $Title
    $dialog.FindName('WindowHeading').Text = $Title
    $dialog.FindName('TitleBarClose').Add_Click({ $dialog.DialogResult = $false })
    $dialog.FindName('CancelPassword').Add_Click({ $dialog.DialogResult = $false })
    if ($Owner) {
        $dialog.Owner = $Owner
        $dialog.WindowStartupLocation = 'CenterOwner'
        $dialog.Resources.MergedDictionaries.Add($Owner.Resources)
    }
    $dialog.MaxWidth = [System.Windows.SystemParameters]::WorkArea.Width
    $dialog.MaxHeight = [System.Windows.SystemParameters]::WorkArea.Height
    $passwordBox = $dialog.FindName('Password')
    $confirmationBox = $dialog.FindName('ConfirmPassword')
    $errorText = $dialog.FindName('PasswordError')
    $accept = $dialog.FindName('AcceptPassword')
    $dialog.FindName('Confirmation').Visibility = if ($ConfirmPassword) { 'Visible' } else { 'Collapsed' }
    if ($ConfirmPassword) {
        $dialog.FindName('PasswordInstructions').Text = 'Set the password required to start this profile in WinPE. Built-in profiles must be cloned before saving.'
        $accept.Content = 'Set Password'
    }
    else {
        foreach ($buttonName in @('CancelPassword', 'TitleBarClose')) {
            $button = $dialog.FindName($buttonName)
            $button.ToolTip = 'Return to OSDCloud WinPE profiles'
            [System.Windows.Automation.AutomationProperties]::SetName($button, 'Return to OSDCloud WinPE profiles')
        }
    }
    $state = @{ Password = $null }
    $accept.Add_Click({
        $first = $passwordBox.SecurePassword
        $second = $null
        $firstPointer = $secondPointer = [IntPtr]::Zero
        try {
            if ($first.Length -eq 0) { $errorText.Text = 'Enter a nonempty password.'; return }
            if ($ConfirmPassword) {
                $second = $confirmationBox.SecurePassword
                $different = $first.Length -bxor $second.Length
                if ($different -eq 0) {
                    $firstPointer = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($first)
                    $secondPointer = [System.Runtime.InteropServices.Marshal]::SecureStringToBSTR($second)
                    for ($index = 0; $index -lt $first.Length; $index++) {
                        $different = $different -bor (
                            [System.Runtime.InteropServices.Marshal]::ReadInt16($firstPointer, 2 * $index) -bxor
                            [System.Runtime.InteropServices.Marshal]::ReadInt16($secondPointer, 2 * $index))
                    }
                }
                if ($different -ne 0) { $errorText.Text = 'The passwords do not match.'; return }
            }
            if ($Token) {
                $value = Invoke-OSDCloudWinPEProfileStringCrypto -Token $Token -Password $first
                if ($value -cne 'OSDCloudWinPE profile access') { throw 'Invalid profile password token.' }
            }
            $state.Password = $first
            $dialog.DialogResult = $true
        }
        catch [System.Security.Cryptography.CryptographicException] {
            $errorText.Text = 'Incorrect password or modified profile token. Try again, or Cancel to return to profiles.'
            $passwordBox.Clear()
            [void]$passwordBox.Focus()
        }
        catch { $errorText.Text = $_.Exception.Message }
        finally {
            $value = $null
            if ($firstPointer -ne [IntPtr]::Zero) { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($firstPointer) }
            if ($secondPointer -ne [IntPtr]::Zero) { [System.Runtime.InteropServices.Marshal]::ZeroFreeBSTR($secondPointer) }
            if ($second) { $second.Dispose() }
            if ($null -eq $state.Password) { $first.Dispose() }
        }
    })
    $dialog.Add_ContentRendered({ [void]$passwordBox.Focus() })
    try {
        if ($dialog.ShowDialog() -eq $true) { return $state.Password }
    }
    finally {
        $passwordBox.Clear()
        $confirmationBox.Clear()
    }
}
