<#PSScriptInfo

.VERSION 1.0.0

.GUID c746ac52-9bd0-4ae0-9854-fc3ab9918821

.AUTHOR waresoft

.COMPANYNAME waresoft

.COPYRIGHT Licensed under the MIT License — Copyright (c) 2026 Danny Wareham (waresoft / 2civics)

.TAGS PowerShell PowerShell7 PwshHost EXE Wrapper InnoSetup Packaging GUI Windows ScriptBuilder

.LICENSEURI https://opensource.org/licenses/MIT

.PROJECTURI https://github.com/2civics/PwshHost-Studio

.RELEASENOTES
- Initial release of PwshHost Studio (run from PowerShell 5.1 or 7.x to build PowerShell 7.x .exe wrappers).
- Reads .VERSION verbatim and .GUID from #PSScriptInfo, populating the version box right away with safe fallbacks when either is missing.
- Keeps AppId consistent across builds so upgrades replace existing installs in place.
- Carries window and dialog icons through runtime execution so compiled builds do not fall back to the PowerShell icon.

#>

#Requires -Version 5.1

<#
.DESCRIPTION
    A PowerShell GUI for building PowerShell 7.x Windows .exe wrappers and Inno Setup installers without fighting CLI flags. You can run the studio from either PowerShell 5.1 or 7.x, and it reads .GUID and .VERSION from a source script's #PSScriptInfo header, keeps AppId steady across upgrades, and attaches multi-size icons.
#>

Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Xaml, System.Windows.Forms, System.Drawing

# Ensure STA apartment on both Windows PowerShell 5.1 and PowerShell 7.x
if ([System.Threading.Thread]::CurrentThread.GetApartmentState() -ne [System.Threading.ApartmentState]::STA) {
    $hostExe = if ($PSVersionTable.PSEdition -eq 'Core') {
        Join-Path $PSHOME 'pwsh.exe'
    }
    else {
        Join-Path $PSHOME 'powershell.exe'
    }
    if (-not (Test-Path -LiteralPath $hostExe -PathType Leaf)) {
        $hostExe = [System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName
    }
    if (-not [string]::IsNullOrWhiteSpace($PSCommandPath)) {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $hostExe
        $psi.Arguments = "-NoProfile -ExecutionPolicy Bypass -STA -File `"$PSCommandPath`""
        $psi.UseShellExecute = $false
        [void][System.Diagnostics.Process]::Start($psi)
        return
    }
}

# Windows 10/11 DWM Title Bar & Live Theme Manager (C# 5 for PS 5.1 + PS 7.x)
if (-not ([System.Management.Automation.PSTypeName]'PwshHostStudioFluent.ThemeManager').Type) {
    $wpfRefs = @(
        [System.Windows.Window].Assembly.Location,
        [System.Windows.Media.SolidColorBrush].Assembly.Location,
        [System.Windows.DependencyObject].Assembly.Location,
        [System.Windows.Markup.IUriContext].Assembly.Location,
        [System.ComponentModel.INotifyPropertyChanged].Assembly.Location,
        [System.ComponentModel.TypeConverter].Assembly.Location
    ) | Where-Object { -not [string]::IsNullOrWhiteSpace($_) } | Select-Object -Unique

    Add-Type -ReferencedAssemblies $wpfRefs -TypeDefinition @'
using System;
using System.ComponentModel;
using System.Runtime.InteropServices;
using System.Windows.Media;

namespace PwshHostStudioFluent {
    public static class NativeMethods {
        [DllImport("dwmapi.dll", PreserveSig = true)]
        public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int attrValue, int attrSize);

        public static void ApplyWindowChromeAttributes(IntPtr hwnd, bool darkMode) {
            if (hwnd == IntPtr.Zero) return;
            int useDark = darkMode ? 1 : 0;
            if (DwmSetWindowAttribute(hwnd, 20, ref useDark, sizeof(int)) != 0) {
                DwmSetWindowAttribute(hwnd, 19, ref useDark, sizeof(int));
            }
            int cornerPref = 2;
            DwmSetWindowAttribute(hwnd, 33, ref cornerPref, sizeof(int));
        }
    }

    public class ThemeManager : INotifyPropertyChanged {
        public event PropertyChangedEventHandler PropertyChanged;

        public SolidColorBrush WindowBrush { get; private set; }
        public SolidColorBrush BgCardBrush { get; private set; }
        public SolidColorBrush BgInputBrush { get; private set; }
        public SolidColorBrush BgInputDisabledBrush { get; private set; }
        public SolidColorBrush BgLogBrush { get; private set; }
        public SolidColorBrush BorderSubBrush { get; private set; }
        public SolidColorBrush BorderHoverBrush { get; private set; }
        public SolidColorBrush BorderDisabledBrush { get; private set; }
        public SolidColorBrush FgMainBrush { get; private set; }
        public SolidColorBrush FgMutedBrush { get; private set; }
        public SolidColorBrush FgDisabledBrush { get; private set; }
        public SolidColorBrush BtnBgBrush { get; private set; }
        public SolidColorBrush BtnHoverBrush { get; private set; }
        public SolidColorBrush BtnPressBrush { get; private set; }
        public SolidColorBrush BtnDisabledBgBrush { get; private set; }
        public SolidColorBrush AccentBrush { get; private set; }
        public SolidColorBrush AccentHoverBrush { get; private set; }
        public SolidColorBrush AccentPressBrush { get; private set; }
        public SolidColorBrush AccentTextBrush { get; private set; }
        public SolidColorBrush AccentDisabledBgBrush { get; private set; }
        public SolidColorBrush AccentDisabledBdBrush { get; private set; }
        public SolidColorBrush AccentDisabledFgBrush { get; private set; }
        public SolidColorBrush ScrollBgBrush { get; private set; }
        public SolidColorBrush ScrollThumbBrush { get; private set; }
        public SolidColorBrush ScrollThumbHoverBrush { get; private set; }
        public SolidColorBrush ToolTipBgBrush { get; private set; }
        public SolidColorBrush ToolTipBorderBrush { get; private set; }
        public SolidColorBrush BadgeOkBgBrush { get; private set; }
        public SolidColorBrush BadgeOkBdBrush { get; private set; }
        public SolidColorBrush BadgeOkFgBrush { get; private set; }
        public SolidColorBrush BadgeWarnBgBrush { get; private set; }
        public SolidColorBrush BadgeWarnBdBrush { get; private set; }
        public SolidColorBrush BadgeWarnFgBrush { get; private set; }
        public SolidColorBrush BadgeNeutralBgBrush { get; private set; }
        public SolidColorBrush BadgeNeutralBdBrush { get; private set; }
        public SolidColorBrush BadgeNeutralFgBrush { get; private set; }

        public ThemeManager() {
            Configure(true);
        }

        private static SolidColorBrush MakeBrush(string hex) {
            string h = hex.TrimStart('#');
            byte a = 255;
            int offset = 0;
            if (h.Length == 8) {
                a = Convert.ToByte(h.Substring(0, 2), 16);
                offset = 2;
            }
            byte r = Convert.ToByte(h.Substring(offset, 2), 16);
            byte g = Convert.ToByte(h.Substring(offset + 2, 2), 16);
            byte b = Convert.ToByte(h.Substring(offset + 4, 2), 16);
            SolidColorBrush brush = new SolidColorBrush(Color.FromArgb(a, r, g, b));
            brush.Freeze();
            return brush;
        }

        private void OnPropertyChanged(string name) {
            PropertyChangedEventHandler handler = PropertyChanged;
            if (handler != null) {
                handler(this, new PropertyChangedEventArgs(name));
            }
        }

        public void Configure(bool darkMode) {
            if (darkMode) {
                WindowBrush           = MakeBrush("#111318");
                BgCardBrush           = MakeBrush("#1A1E26");
                BgInputBrush          = MakeBrush("#141820");
                BgInputDisabledBrush  = MakeBrush("#161A22");
                BgLogBrush            = MakeBrush("#0E1116");
                BorderSubBrush        = MakeBrush("#2C3340");
                BorderHoverBrush      = MakeBrush("#455064");
                BorderDisabledBrush   = MakeBrush("#232833");
                FgMainBrush           = MakeBrush("#E6EDF3");
                FgMutedBrush          = MakeBrush("#94A0B4");
                FgDisabledBrush       = MakeBrush("#596375");
                BtnBgBrush            = MakeBrush("#242A36");
                BtnHoverBrush         = MakeBrush("#2F3747");
                BtnPressBrush         = MakeBrush("#1D222C");
                BtnDisabledBgBrush    = MakeBrush("#191D25");
                AccentBrush           = MakeBrush("#2563EB");
                AccentHoverBrush      = MakeBrush("#3B82F6");
                AccentPressBrush      = MakeBrush("#1D4ED8");
                AccentTextBrush       = MakeBrush("#FFFFFF");
                AccentDisabledBgBrush = MakeBrush("#1F2B42");
                AccentDisabledBdBrush = MakeBrush("#263552");
                AccentDisabledFgBrush = MakeBrush("#697894");
                ScrollBgBrush         = MakeBrush("#141820");
                ScrollThumbBrush      = MakeBrush("#343D4D");
                ScrollThumbHoverBrush = MakeBrush("#4B566B");
                ToolTipBgBrush        = MakeBrush("#242934");
                ToolTipBorderBrush    = MakeBrush("#3A4354");
                BadgeOkBgBrush        = MakeBrush("#122620");
                BadgeOkBdBrush        = MakeBrush("#1F4A3D");
                BadgeOkFgBrush        = MakeBrush("#6EE7B7");
                BadgeWarnBgBrush      = MakeBrush("#2B1719");
                BadgeWarnBdBrush      = MakeBrush("#5A282D");
                BadgeWarnFgBrush      = MakeBrush("#FCA5A5");
                BadgeNeutralBgBrush   = MakeBrush("#1D2430");
                BadgeNeutralBdBrush   = MakeBrush("#2E3748");
                BadgeNeutralFgBrush   = MakeBrush("#94A0B4");
            } else {
                WindowBrush           = MakeBrush("#F1F5F9");
                BgCardBrush           = MakeBrush("#FFFFFF");
                BgInputBrush          = MakeBrush("#F8FAFC");
                BgInputDisabledBrush  = MakeBrush("#E2E8F0");
                BgLogBrush            = MakeBrush("#F8FAFC");
                BorderSubBrush        = MakeBrush("#CBD5E1");
                BorderHoverBrush      = MakeBrush("#94A3B8");
                BorderDisabledBrush   = MakeBrush("#E2E8F0");
                FgMainBrush           = MakeBrush("#0F172A");
                FgMutedBrush          = MakeBrush("#475569");
                FgDisabledBrush       = MakeBrush("#94A3B8");
                BtnBgBrush            = MakeBrush("#FFFFFF");
                BtnHoverBrush         = MakeBrush("#F1F5F9");
                BtnPressBrush         = MakeBrush("#E2E8F0");
                BtnDisabledBgBrush    = MakeBrush("#F1F5F9");
                AccentBrush           = MakeBrush("#0284C7");
                AccentHoverBrush      = MakeBrush("#0369A1");
                AccentPressBrush      = MakeBrush("#075985");
                AccentTextBrush       = MakeBrush("#FFFFFF");
                AccentDisabledBgBrush = MakeBrush("#BAE6FD");
                AccentDisabledBdBrush = MakeBrush("#7DD3FC");
                AccentDisabledFgBrush = MakeBrush("#F0F9FF");
                ScrollBgBrush         = MakeBrush("#E2E8F0");
                ScrollThumbBrush      = MakeBrush("#94A3B8");
                ScrollThumbHoverBrush = MakeBrush("#64748B");
                ToolTipBgBrush        = MakeBrush("#FFFFFF");
                ToolTipBorderBrush    = MakeBrush("#CBD5E1");
                BadgeOkBgBrush        = MakeBrush("#DCFCE7");
                BadgeOkBdBrush        = MakeBrush("#86EFAC");
                BadgeOkFgBrush        = MakeBrush("#166534");
                BadgeWarnBgBrush      = MakeBrush("#FEE2E2");
                BadgeWarnBdBrush      = MakeBrush("#FCA5A5");
                BadgeWarnFgBrush      = MakeBrush("#991B1B");
                BadgeNeutralBgBrush   = MakeBrush("#E2E8F0");
                BadgeNeutralBdBrush   = MakeBrush("#CBD5E1");
                BadgeNeutralFgBrush   = MakeBrush("#475569");
            }
            OnPropertyChanged(string.Empty);
        }
    }
}
'@
}

# Pure-ASCII adaptive WPF XAML (data-bound to ThemeManager for live Auto/Dark/Light)
$themeAssemblyName = [PwshHostStudioFluent.ThemeManager].Assembly.GetName().Name

[xml]$xaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        xmlns:ss="clr-namespace:PwshHostStudioFluent;assembly=$themeAssemblyName"
        Title="PwshHost Studio - Embedded PowerShell 7 EXE Builder"
        Width="880" Height="825" MinWidth="780" MinHeight="720"
        WindowStartupLocation="CenterScreen"
        FontFamily="Segoe UI" FontSize="12.5"
        UseLayoutRounding="True" SnapsToDevicePixels="True">

    <Window.Resources>
        <ss:ThemeManager x:Key="Theme"/>

        <Style TargetType="ToolTip">
            <Setter Property="Background" Value="{Binding ToolTipBgBrush, Source={StaticResource Theme}}"/>
            <Setter Property="Foreground" Value="{Binding FgMainBrush, Source={StaticResource Theme}}"/>
            <Setter Property="BorderBrush" Value="{Binding ToolTipBorderBrush, Source={StaticResource Theme}}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="8,5"/>
        </Style>

        <Style TargetType="TextBlock">
            <Setter Property="Foreground" Value="{Binding FgMainBrush, Source={StaticResource Theme}}"/>
        </Style>

        <Style TargetType="TextBox">
            <Setter Property="Background" Value="{Binding BgInputBrush, Source={StaticResource Theme}}"/>
            <Setter Property="Foreground" Value="{Binding FgMainBrush, Source={StaticResource Theme}}"/>
            <Setter Property="CaretBrush" Value="{Binding AccentHoverBrush, Source={StaticResource Theme}}"/>
            <Setter Property="SelectionBrush" Value="{Binding AccentBrush, Source={StaticResource Theme}}"/>
            <Setter Property="BorderBrush" Value="{Binding BorderSubBrush, Source={StaticResource Theme}}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="8,4"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="TextBox">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="5">
                            <ScrollViewer x:Name="PART_ContentHost" Margin="0" VerticalAlignment="Stretch"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="{Binding BorderHoverBrush, Source={StaticResource Theme}}"/>
                            </Trigger>
                            <Trigger Property="IsKeyboardFocused" Value="True">
                                <Setter TargetName="Bd" Property="BorderBrush" Value="{Binding AccentHoverBrush, Source={StaticResource Theme}}"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Background" Value="{Binding BgInputDisabledBrush, Source={StaticResource Theme}}"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="{Binding BorderDisabledBrush, Source={StaticResource Theme}}"/>
                                <Setter Property="Foreground" Value="{Binding FgDisabledBrush, Source={StaticResource Theme}}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="DarkBtn" TargetType="Button">
            <Setter Property="Background" Value="{Binding BtnBgBrush, Source={StaticResource Theme}}"/>
            <Setter Property="Foreground" Value="{Binding FgMainBrush, Source={StaticResource Theme}}"/>
            <Setter Property="BorderBrush" Value="{Binding BorderSubBrush, Source={StaticResource Theme}}"/>
            <Setter Property="BorderThickness" Value="1"/>
            <Setter Property="Padding" Value="12,5"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="5"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="{Binding BtnHoverBrush, Source={StaticResource Theme}}"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="{Binding BorderHoverBrush, Source={StaticResource Theme}}"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="{Binding BtnPressBrush, Source={StaticResource Theme}}"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Background" Value="{Binding BtnDisabledBgBrush, Source={StaticResource Theme}}"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="{Binding BorderDisabledBrush, Source={StaticResource Theme}}"/>
                                <Setter Property="Foreground" Value="{Binding FgDisabledBrush, Source={StaticResource Theme}}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="PrimaryBtn" TargetType="Button" BasedOn="{StaticResource DarkBtn}">
            <Setter Property="Background" Value="{Binding AccentBrush, Source={StaticResource Theme}}"/>
            <Setter Property="Foreground" Value="{Binding AccentTextBrush, Source={StaticResource Theme}}"/>
            <Setter Property="BorderBrush" Value="{Binding AccentHoverBrush, Source={StaticResource Theme}}"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="Button">
                        <Border x:Name="Bd"
                                Background="{TemplateBinding Background}"
                                BorderBrush="{TemplateBinding BorderBrush}"
                                BorderThickness="{TemplateBinding BorderThickness}"
                                CornerRadius="5"
                                Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="{Binding AccentHoverBrush, Source={StaticResource Theme}}"/>
                            </Trigger>
                            <Trigger Property="IsPressed" Value="True">
                                <Setter TargetName="Bd" Property="Background" Value="{Binding AccentPressBrush, Source={StaticResource Theme}}"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Bd" Property="Background" Value="{Binding AccentDisabledBgBrush, Source={StaticResource Theme}}"/>
                                <Setter TargetName="Bd" Property="BorderBrush" Value="{Binding AccentDisabledBdBrush, Source={StaticResource Theme}}"/>
                                <Setter Property="Foreground" Value="{Binding AccentDisabledFgBrush, Source={StaticResource Theme}}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="PillRadio" TargetType="RadioButton">
            <Setter Property="Foreground" Value="{Binding FgMutedBrush, Source={StaticResource Theme}}"/>
            <Setter Property="Background" Value="Transparent"/>
            <Setter Property="FontSize" Value="11.5"/>
            <Setter Property="FontWeight" Value="SemiBold"/>
            <Setter Property="Padding" Value="10,4"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="RadioButton">
                        <Border x:Name="Bd" Background="{TemplateBinding Background}" CornerRadius="5" Padding="{TemplateBinding Padding}">
                            <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
                        </Border>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
            <Style.Triggers>
                <Trigger Property="IsChecked" Value="True">
                    <Setter Property="Background" Value="{Binding AccentBrush, Source={StaticResource Theme}}"/>
                    <Setter Property="Foreground" Value="{Binding AccentTextBrush, Source={StaticResource Theme}}"/>
                </Trigger>
                <MultiTrigger>
                    <MultiTrigger.Conditions>
                        <Condition Property="IsMouseOver" Value="True"/>
                        <Condition Property="IsChecked" Value="False"/>
                    </MultiTrigger.Conditions>
                    <Setter Property="Background" Value="{Binding BtnHoverBrush, Source={StaticResource Theme}}"/>
                    <Setter Property="Foreground" Value="{Binding FgMainBrush, Source={StaticResource Theme}}"/>
                </MultiTrigger>
            </Style.Triggers>
        </Style>

        <Style TargetType="CheckBox">
            <Setter Property="Foreground" Value="{Binding FgMainBrush, Source={StaticResource Theme}}"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="CheckBox">
                        <StackPanel Orientation="Horizontal" Background="Transparent">
                            <Border x:Name="Box" Width="16" Height="16" CornerRadius="3"
                                    Background="{Binding BgInputBrush, Source={StaticResource Theme}}"
                                    BorderBrush="{Binding BorderHoverBrush, Source={StaticResource Theme}}" BorderThickness="1"
                                    VerticalAlignment="Center">
                                <Path x:Name="CheckMark" Data="M 3 8 L 6.5 11.5 L 12.5 4.5"
                                      Stroke="{Binding AccentTextBrush, Source={StaticResource Theme}}" StrokeThickness="2"
                                      StrokeStartLineCap="Round" StrokeEndLineCap="Round"
                                      StrokeLineJoin="Round" Visibility="Collapsed"/>
                            </Border>
                            <ContentPresenter Margin="7,0,0,0" VerticalAlignment="Center"/>
                        </StackPanel>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="Box" Property="Background" Value="{Binding AccentBrush, Source={StaticResource Theme}}"/>
                                <Setter TargetName="Box" Property="BorderBrush" Value="{Binding AccentHoverBrush, Source={StaticResource Theme}}"/>
                                <Setter TargetName="CheckMark" Property="Visibility" Value="Visible"/>
                            </Trigger>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Box" Property="BorderBrush" Value="{Binding AccentHoverBrush, Source={StaticResource Theme}}"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter TargetName="Box" Property="Background" Value="{Binding BgInputDisabledBrush, Source={StaticResource Theme}}"/>
                                <Setter TargetName="Box" Property="BorderBrush" Value="{Binding BorderDisabledBrush, Source={StaticResource Theme}}"/>
                                <Setter Property="Foreground" Value="{Binding FgDisabledBrush, Source={StaticResource Theme}}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style x:Key="ManifestRadio" TargetType="RadioButton">
            <Setter Property="Foreground" Value="{Binding FgMainBrush, Source={StaticResource Theme}}"/>
            <Setter Property="VerticalContentAlignment" Value="Center"/>
            <Setter Property="Cursor" Value="Hand"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="RadioButton">
                        <StackPanel Orientation="Horizontal" Background="Transparent">
                            <Grid Width="16" Height="16" VerticalAlignment="Center">
                                <Ellipse x:Name="Ring" Fill="{Binding BgInputBrush, Source={StaticResource Theme}}"
                                         Stroke="{Binding BorderHoverBrush, Source={StaticResource Theme}}" StrokeThickness="1.2"/>
                                <Ellipse x:Name="Dot" Width="8" Height="8"
                                         Fill="{Binding AccentHoverBrush, Source={StaticResource Theme}}" Visibility="Collapsed"/>
                            </Grid>
                            <ContentPresenter Margin="7,0,0,0" VerticalAlignment="Center"/>
                        </StackPanel>
                        <ControlTemplate.Triggers>
                            <Trigger Property="IsChecked" Value="True">
                                <Setter TargetName="Ring" Property="Stroke" Value="{Binding AccentHoverBrush, Source={StaticResource Theme}}"/>
                                <Setter TargetName="Dot" Property="Visibility" Value="Visible"/>
                            </Trigger>
                            <Trigger Property="IsMouseOver" Value="True">
                                <Setter TargetName="Ring" Property="Stroke" Value="{Binding AccentHoverBrush, Source={StaticResource Theme}}"/>
                            </Trigger>
                            <Trigger Property="IsEnabled" Value="False">
                                <Setter Property="Foreground" Value="{Binding FgDisabledBrush, Source={StaticResource Theme}}"/>
                                <Setter TargetName="Ring" Property="Stroke" Value="{Binding BorderDisabledBrush, Source={StaticResource Theme}}"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>

        <Style TargetType="ScrollBar">
            <Setter Property="Background" Value="{Binding ScrollBgBrush, Source={StaticResource Theme}}"/>
            <Setter Property="Width" Value="10"/>
            <Setter Property="MinWidth" Value="10"/>
            <Setter Property="Template">
                <Setter.Value>
                    <ControlTemplate TargetType="ScrollBar">
                        <Grid Background="{TemplateBinding Background}">
                            <Track x:Name="PART_Track" IsDirectionReversed="True">
                                <Track.Thumb>
                                    <Thumb>
                                        <Thumb.Template>
                                            <ControlTemplate TargetType="Thumb">
                                                <Border x:Name="Th" Background="{Binding ScrollThumbBrush, Source={StaticResource Theme}}" CornerRadius="4" Margin="2"/>
                                                <ControlTemplate.Triggers>
                                                    <Trigger Property="IsMouseOver" Value="True">
                                                        <Setter TargetName="Th" Property="Background" Value="{Binding ScrollThumbHoverBrush, Source={StaticResource Theme}}"/>
                                                    </Trigger>
                                                </ControlTemplate.Triggers>
                                            </ControlTemplate>
                                        </Thumb.Template>
                                    </Thumb>
                                </Track.Thumb>
                            </Track>
                        </Grid>
                        <ControlTemplate.Triggers>
                            <Trigger Property="Orientation" Value="Horizontal">
                                <Setter Property="Height" Value="10"/>
                                <Setter Property="MinHeight" Value="10"/>
                                <Setter Property="Width" Value="Auto"/>
                                <Setter TargetName="PART_Track" Property="IsDirectionReversed" Value="False"/>
                            </Trigger>
                        </ControlTemplate.Triggers>
                    </ControlTemplate>
                </Setter.Value>
            </Setter>
        </Style>
    </Window.Resources>

    <Window.Background>
        <Binding Path="WindowBrush" Source="{StaticResource Theme}"/>
    </Window.Background>
    <Window.Foreground>
        <Binding Path="FgMainBrush" Source="{StaticResource Theme}"/>
    </Window.Foreground>

    <Grid Margin="16">
        <Grid.RowDefinitions>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="Auto"/>
            <RowDefinition Height="*"/>
            <RowDefinition Height="Auto"/>
        </Grid.RowDefinitions>

        <!-- Header -->
        <Grid Grid.Row="0" Margin="0,0,0,12">
            <Grid.ColumnDefinitions>
                <ColumnDefinition Width="*"/>
                <ColumnDefinition Width="Auto"/>
            </Grid.ColumnDefinitions>

            <StackPanel Grid.Column="0" VerticalAlignment="Center" Margin="0,0,14,0">
                <TextBlock Text="PwshHost Studio" FontSize="20" FontWeight="SemiBold"/>
                <TextBlock Text="Embeds your .ps1 inside a self-contained EXE and streams it in memory into PowerShell 7"
                           FontSize="12" Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}"
                           TextTrimming="CharacterEllipsis" Margin="0,2,0,0"/>
            </StackPanel>

            <StackPanel Grid.Column="1" VerticalAlignment="Center" HorizontalAlignment="Right">
                <!-- Row 1: Auto/Dark/Light Theme Toggle -->
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,0,0,6">
                    <Border Background="{Binding BgInputBrush, Source={StaticResource Theme}}"
                            BorderBrush="{Binding BorderSubBrush, Source={StaticResource Theme}}"
                            BorderThickness="1" CornerRadius="6" Padding="2">
                        <StackPanel Orientation="Horizontal">
                            <RadioButton x:Name="RbThemeAuto" Content="Auto" Style="{StaticResource PillRadio}" GroupName="ThemeGroup" IsChecked="True"/>
                            <RadioButton x:Name="RbThemeDark" Content="Dark" Style="{StaticResource PillRadio}" GroupName="ThemeGroup" Margin="2,0"/>
                            <RadioButton x:Name="RbThemeLight" Content="Light" Style="{StaticResource PillRadio}" GroupName="ThemeGroup"/>
                        </StackPanel>
                    </Border>
                </StackPanel>

                <!-- Row 2: Tool Status Badges -->
                <StackPanel Orientation="Horizontal" HorizontalAlignment="Right">
                    <Border x:Name="brdCscBadge"
                            Background="{Binding BadgeNeutralBgBrush, Source={StaticResource Theme}}"
                            BorderBrush="{Binding BadgeNeutralBdBrush, Source={StaticResource Theme}}"
                            BorderThickness="1" CornerRadius="12" Padding="10,3" Margin="0,0,6,0">
                        <TextBlock x:Name="txtCscBadge" Text="Checking csc.exe..." FontSize="11"
                                   Foreground="{Binding BadgeNeutralFgBrush, Source={StaticResource Theme}}"/>
                    </Border>
                    <Border x:Name="brdIsccBadge"
                            Background="{Binding BadgeNeutralBgBrush, Source={StaticResource Theme}}"
                            BorderBrush="{Binding BadgeNeutralBdBrush, Source={StaticResource Theme}}"
                            BorderThickness="1" CornerRadius="12" Padding="10,3">
                        <TextBlock x:Name="txtIsccBadge" Text="Checking ISCC..." FontSize="11"
                                   Foreground="{Binding BadgeNeutralFgBrush, Source={StaticResource Theme}}"/>
                    </Border>
                </StackPanel>
            </StackPanel>
        </Grid>

        <!-- Card 1: Script, EXE Name, Icon, License, README & Output -->
        <Border Grid.Row="1" Background="{Binding BgCardBrush, Source={StaticResource Theme}}"
                BorderBrush="{Binding BorderSubBrush, Source={StaticResource Theme}}" BorderThickness="1"
                CornerRadius="8" Padding="12" Margin="0,0,0,10">
            <Grid>
                <Grid.RowDefinitions>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                    <RowDefinition Height="Auto"/>
                </Grid.RowDefinitions>
                <Grid.ColumnDefinitions>
                    <ColumnDefinition Width="130"/>
                    <ColumnDefinition Width="*"/>
                    <ColumnDefinition Width="Auto"/>
                </Grid.ColumnDefinitions>

                <TextBlock Grid.Row="0" Grid.Column="0" Text="Source Script (.ps1)" VerticalAlignment="Center" Margin="0,0,0,7"/>
                <TextBox   Grid.Row="0" Grid.Column="1" x:Name="txtPs1Path" Margin="0,0,8,7"
                           ToolTip="Your .ps1 is GZip-compressed and embedded directly inside the compiled EXE (and optionally included in Setup)."/>
                <Button    Grid.Row="0" Grid.Column="2" x:Name="btnBrowsePs1" Style="{StaticResource DarkBtn}"
                           Content="Browse..." Width="150" Margin="0,0,0,7"/>

                <TextBlock Grid.Row="1" Grid.Column="0" Text="Output EXE Name" VerticalAlignment="Center" Margin="0,0,0,7"/>
                <StackPanel Grid.Row="1" Grid.Column="1" Grid.ColumnSpan="2" Orientation="Horizontal" Margin="0,0,0,7">
                    <TextBox x:Name="txtExeName" Width="320" Text="MyApp"/>
                    <TextBlock Text=".exe" VerticalAlignment="Center" Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}" Margin="7,0,0,0"/>
                </StackPanel>

                <TextBlock Grid.Row="2" Grid.Column="0" Text="App Icon (.ico)" VerticalAlignment="Center" Margin="0,0,0,7"/>
                <DockPanel Grid.Row="2" Grid.Column="1" Margin="0,0,8,7">
                    <Border DockPanel.Dock="Left" Width="28" Height="28" CornerRadius="4"
                            Background="{Binding BgInputBrush, Source={StaticResource Theme}}"
                            BorderBrush="{Binding BorderSubBrush, Source={StaticResource Theme}}"
                            BorderThickness="1" Margin="0,0,8,0">
                        <Image x:Name="imgIconPreview" Width="20" Height="20" Stretch="Uniform"/>
                    </Border>
                    <TextBox x:Name="txtIconPath" ToolTip="Optional .ico file embedded into the EXE, applied to app windows, and used as SetupIconFile."/>
                </DockPanel>
                <StackPanel Grid.Row="2" Grid.Column="2" Orientation="Horizontal" Margin="0,0,0,7">
                    <Button x:Name="btnBrowseIcon" Style="{StaticResource DarkBtn}" Content="Browse..." Width="88" Margin="0,0,6,0"/>
                    <Button x:Name="btnClearIcon" Style="{StaticResource DarkBtn}" Content="Clear" Width="56"/>
                </StackPanel>

                <TextBlock Grid.Row="3" Grid.Column="0" Text="License File" VerticalAlignment="Center" Margin="0,0,0,7"/>
                <TextBox   Grid.Row="3" Grid.Column="1" x:Name="txtLicensePath" Margin="0,0,8,7"
                           ToolTip="Optional LICENSE / LICENSE.txt / LICENSE.md / LICENSE.rtf (auto-detected from the .ps1 folder). Copied to {app} and optionally shown in Setup."/>
                <StackPanel Grid.Row="3" Grid.Column="2" Orientation="Horizontal" Margin="0,0,0,7">
                    <Button x:Name="btnBrowseLicense" Style="{StaticResource DarkBtn}" Content="Browse..." Width="88" Margin="0,0,6,0"/>
                    <Button x:Name="btnClearLicense" Style="{StaticResource DarkBtn}" Content="Clear" Width="56"/>
                </StackPanel>

                <TextBlock Grid.Row="4" Grid.Column="0" Text="README File" VerticalAlignment="Center" Margin="0,0,0,7"/>
                <TextBox   Grid.Row="4" Grid.Column="1" x:Name="txtReadmePath" Margin="0,0,8,7"
                           ToolTip="Optional README.md / README.txt (auto-detected from the .ps1 folder). Copied to {app} by the installer."/>
                <StackPanel Grid.Row="4" Grid.Column="2" Orientation="Horizontal" Margin="0,0,0,7">
                    <Button x:Name="btnBrowseReadme" Style="{StaticResource DarkBtn}" Content="Browse..." Width="88" Margin="0,0,6,0"/>
                    <Button x:Name="btnClearReadme" Style="{StaticResource DarkBtn}" Content="Clear" Width="56"/>
                </StackPanel>

                <TextBlock Grid.Row="5" Grid.Column="0" Text="Output Folder" VerticalAlignment="Center"/>
                <TextBox   Grid.Row="5" Grid.Column="1" x:Name="txtOutDir" Margin="0,0,8,0"/>
                <Button    Grid.Row="5" Grid.Column="2" x:Name="btnBrowseOut" Style="{StaticResource DarkBtn}"
                           Content="Browse..." Width="150"/>
            </Grid>
        </Border>

        <!-- Card 2: Options, Metadata & Installer -->
        <Border Grid.Row="2" Background="{Binding BgCardBrush, Source={StaticResource Theme}}"
                BorderBrush="{Binding BorderSubBrush, Source={StaticResource Theme}}" BorderThickness="1"
                CornerRadius="8" Padding="12" Margin="0,0,0,10">
            <StackPanel>
                <WrapPanel Margin="0,0,0,8">
                    <TextBlock Text="Windows Manifest:" VerticalAlignment="Center" Margin="0,0,12,0" FontWeight="SemiBold"/>
                    <RadioButton x:Name="rbAsInvoker" Style="{StaticResource ManifestRadio}" GroupName="Manifest" IsChecked="True" Margin="0,0,18,0"
                                 Content="asInvoker (no forced UAC; allows toggleable RunAs)"/>
                    <RadioButton x:Name="rbRequireAdmin" Style="{StaticResource ManifestRadio}" GroupName="Manifest"
                                 Content="requireAdministrator (always prompt UAC)"/>
                </WrapPanel>

                <CheckBox x:Name="chkHideConsole" IsChecked="True" Margin="0,0,0,10"
                          Content="Hide console window (GUI / WinExe - runs pwsh.exe with -WindowStyle Hidden and -STA)"/>

                <Grid Margin="0,0,0,10">
                    <Grid.RowDefinitions>
                        <RowDefinition Height="Auto"/>
                        <RowDefinition Height="Auto"/>
                    </Grid.RowDefinitions>
                    <Grid.ColumnDefinitions>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="2*"/>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="1.6*"/>
                        <ColumnDefinition Width="Auto"/>
                        <ColumnDefinition Width="110"/>
                    </Grid.ColumnDefinitions>
                    <TextBlock Grid.Row="0" Grid.Column="0" Text="Title:" VerticalAlignment="Center" Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}" Margin="0,0,7,7"/>
                    <TextBox   Grid.Row="0" Grid.Column="1" x:Name="txtAppTitle" Margin="0,0,14,7" ToolTip="Optional - shown in EXE Properties (Details tab) and Inno Setup"/>
                    <TextBlock Grid.Row="0" Grid.Column="2" Text="Publisher:" VerticalAlignment="Center" Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}" Margin="0,0,7,7"/>
                    <TextBox   Grid.Row="0" Grid.Column="3" x:Name="txtPublisher" Margin="0,0,14,7" ToolTip="Optional - CompanyName in EXE Properties and AppPublisher in Setup.iss"/>
                    <TextBlock Grid.Row="0" Grid.Column="4" Text="Version:" VerticalAlignment="Center" Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}" Margin="0,0,7,7"/>
                    <TextBox   Grid.Row="0" Grid.Column="5" x:Name="txtVersion" Text="1.0.0.0" Margin="0,0,0,7" ToolTip="1 to 4 numeric parts (e.g. 3.0.2 or 1.0.0.0) - auto-filled from .ps1 if present"/>

                    <TextBlock Grid.Row="1" Grid.Column="0" Text="Copyright:" VerticalAlignment="Center" Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}" Margin="0,0,7,0"/>
                    <TextBox   Grid.Row="1" Grid.Column="1" Grid.ColumnSpan="5" x:Name="txtCopyright"
                               ToolTip="Optional - AssemblyCopyright in EXE Properties (Details tab) and AppCopyright in Setup.iss (auto-filled from .ps1 if present)"/>
                </Grid>

                <Border Height="1" Background="{Binding BorderSubBrush, Source={StaticResource Theme}}" Margin="0,0,0,8"/>

                <CheckBox x:Name="chkGenIss" IsChecked="True" Margin="0,0,0,6"
                          Content="Generate per-user Inno Setup script (installer\Setup.iss) - checks/downloads/installs PowerShell 7 if missing"/>
                <CheckBox x:Name="chkIncludePs1" IsChecked="True" Margin="22,0,0,6"
                          Content="Include source .ps1 script in installer ({app}) for open-source distribution"/>
                <CheckBox x:Name="chkLicensePrompt" IsChecked="True" Margin="22,0,0,6"
                          Content="Show License Agreement page during setup (LicenseFile) in addition to copying LICENSE to {app}"/>
                <CheckBox x:Name="chkCompileIss" IsChecked="False"
                          Content="Compile installer\Setup.iss automatically with ISCC.exe (if Inno Setup is installed)"/>
            </StackPanel>
        </Border>

        <!-- Build Log -->
        <Border Grid.Row="3" Background="{Binding BgCardBrush, Source={StaticResource Theme}}"
                BorderBrush="{Binding BorderSubBrush, Source={StaticResource Theme}}" BorderThickness="1"
                CornerRadius="8" Padding="10" Margin="0,0,0,10">
            <DockPanel>
                <DockPanel DockPanel.Dock="Top" Margin="0,0,0,5">
                    <TextBlock DockPanel.Dock="Right" x:Name="txtBuildState" Text="Idle"
                               FontSize="11.5" Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}"/>
                    <TextBlock Text="Build Log" FontWeight="SemiBold" FontSize="12"/>
                </DockPanel>
                <TextBox x:Name="txtLog" IsReadOnly="True" TextWrapping="Wrap"
                         AcceptsReturn="True" VerticalScrollBarVisibility="Auto"
                         VerticalContentAlignment="Top"
                         FontFamily="Consolas" FontSize="11.5"
                         Background="{Binding BgLogBrush, Source={StaticResource Theme}}"
                         BorderBrush="{Binding BorderSubBrush, Source={StaticResource Theme}}" Padding="10,8"/>
            </DockPanel>
        </Border>

        <!-- Action Bar -->
        <DockPanel Grid.Row="4">
            <StackPanel DockPanel.Dock="Left" Orientation="Horizontal">
                <Button x:Name="btnOpenOut" Style="{StaticResource DarkBtn}" Content="Open Output Folder" Margin="0,0,8,0"/>
                <Button x:Name="btnClearLog" Style="{StaticResource DarkBtn}" Content="Clear Log"/>
            </StackPanel>
            <StackPanel DockPanel.Dock="Right" Orientation="Horizontal" HorizontalAlignment="Right">
                <Button x:Name="btnGenerateOnly" Style="{StaticResource DarkBtn}" Content="Generate Source Only"
                        Padding="14,6" Margin="0,0,8,0"/>
                <Button x:Name="btnBuildExe" Style="{StaticResource PrimaryBtn}" Content="Build Embedded .EXE"
                        Padding="18,6"/>
            </StackPanel>
        </DockPanel>
    </Grid>
</Window>
"@

# Load XAML
$reader = [System.Xml.XmlNodeReader]::new($xaml)
$window = [Windows.Markup.XamlReader]::Load($reader)
$themeMgr = $window.Resources['Theme']

# Bind controls
$rbThemeAuto      = $window.FindName('RbThemeAuto')
$rbThemeDark      = $window.FindName('RbThemeDark')
$rbThemeLight     = $window.FindName('RbThemeLight')
$brdCscBadge      = $window.FindName('brdCscBadge')
$txtCscBadge      = $window.FindName('txtCscBadge')
$brdIsccBadge     = $window.FindName('brdIsccBadge')
$txtIsccBadge     = $window.FindName('txtIsccBadge')
$txtPs1Path       = $window.FindName('txtPs1Path')
$btnBrowsePs1     = $window.FindName('btnBrowsePs1')
$txtExeName       = $window.FindName('txtExeName')
$imgIconPreview   = $window.FindName('imgIconPreview')
$txtIconPath      = $window.FindName('txtIconPath')
$btnBrowseIcon    = $window.FindName('btnBrowseIcon')
$btnClearIcon     = $window.FindName('btnClearIcon')
$txtLicensePath   = $window.FindName('txtLicensePath')
$btnBrowseLicense = $window.FindName('btnBrowseLicense')
$btnClearLicense  = $window.FindName('btnClearLicense')
$txtReadmePath    = $window.FindName('txtReadmePath')
$btnBrowseReadme  = $window.FindName('btnBrowseReadme')
$btnClearReadme   = $window.FindName('btnClearReadme')
$txtOutDir        = $window.FindName('txtOutDir')
$btnBrowseOut     = $window.FindName('btnBrowseOut')
$rbAsInvoker      = $window.FindName('rbAsInvoker')
$rbRequireAdmin   = $window.FindName('rbRequireAdmin')
$chkHideConsole   = $window.FindName('chkHideConsole')
$txtAppTitle      = $window.FindName('txtAppTitle')
$txtPublisher     = $window.FindName('txtPublisher')
$txtVersion       = $window.FindName('txtVersion')
$txtCopyright     = $window.FindName('txtCopyright')
$chkGenIss        = $window.FindName('chkGenIss')
$chkIncludePs1    = $window.FindName('chkIncludePs1')
$chkLicensePrompt = $window.FindName('chkLicensePrompt')
$chkCompileIss    = $window.FindName('chkCompileIss')
$txtBuildState    = $window.FindName('txtBuildState')
$txtLog           = $window.FindName('txtLog')
$btnOpenOut       = $window.FindName('btnOpenOut')
$btnClearLog      = $window.FindName('btnClearLog')
$btnGenerateOnly  = $window.FindName('btnGenerateOnly')
$btnBuildExe      = $window.FindName('btnBuildExe')

# State
$script:CscExe               = $null
$script:IsccExe              = $null
$script:IsccMajor            = 0
$script:ToolsChecked         = $false
$script:LastOutRoot          = $null
$script:LastLoadedPs1Path    = $null
$script:DetectedPs1Guid      = $null
$script:DetectedPs1Version   = $null
$script:DetectedPs1Copyright = $null
$script:DetectedPs1License   = $null
$script:DetectedPs1Readme    = $null
$script:LastAutoSetVersion   = $null
$script:LastAutoSetCopyright = $null
$script:LastAutoSetLicense   = $null
$script:LastAutoSetReadme    = $null
$script:CurrentThemeMode     = 'Auto'
$script:Utf8NoBom            = New-Object System.Text.UTF8Encoding($false)
$script:Utf8WithBom          = New-Object System.Text.UTF8Encoding($true)

$txtOutDir.Text = Join-Path ([Environment]::GetFolderPath('Desktop')) 'PwshHost-Output'

function Get-WindowsIsDarkMode {
    try {
        $regPath = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize'
        $val = Get-ItemPropertyValue -Path $regPath -Name 'AppsUseLightTheme' -ErrorAction Stop
        return ($val -eq 0)
    }
    catch {
        return $true
    }
}

function Resolve-UseDarkMode {
    param([string]$Mode)
    switch ($Mode) {
        'Dark'  { return $true }
        'Light' { return $false }
        default { return (Get-WindowsIsDarkMode) }
    }
}

function Update-ToolBadges {
    if (-not $script:ToolsChecked) { return }

    if ($script:CscExe) {
        $txtCscBadge.Text = 'csc.exe ready'
        $txtCscBadge.Foreground  = $themeMgr.BadgeOkFgBrush
        $brdCscBadge.Background  = $themeMgr.BadgeOkBgBrush
        $brdCscBadge.BorderBrush = $themeMgr.BadgeOkBdBrush
    }
    else {
        $txtCscBadge.Text = 'csc.exe not found'
        $txtCscBadge.Foreground  = $themeMgr.BadgeWarnFgBrush
        $brdCscBadge.Background  = $themeMgr.BadgeWarnBgBrush
        $brdCscBadge.BorderBrush = $themeMgr.BadgeWarnBdBrush
    }

    if ($script:IsccExe) {
        $txtIsccBadge.Text = if ($script:IsccMajor -gt 0) { "Inno Setup $($script:IsccMajor) ready" } else { 'Inno Setup ready' }
        $txtIsccBadge.ToolTip = $script:IsccExe
        $txtIsccBadge.Foreground  = $themeMgr.BadgeOkFgBrush
        $brdIsccBadge.Background  = $themeMgr.BadgeOkBgBrush
        $brdIsccBadge.BorderBrush = $themeMgr.BadgeOkBdBrush
    }
    else {
        $txtIsccBadge.Text = 'ISCC not installed'
        $txtIsccBadge.ToolTip = $null
        $txtIsccBadge.Foreground  = $themeMgr.BadgeNeutralFgBrush
        $brdIsccBadge.Background  = $themeMgr.BadgeNeutralBgBrush
        $brdIsccBadge.BorderBrush = $themeMgr.BadgeNeutralBdBrush
    }
}

function Apply-ActiveTheme {
    $useDark = Resolve-UseDarkMode -Mode $script:CurrentThemeMode
    $themeMgr.Configure($useDark)
    $window.Background = $themeMgr.WindowBrush
    $hwnd = ([System.Windows.Interop.WindowInteropHelper]::new($window)).Handle
    if ($hwnd -ne [IntPtr]::Zero) {
        [PwshHostStudioFluent.NativeMethods]::ApplyWindowChromeAttributes($hwnd, $useDark)
    }
    Update-ToolBadges
}

function Write-Log {
    param([string]$Message)
    $txtLog.AppendText("$Message`r`n")
    $txtLog.ScrollToEnd()
}

function ConvertTo-SafeExeName {
    param([string]$Name)
    $clean = $Name.Trim()
    if ($clean.EndsWith('.exe', [StringComparison]::OrdinalIgnoreCase)) {
        $clean = $clean.Substring(0, $clean.Length - 4)
    }
    foreach ($c in [IO.Path]::GetInvalidFileNameChars()) {
        $clean = $clean.Replace([string]$c, '')
    }
    if ([string]::IsNullOrWhiteSpace($clean)) { $clean = 'MyApp' }
    return $clean.Trim()
}

function ConvertTo-CSharpLiteral {
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    return $Text.Replace('\', '\\').Replace('"', '\"').Replace("`r", '').Replace("`n", ' ')
}

function ConvertTo-NormalizedVersion {
    param([string]$Raw)
    if ([string]::IsNullOrWhiteSpace($Raw)) { return $null }
    $v = $Raw.Trim()
    if ($v -notmatch '^\d+(\.\d+){0,3}$') { return $null }
    $parts = New-Object System.Collections.Generic.List[string]
    foreach ($p in ($v -split '\.')) { [void]$parts.Add($p) }
    while ($parts.Count -lt 4) { [void]$parts.Add('0') }
    return ($parts -join '.')
}

function Find-NearbyLicenseFile {
    param([string]$Ps1Path)
    if ([string]::IsNullOrWhiteSpace($Ps1Path)) { return $null }
    $dir = Split-Path -Parent $Ps1Path
    if ([string]::IsNullOrWhiteSpace($dir) -or -not (Test-Path -LiteralPath $dir -PathType Container)) {
        return $null
    }
    foreach ($name in @(
        'LICENSE', 'LICENSE.txt', 'LICENSE.md', 'LICENSE.rtf',
        'LICENCE', 'LICENCE.txt', 'LICENCE.md', 'LICENCE.rtf'
    )) {
        $candidate = Join-Path $dir $name
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return $candidate
        }
    }
    return $null
}

function Find-NearbyReadmeFile {
    param([string]$Ps1Path)
    if ([string]::IsNullOrWhiteSpace($Ps1Path)) { return $null }
    $dir = Split-Path -Parent $Ps1Path
    if ([string]::IsNullOrWhiteSpace($dir) -or -not (Test-Path -LiteralPath $dir -PathType Container)) {
        return $null
    }
    foreach ($name in @('README.md', 'README.txt', 'README.rst', 'README')) {
        $candidate = Join-Path $dir $name
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return $candidate
        }
    }
    return $null
}

function Get-Ps1Metadata {
    param([string]$Path)

    $result = [PSCustomObject]@{
        Guid              = $null
        Version           = $null
        NormalizedVersion = $null
        Copyright         = $null
        LicenseFile       = $null
        ReadmeFile        = $null
    }

    if ([string]::IsNullOrWhiteSpace($Path) -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return $result
    }

    $sr = New-Object System.IO.StreamReader($Path, [System.Text.Encoding]::UTF8, $true)
    try {
        $text = $sr.ReadToEnd()
    }
    finally {
        $sr.Dispose()
    }

    # 1. Extract GUID (priority: PSScriptInfo .GUID -> variable -> comment -> key=value -> any GUID in script)
    $guidPatterns = @(
        '(?im)^\s*\.GUID\s+\{?([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\}?',
        '(?im)^\s*\$(?:(?:script|global|local|private):)?(?:App|Script|Installer|Product|Setup)?(?:Guid|AppId|Id)\s*=\s*(?:\[guid\]\s*)?[''"]?\{?([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\}?[''"]?',
        '(?im)^\s*#\s*(?:App|Script|Installer|Product|Setup)?(?:Guid|AppId)\s*[:=]\s*\{?([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\}?',
        '(?im)^\s*(?:App|Script|Installer|Product|Setup)?(?:Guid|AppId)\s*=\s*[''"]?\{?([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\}?[''"]?',
        '(?i)\b([0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12})\b'
    )

    foreach ($pattern in $guidPatterns) {
        $m = [regex]::Match($text, $pattern)
        if ($m.Success) {
            $parsed = [Guid]::Empty
            if ([Guid]::TryParse($m.Groups[1].Value, [ref]$parsed)) {
                $result.Guid = $parsed.ToString('D').ToUpperInvariant()
                break
            }
        }
    }

    # 2. Extract exact Version (priority: PSScriptInfo .VERSION -> variable -> comment -> key=value)
    #    Avoids false matches such as "#Requires -Version 5.1"
    $versionPatterns = @(
        '(?im)^\s*\.VERSION\s+v?(\d+(?:\.\d+){0,3})(?:-[0-9A-Za-z.-]+)?\b',
        '(?im)^\s*\$(?:(?:script|global|local|private):)?(?:App|Script|Product|File|Installer|Current)?Version\s*=\s*(?:\[version\]\s*)?[''"]v?(\d+(?:\.\d+){0,3})(?:-[0-9A-Za-z.-]+)?[''"]',
        '(?im)^\s*#\s*(?:App|Script|Product|File|Installer)?Version\s*[:=]\s*v?(\d+(?:\.\d+){1,3})(?:-[0-9A-Za-z.-]+)?\b',
        '(?im)^\s*(?:App|Script|Product|File|Installer)?Version\s*=\s*[''"]v?(\d+(?:\.\d+){1,3})(?:-[0-9A-Za-z.-]+)?[''"]'
    )

    foreach ($pattern in $versionPatterns) {
        $m = [regex]::Match($text, $pattern)
        if ($m.Success) {
            $exact = $m.Groups[1].Value.Trim()
            $norm  = ConvertTo-NormalizedVersion -Raw $exact
            if ($norm) {
                $result.Version           = $exact
                $result.NormalizedVersion = $norm
                break
            }
        }
    }

    # 3. Extract Copyright (priority: PSScriptInfo .COPYRIGHT -> variable -> comment -> key=value)
    $copyrightPatterns = @(
        '(?im)^\s*\.COPYRIGHT\s+(\S.*?)\s*$',
        '(?im)^\s*\$(?:(?:script|global|local|private):)?(?:App|Legal|Script|Product|File)?Copyright\s*=\s*[''"]([^''"\r\n]+)[''"]',
        '(?im)^\s*#\s*(?:App|Legal|Script|Product|File)?Copyright\s*[:=]\s*(\S.*?)\s*$',
        '(?im)^\s*#\s*(Copyright\s+(?:\(c\)|\u00A9|\d{4})\S*.*?)\s*$',
        '(?im)^\s*(?:App|Legal|Script|Product|File)?Copyright\s*=\s*[''"]([^''"\r\n]+)[''"]'
    )

    foreach ($pattern in $copyrightPatterns) {
        $m = [regex]::Match($text, $pattern)
        if ($m.Success) {
            $copy = $m.Groups[1].Value.Trim()
            if (-not [string]::IsNullOrWhiteSpace($copy)) {
                $result.Copyright = $copy
                break
            }
        }
    }

    # 4. Detect nearby LICENSE and README files in the same directory as the .ps1
    $result.LicenseFile = Find-NearbyLicenseFile -Ps1Path $Path
    $result.ReadmeFile  = Find-NearbyReadmeFile -Ps1Path $Path

    return $result
}

function Sync-Ps1Metadata {
    param(
        [string]$Path,
        [switch]$ForceFields,
        [switch]$LogDetection
    )

    $trimmed = if ($null -eq $Path) { '' } else { $Path.Trim() }
    if ([string]::IsNullOrWhiteSpace($trimmed) -or -not (Test-Path -LiteralPath $trimmed -PathType Leaf)) {
        $script:DetectedPs1Guid      = $null
        $script:DetectedPs1Version   = $null
        $script:DetectedPs1Copyright = $null
        $script:DetectedPs1License   = $null
        $script:DetectedPs1Readme    = $null
        return
    }

    $isNewFile = ($script:LastLoadedPs1Path -ne $trimmed)
    if ($isNewFile) {
        $script:LastAutoSetLicense = $null
        $script:LastAutoSetReadme  = $null
    }

    $meta = Get-Ps1Metadata -Path $trimmed
    $script:DetectedPs1Guid      = $meta.Guid
    $script:DetectedPs1Version   = $meta.Version
    $script:DetectedPs1Copyright = $meta.Copyright
    $script:DetectedPs1License   = $meta.LicenseFile
    $script:DetectedPs1Readme    = $meta.ReadmeFile

    # Sync Version field
    $currentVer = $txtVersion.Text.Trim()
    $canUpdateVersion = $ForceFields -or
                        $isNewFile -or
                        [string]::IsNullOrWhiteSpace($currentVer) -or
                        ($currentVer -eq $script:LastAutoSetVersion) -or
                        ($currentVer -eq '1.0.0.0')

    if ($meta.Version) {
        if ($canUpdateVersion) {
            $txtVersion.Text = $meta.Version
            $script:LastAutoSetVersion = $meta.Version
        }
    }
    elseif ($isNewFile -and ($currentVer -eq $script:LastAutoSetVersion)) {
        $txtVersion.Text = '1.0.0.0'
        $script:LastAutoSetVersion = $null
    }

    # Sync Copyright field
    $currentCopy = $txtCopyright.Text.Trim()
    $canUpdateCopy = $ForceFields -or
                     $isNewFile -or
                     [string]::IsNullOrWhiteSpace($currentCopy) -or
                     ($currentCopy -eq $script:LastAutoSetCopyright)

    if ($meta.Copyright) {
        if ($canUpdateCopy) {
            $txtCopyright.Text = $meta.Copyright
            $script:LastAutoSetCopyright = $meta.Copyright
        }
    }
    elseif ($isNewFile -and ($currentCopy -eq $script:LastAutoSetCopyright)) {
        $txtCopyright.Text = ''
        $script:LastAutoSetCopyright = $null
    }

    # Sync License file field (unless user explicitly cleared it for this .ps1)
    $currentLic = $txtLicensePath.Text.Trim()
    $licWasCleared = ($script:LastAutoSetLicense -eq '__CLEARED__')
    $canUpdateLic = (-not $licWasCleared) -and (
                        $ForceFields -or
                        $isNewFile -or
                        [string]::IsNullOrWhiteSpace($currentLic) -or
                        ($currentLic -eq $script:LastAutoSetLicense)
                    )

    if ($meta.LicenseFile) {
        if ($canUpdateLic) {
            $txtLicensePath.Text = $meta.LicenseFile
            $script:LastAutoSetLicense = $meta.LicenseFile
        }
    }
    elseif ($isNewFile -and ($currentLic -eq $script:LastAutoSetLicense)) {
        $txtLicensePath.Text = ''
        $script:LastAutoSetLicense = $null
    }

    # Sync README file field (unless user explicitly cleared it for this .ps1)
    $currentReadme = $txtReadmePath.Text.Trim()
    $readmeWasCleared = ($script:LastAutoSetReadme -eq '__CLEARED__')
    $canUpdateReadme = (-not $readmeWasCleared) -and (
                           $ForceFields -or
                           $isNewFile -or
                           [string]::IsNullOrWhiteSpace($currentReadme) -or
                           ($currentReadme -eq $script:LastAutoSetReadme)
                       )

    if ($meta.ReadmeFile) {
        if ($canUpdateReadme) {
            $txtReadmePath.Text = $meta.ReadmeFile
            $script:LastAutoSetReadme = $meta.ReadmeFile
        }
    }
    elseif ($isNewFile -and ($currentReadme -eq $script:LastAutoSetReadme)) {
        $txtReadmePath.Text = ''
        $script:LastAutoSetReadme = $null
    }

    $script:LastLoadedPs1Path = $trimmed

    if ($LogDetection) {
        if ($meta.Guid) {
            Write-Log "Detected GUID from .ps1     : {$($meta.Guid)}"
        }
        else {
            Write-Log "Detected GUID from .ps1     : (none found; a new GUID will be generated on build)"
        }
        if ($meta.Version) {
            Write-Log "Detected Version from .ps1  : $($meta.Version)"
        }
        else {
            Write-Log "Detected Version from .ps1  : (none found; using $($txtVersion.Text.Trim()))"
        }
        if ($meta.Copyright) {
            Write-Log "Detected Copyright from .ps1: $($meta.Copyright)"
        }
        else {
            Write-Log "Detected Copyright from .ps1: (none found)"
        }
        if ($meta.LicenseFile) {
            Write-Log "Detected License in folder  : $($meta.LicenseFile)"
        }
        if ($meta.ReadmeFile) {
            Write-Log "Detected README in folder   : $($meta.ReadmeFile)"
        }
    }
}

function Find-BuildTools {
    # Built-in .NET Framework 4.x C# compiler
    $cscCandidates = @(
        (Join-Path $env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'),
        (Join-Path $env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe')
    )
    $script:CscExe = $null
    foreach ($c in $cscCandidates) {
        if (Test-Path -LiteralPath $c -PathType Leaf) {
            $script:CscExe = $c
            break
        }
    }

    # Detect Inno Setup compiler (ISCC.exe) across v5/v6/v7, custom paths, and PATH
    $foundIscc = New-Object System.Collections.Generic.List[string]
    $seenIscc = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)

    $addIscc = {
        param([string]$Candidate)
        if ([string]::IsNullOrWhiteSpace($Candidate)) { return }
        $trimmed = $Candidate.Trim().Trim('"')
        if ($trimmed -and (Test-Path -LiteralPath $trimmed -PathType Leaf) -and $seenIscc.Add($trimmed)) {
            [void]$foundIscc.Add($trimmed)
        }
    }

    # 1. Registry Uninstall entries (handles any version and custom install directory)
    $uninstallRoots = @(
        'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall',
        'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'
    )
    foreach ($root in $uninstallRoots) {
        if (-not (Test-Path -LiteralPath $root)) { continue }
        Get-ChildItem -LiteralPath $root -ErrorAction SilentlyContinue | ForEach-Object {
            $props = Get-ItemProperty -LiteralPath $_.PSPath -ErrorAction SilentlyContinue
            if (-not $props) { return }
            $dispProp = $props.PSObject.Properties['DisplayName']
            $dispName = if ($dispProp) { [string]$dispProp.Value } else { '' }
            if (($_.PSChildName -notlike 'Inno Setup*') -and ($dispName -notlike 'Inno Setup*')) { return }
            foreach ($valName in @('InstallLocation', 'Inno Setup: App Path')) {
                $valProp = $props.PSObject.Properties[$valName]
                if ($valProp) {
                    $loc = [string]$valProp.Value
                    if (-not [string]::IsNullOrWhiteSpace($loc)) {
                        & $addIscc (Join-Path ($loc.Trim().Trim('"')) 'ISCC.exe')
                    }
                }
            }
        }
    }

    # 2. .iss file association command (catches non-standard Uninstall keys)
    foreach ($assocKey in @(
        'Registry::HKEY_CLASSES_ROOT\InnoSetupScriptFile\shell\compile\command',
        'Registry::HKEY_CLASSES_ROOT\InnoSetupScriptFile\shell\open\command'
    )) {
        if (-not (Test-Path -LiteralPath $assocKey)) { continue }
        $keyItem = Get-Item -LiteralPath $assocKey -ErrorAction SilentlyContinue
        $cmdVal = if ($keyItem) { [string]$keyItem.GetValue('') } else { '' }
        if ($cmdVal -and ($cmdVal -match '^"([^"]+\.exe)"' -or $cmdVal -match '^([^"\s]+\.exe)')) {
            $assocDir = Split-Path -Parent $Matches[1]
            if ($assocDir) {
                & $addIscc (Join-Path $assocDir 'ISCC.exe')
            }
        }
    }

    # 3. Standard install folders (all-users 64-bit, 32-bit, per-user, Scoop)
    $baseDirs = @()
    if ($env:ProgramW6432)        { $baseDirs += $env:ProgramW6432 }
    if ($env:ProgramFiles)        { $baseDirs += $env:ProgramFiles }
    if (${env:ProgramFiles(x86)}) { $baseDirs += ${env:ProgramFiles(x86)} }
    if ($env:LOCALAPPDATA)        { $baseDirs += (Join-Path $env:LOCALAPPDATA 'Programs') }
    foreach ($base in ($baseDirs | Select-Object -Unique)) {
        if (-not (Test-Path -LiteralPath $base -PathType Container)) { continue }
        & $addIscc (Join-Path $base 'Inno Setup 7\ISCC.exe')
        & $addIscc (Join-Path $base 'Inno Setup 6\ISCC.exe')
        Get-ChildItem -LiteralPath $base -Directory -Filter 'Inno Setup*' -ErrorAction SilentlyContinue | ForEach-Object {
            & $addIscc (Join-Path $_.FullName 'ISCC.exe')
        }
    }
    if ($env:USERPROFILE) {
        & $addIscc (Join-Path $env:USERPROFILE 'scoop\apps\innosetup\current\ISCC.exe')
    }

    # 4. PATH fallback (covers manual PATH additions and Chocolatey)
    Get-Command 'ISCC.exe' -CommandType Application -All -ErrorAction SilentlyContinue | ForEach-Object {
        if ($_.Source) { & $addIscc $_.Source }
    }

    # Pick highest detected version (e.g. Inno Setup 7 over 6)
    $script:IsccExe = $null
    $script:IsccMajor = 0
    if ($foundIscc.Count -gt 0) {
        $best = $foundIscc |
            Sort-Object {
                try {
                    $fvi = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($_)
                    [version]("{0}.{1}.{2}.{3}" -f $fvi.FileMajorPart, $fvi.FileMinorPart, $fvi.FileBuildPart, $fvi.FilePrivatePart)
                }
                catch {
                    [version]'0.0.0.0'
                }
            } -Descending |
            Select-Object -First 1
        $script:IsccExe = $best
        try {
            $script:IsccMajor = [System.Diagnostics.FileVersionInfo]::GetVersionInfo($best).FileMajorPart
        }
        catch { }
    }

    $script:ToolsChecked = $true
    if ($script:IsccExe) {
        $chkCompileIss.IsEnabled = [bool]$chkGenIss.IsChecked
    }
    else {
        $chkCompileIss.IsChecked = $false
        $chkCompileIss.IsEnabled = $false
    }
    Update-ToolBadges
}

function Invoke-NativeTool {
    param(
        [string]$FilePath,
        [string]$Arguments,
        [string]$WorkingDirectory
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    $psi.Arguments = $Arguments
    $psi.WorkingDirectory = $WorkingDirectory
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true

    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    [void]$proc.Start()

    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()
    $proc.WaitForExit()

    $outText = $outTask.Result
    $errText = $errTask.Result
    $code = $proc.ExitCode
    $proc.Dispose()

    return [PSCustomObject]@{
        ExitCode = $code
        StdOut   = $outText
        StdErr   = $errText
    }
}

function Update-IconPreview {
    $path = $txtIconPath.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($path) -or -not (Test-Path -LiteralPath $path -PathType Leaf)) {
        $imgIconPreview.Source = $null
        return
    }
    $ms = $null
    try {
        $bytes = [System.IO.File]::ReadAllBytes($path)
        $ms = New-Object System.IO.MemoryStream(,$bytes)
        $bmp = New-Object System.Windows.Media.Imaging.BitmapImage
        $bmp.BeginInit()
        $bmp.CacheOption = [System.Windows.Media.Imaging.BitmapCacheOption]::OnLoad
        $bmp.StreamSource = $ms
        $bmp.EndInit()
        $bmp.Freeze()
        $imgIconPreview.Source = $bmp
    }
    catch {
        $imgIconPreview.Source = $null
    }
    finally {
        if ($ms) { $ms.Dispose() }
    }
}

# Pure C# 5 embedded-resource host (streams GZip-embedded script directly into pwsh.exe over a secure named pipe)
$script:EmbeddedHostCs = @'
using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.IO.Pipes;
using System.Reflection;
using System.Security.AccessControl;
using System.Security.Principal;
using System.Text;
using System.Threading;
using System.Windows.Forms;

internal static class EmbeddedPwshHost
{
    [STAThread]
    private static int Main(string[] args)
    {
        string exePath = Application.ExecutablePath;
        string exeName = Path.GetFileNameWithoutExtension(exePath);
        string baseDir = Path.GetDirectoryName(exePath);
        if (string.IsNullOrEmpty(baseDir))
        {
            baseDir = AppDomain.CurrentDomain.BaseDirectory;
        }

        byte[] payload;
        try
        {
            payload = LoadEmbeddedPayload();
        }
        catch (Exception ex)
        {
            ReportError(exeName + " - Error", "Failed to read embedded script:\n\n" + ex.Message);
            return 1;
        }

        if (payload == null || payload.Length == 0)
        {
            ReportError(exeName + " - Error", "Embedded script resource 'app.ps1.gz' is missing or empty.");
            return 1;
        }

        List<string> candidates = FindPwshCandidates();
        if (candidates.Count == 0)
        {
            ReportError(
                "PowerShell 7 Required",
                "PowerShell 7 (pwsh.exe) is not installed on this PC.\n\nInstall it from the Microsoft Store or run:\nwinget install --id Microsoft.PowerShell --exact");
            return 1;
        }

        string psArgs = BuildPsArgs(args);
        string lastError = null;

        for (int i = 0; i < candidates.Count; i++)
        {
            string candidate = candidates[i];
            string pipeName = "PwshHost_" + Guid.NewGuid().ToString("N");
            string bootstrap = BuildBootstrapCommand(pipeName, psArgs);

            StringBuilder cmdArgs = new StringBuilder();
#if CONSOLE_MODE
            cmdArgs.Append("-NoProfile -ExecutionPolicy Bypass -Command ");
#else
            cmdArgs.Append("-NoProfile -ExecutionPolicy Bypass -STA -WindowStyle Hidden -Command ");
#endif
            cmdArgs.Append(QuoteArg(bootstrap));

            using (NamedPipeServerStream server = CreateSecurePipe(pipeName))
            {
                ProcessStartInfo psi = new ProcessStartInfo();
                psi.FileName = candidate;
                psi.Arguments = cmdArgs.ToString();
                psi.WorkingDirectory = baseDir;
                psi.UseShellExecute = false;
                psi.EnvironmentVariables["PWSHHOST_EXE_PATH"] = exePath;
                psi.EnvironmentVariables["PWSHHOST_APP_DIR"] = baseDir;
                psi.EnvironmentVariables["PWSHHOST_IS_COMPILED"] = "1";
#if CONSOLE_MODE
                psi.CreateNoWindow = false;
#else
                psi.CreateNoWindow = true;
#endif
                Process proc = null;
                try
                {
                    IAsyncResult waitAr = server.BeginWaitForConnection(null, null);
                    proc = Process.Start(psi);
                    if (proc == null)
                    {
                        lastError = candidate + ": Process.Start returned null.";
                        continue;
                    }

                    WaitHandle wh = waitAr.AsyncWaitHandle;
                    DateTime deadline = DateTime.UtcNow.AddSeconds(15);
                    bool connected = false;

                    while (DateTime.UtcNow < deadline)
                    {
                        if (wh.WaitOne(100))
                        {
                            connected = true;
                            break;
                        }
                        if (proc.HasExited)
                        {
                            break;
                        }
                    }

                    if (!connected)
                    {
                        if (proc.HasExited)
                        {
                            lastError = candidate + " exited before loading script (exit code " + proc.ExitCode + ").";
                        }
                        else
                        {
                            try { proc.Kill(); } catch { }
                            lastError = candidate + " timed out connecting to launcher pipe.";
                        }
                        proc.Dispose();
                        proc = null;
                        continue;
                    }

                    server.EndWaitForConnection(waitAr);
                    server.Write(payload, 0, payload.Length);
                    server.Flush();
                    try { server.WaitForPipeDrain(); } catch (IOException) { }
                    server.Close();

#if CONSOLE_MODE
                    proc.WaitForExit();
                    int code = proc.ExitCode;
                    proc.Dispose();
                    return code;
#else
                    proc.Dispose();
                    return 0;
#endif
                }
                catch (Exception ex)
                {
                    lastError = candidate + ": " + ex.Message;
                    if (proc != null)
                    {
                        try { proc.Dispose(); } catch { }
                    }
                }
            }
        }

        ReportError(
            exeName + " - Error",
            "Failed to launch PowerShell 7.\n\n" + (lastError ?? "No usable pwsh.exe was found."));
        return 1;
    }

    private static byte[] LoadEmbeddedPayload()
    {
        Assembly asm = Assembly.GetExecutingAssembly();
        using (Stream res = asm.GetManifestResourceStream("app.ps1.gz"))
        {
            if (res == null) return null;
            using (GZipStream gz = new GZipStream(res, CompressionMode.Decompress))
            using (MemoryStream ms = new MemoryStream())
            {
                byte[] buffer = new byte[16384];
                int read;
                while ((read = gz.Read(buffer, 0, buffer.Length)) > 0)
                {
                    ms.Write(buffer, 0, read);
                }
                return ms.ToArray();
            }
        }
    }

    private static NamedPipeServerStream CreateSecurePipe(string pipeName)
    {
        SecurityIdentifier currentUser = WindowsIdentity.GetCurrent().User;
        if (currentUser != null)
        {
            PipeSecurity security = new PipeSecurity();
            security.AddAccessRule(new PipeAccessRule(currentUser, PipeAccessRights.FullControl, AccessControlType.Allow));
            return new NamedPipeServerStream(
                pipeName,
                PipeDirection.Out,
                1,
                PipeTransmissionMode.Byte,
                PipeOptions.Asynchronous,
                65536,
                65536,
                security);
        }

        return new NamedPipeServerStream(
            pipeName,
            PipeDirection.Out,
            1,
            PipeTransmissionMode.Byte,
            PipeOptions.Asynchronous);
    }

    private static string BuildBootstrapCommand(string pipeName, string psArgs)
    {
        StringBuilder sb = new StringBuilder();
        sb.Append("$global:PwshHostExe=$env:PWSHHOST_EXE_PATH;");
        sb.Append("$global:PwshHostDir=$env:PWSHHOST_APP_DIR;");
#if HAS_ICON
        sb.Append("try{Add-Type -TypeDefinition '");
        sb.Append("using System;using System.Collections.Generic;using System.Reflection;using System.Runtime.InteropServices;");
        sb.Append("public static class PwshHostIconHook{");
        sb.Append("private delegate void WinEventProc(IntPtr h,uint ev,IntPtr hwnd,int obj,int ch,uint th,uint t);");
        sb.Append("private static WinEventProc _cb;private static IntPtr _hook,_big,_small;");
        sb.Append("private static readonly HashSet<IntPtr> _seen=new HashSet<IntPtr>();");
        sb.Append("[DllImport(\"shell32.dll\",CharSet=CharSet.Unicode)]private static extern uint ExtractIconExW(string f,int i,out IntPtr l,out IntPtr s,uint n);");
        sb.Append("[DllImport(\"shell32.dll\",CharSet=CharSet.Unicode)]private static extern int SetCurrentProcessExplicitAppUserModelID(string id);");
        sb.Append("[DllImport(\"kernel32.dll\")]private static extern uint GetCurrentProcessId();");
        sb.Append("[DllImport(\"kernel32.dll\")]private static extern IntPtr GetConsoleWindow();");
        sb.Append("[DllImport(\"user32.dll\")]private static extern IntPtr SetWinEventHook(uint mn,uint mx,IntPtr m,WinEventProc p,uint pid,uint tid,uint f);");
        sb.Append("[DllImport(\"user32.dll\")]private static extern IntPtr SendMessage(IntPtr h,int m,IntPtr w,IntPtr l);");
        sb.Append("[DllImport(\"user32.dll\")]private static extern int GetWindowLong(IntPtr h,int i);");
        sb.Append("[DllImport(\"user32.dll\")]private static extern IntPtr GetAncestor(IntPtr h,uint f);");
        sb.Append("public static void Install(string exe,string appId){");
        sb.Append("try{if(!string.IsNullOrEmpty(appId))SetCurrentProcessExplicitAppUserModelID(appId);}catch{}");
        sb.Append("IntPtr l,s;if(ExtractIconExW(exe,0,out l,out s,1)==0)return;");
        sb.Append("_big=l;_small=s!=IntPtr.Zero?s:l;if(_big==IntPtr.Zero)_big=_small;");
        sb.Append("if(_small==IntPtr.Zero&&_big==IntPtr.Zero)return;");
        sb.Append("IntPtr hc=GetConsoleWindow();if(hc!=IntPtr.Zero)Apply(hc);");
        sb.Append("_cb=new WinEventProc(OnEv);_hook=SetWinEventHook(0x8002,0x8002,IntPtr.Zero,_cb,GetCurrentProcessId(),0,0);}");
        sb.Append("private static void OnEv(IntPtr h,uint ev,IntPtr hwnd,int obj,int ch,uint th,uint t){");
        sb.Append("if(hwnd==IntPtr.Zero||obj!=0||ch!=0||_seen.Contains(hwnd)||GetAncestor(hwnd,2)!=hwnd)return;");
        sb.Append("int st=GetWindowLong(hwnd,-16);if((st&0x40000000)!=0)return;");
        sb.Append("int ex=GetWindowLong(hwnd,-20);if((ex&0x08000081)!=0)return;");
        sb.Append("if((st&0x00C00000)!=0x00C00000&&(st&0x00080000)==0&&(ex&0x00040000)==0)return;");
        sb.Append("_seen.Add(hwnd);if(HasWpfIcon(hwnd))return;Apply(hwnd);}");
        sb.Append("private static void Apply(IntPtr hwnd){");
        sb.Append("if(_small!=IntPtr.Zero)SendMessage(hwnd,0x0080,IntPtr.Zero,_small);");
        sb.Append("if(_big!=IntPtr.Zero)SendMessage(hwnd,0x0080,(IntPtr)1,_big);}");
        sb.Append("private static bool HasWpfIcon(IntPtr hwnd){try{");
        sb.Append("Assembly[] a=AppDomain.CurrentDomain.GetAssemblies();");
        sb.Append("for(int i=0;i<a.Length;i++){if(a[i].GetName().Name==\"PresentationCore\"){");
        sb.Append("Type hs=a[i].GetType(\"System.Windows.Interop.HwndSource\");if(hs==null)break;");
        sb.Append("object src=hs.GetMethod(\"FromHwnd\",new Type[]{typeof(IntPtr)}).Invoke(null,new object[]{hwnd});");
        sb.Append("if(src!=null){object rv=hs.GetProperty(\"RootVisual\").GetValue(src,null);");
        sb.Append("if(rv!=null){PropertyInfo ip=rv.GetType().GetProperty(\"Icon\");if(ip!=null&&ip.GetValue(rv,null)!=null)return true;}}break;}}}catch{}return false;}}");
        sb.Append("';[PwshHostIconHook]::Install($env:PWSHHOST_EXE_PATH,'PwshHost.'+[IO.Path]::GetFileNameWithoutExtension($env:PWSHHOST_EXE_PATH))}catch{};");
#endif
        sb.Append("$p=New-Object IO.Pipes.NamedPipeClientStream('.','");
        sb.Append(pipeName);
        sb.Append("','In');");
        sb.Append("$p.Connect(10000);");
        sb.Append("$r=New-Object IO.StreamReader($p,[Text.Encoding]::UTF8);");
        sb.Append("$s=$r.ReadToEnd();");
        sb.Append("$r.Dispose();$p.Dispose();");
#if CONSOLE_MODE
        sb.Append("& ([scriptblock]::Create($s))");
        sb.Append(psArgs);
#else
        sb.Append("try{& ([scriptblock]::Create($s))");
        sb.Append(psArgs);
        sb.Append("}catch{");
        sb.Append("Add-Type -AssemblyName System.Windows.Forms;");
        sb.Append("$m=$_.Exception.Message;");
        sb.Append("if($_.InvocationInfo -and $_.InvocationInfo.PositionMessage){$m+=[Environment]::NewLine+$_.InvocationInfo.PositionMessage};");
        sb.Append("[void][System.Windows.Forms.MessageBox]::Show($m,'Script Error','OK','Error');");
        sb.Append("exit 1}");
#endif
        return sb.ToString();
    }

    private static string BuildPsArgs(string[] args)
    {
        if (args == null || args.Length == 0) return "";
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < args.Length; i++)
        {
            string a = args[i];
            sb.Append(' ');
            if (IsParameterToken(a))
            {
                int colon = a.IndexOf(':');
                if (colon > 0)
                {
                    string pName = a.Substring(0, colon);
                    string pVal = a.Substring(colon + 1);
                    sb.Append(pName);
                    sb.Append(':');
                    if (string.Equals(pVal, "$true", StringComparison.OrdinalIgnoreCase) ||
                        string.Equals(pVal, "$false", StringComparison.OrdinalIgnoreCase) ||
                        string.Equals(pVal, "true", StringComparison.OrdinalIgnoreCase) ||
                        string.Equals(pVal, "false", StringComparison.OrdinalIgnoreCase))
                    {
                        sb.Append(pVal.StartsWith("$") ? pVal : "$" + pVal);
                    }
                    else
                    {
                        sb.Append(SingleQuotePs(pVal));
                    }
                }
                else
                {
                    sb.Append(a);
                }
            }
            else
            {
                sb.Append(SingleQuotePs(a));
            }
        }
        return sb.ToString();
    }

    private static bool IsParameterToken(string s)
    {
        if (string.IsNullOrEmpty(s) || s.Length < 2 || s[0] != '-') return false;
        char c1 = s[1];
        if (!((c1 >= 'a' && c1 <= 'z') || (c1 >= 'A' && c1 <= 'Z'))) return false;
        for (int i = 2; i < s.Length; i++)
        {
            char c = s[i];
            if (c == ':') return true;
            if (!((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_'))
            {
                return false;
            }
        }
        return true;
    }

    private static string SingleQuotePs(string s)
    {
        if (s == null) return "''";
        return "'" + s.Replace("'", "''") + "'";
    }

    private static List<string> FindPwshCandidates()
    {
        List<string> results = new List<string>();
        HashSet<string> seen = new HashSet<string>(StringComparer.OrdinalIgnoreCase);

        // 1. MSIX / Microsoft Store App Execution Alias
        string localAppData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        if (!string.IsNullOrEmpty(localAppData))
        {
            AddCandidate(results, seen, Path.Combine(localAppData, @"Microsoft\WindowsApps\pwsh.exe"));
        }

        // 2. PATH (covers MSI, WinGet, Scoop, portable)
        string pathEnv = Environment.GetEnvironmentVariable("PATH");
        if (!string.IsNullOrEmpty(pathEnv))
        {
            string[] dirs = pathEnv.Split(';');
            for (int i = 0; i < dirs.Length; i++)
            {
                string dir = dirs[i].Trim().Trim('"');
                if (dir.Length == 0) continue;
                try
                {
                    AddCandidate(results, seen, Path.Combine(dir, "pwsh.exe"));
                }
                catch { }
            }
        }

        // 3. Standard MSI locations (handles 64-bit Program Files)
        string progW64 = Environment.GetEnvironmentVariable("ProgramW6432");
        if (!string.IsNullOrEmpty(progW64))
        {
            AddCandidate(results, seen, Path.Combine(progW64, @"PowerShell\7\pwsh.exe"));
        }

        string progFiles = Environment.GetFolderPath(Environment.SpecialFolder.ProgramFiles);
        if (!string.IsNullOrEmpty(progFiles))
        {
            AddCandidate(results, seen, Path.Combine(progFiles, @"PowerShell\7\pwsh.exe"));
        }

        return results;
    }

    private static void AddCandidate(List<string> results, HashSet<string> seen, string candidate)
    {
        try
        {
            if (File.Exists(candidate) && seen.Add(candidate))
            {
                results.Add(candidate);
            }
        }
        catch { }
    }

    private static void ReportError(string title, string message)
    {
#if CONSOLE_MODE
        Console.Error.WriteLine(title + ": " + message);
#else
        MessageBox.Show(message, title, MessageBoxButtons.OK, MessageBoxIcon.Error);
#endif
    }

    private static string QuoteArg(string arg)
    {
        if (string.IsNullOrEmpty(arg)) return "\"\"";
        if (arg.IndexOfAny(new char[] { ' ', '\t', '"' }) == -1) return arg;

        StringBuilder sb = new StringBuilder("\"");
        int backslashes = 0;
        for (int i = 0; i < arg.Length; i++)
        {
            char c = arg[i];
            if (c == '\\') { backslashes++; }
            else if (c == '"')
            {
                sb.Append('\\', backslashes * 2 + 1);
                sb.Append('"');
                backslashes = 0;
            }
            else
            {
                if (backslashes > 0) { sb.Append('\\', backslashes); backslashes = 0; }
                sb.Append(c);
            }
        }
        if (backslashes > 0) sb.Append('\\', backslashes * 2);
        sb.Append('"');
        return sb.ToString();
    }
}
'@

# Single-quoted Inno Setup template (avoids PowerShell '$' expansion bugs)
$script:IssTemplate = @'
; Per-user Inno Setup installer for __APP_NAME__
; Packages the self-contained EXE and optional source .ps1 / LICENSE / README files.
; Detects PowerShell 7 across MSIX / PATH / MSI and installs it automatically if missing.

#define AppName "__APP_NAME__"
#define AppVersion "__APP_VERSION__"
#define ExeName "__EXE_NAME__.exe"

[Setup]
AppId={{__APP_GUID__}
AppName={#AppName}
AppVersion={#AppVersion}
__PUBLISHER_LINE__
__COPYRIGHT_LINE__
DefaultDirName={localappdata}\Programs\{#AppName}
DefaultGroupName={#AppName}
PrivilegesRequired=lowest
OutputDir=__INSTALLER_DIR__
OutputBaseFilename=__EXE_NAME__-Setup-__APP_VERSION__
UninstallDisplayIcon={app}\{#ExeName}
__ICON_LINE__
__LICENSE_LINE__
Compression=lzma2
SolidCompression=yes
WizardStyle=modern

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "__OUT_EXE_PATH__"; DestDir: "{app}"; Flags: ignoreversion
__PS1_FILE_ENTRY__
__LICENSE_FILE_ENTRY__
__README_FILE_ENTRY__

[Icons]
Name: "{autoprograms}\{#AppName}"; Filename: "{app}\{#ExeName}"
Name: "{autodesktop}\{#AppName}"; Filename: "{app}\{#ExeName}"; Tasks: desktopicon

[Run]
Filename: "{app}\{#ExeName}"; Description: "{cm:LaunchProgram,{#StringChange(AppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

[Code]
function FileExistsOnPath(const ExeName: string): Boolean;
var
  ResultCode: Integer;
begin
  Result := Exec(ExpandConstant('{sys}\where.exe'), ExeName, '', SW_HIDE, ewWaitUntilTerminated, ResultCode) and (ResultCode = 0);
end;

function IsPowerShell7Installed: Boolean;
var
  ProgW64, ProgDef: string;
  ResultCode: Integer;
begin
  // 1. MSIX / Microsoft Store App Execution Alias
  if FileExists(ExpandConstant('{localappdata}\Microsoft\WindowsApps\pwsh.exe')) then
  begin
    Result := True;
    Exit;
  end;

  // 2. PATH (MSI, WinGet, Scoop, portable)
  if FileExistsOnPath('pwsh') then
  begin
    Result := True;
    Exit;
  end;

  // 3. Standard MSI locations (handles 64-bit Program Files from 32-bit setup)
  ProgW64 := GetEnv('ProgramW6432');
  if (ProgW64 <> '') and FileExists(AddBackslash(ProgW64) + 'PowerShell\7\pwsh.exe') then
  begin
    Result := True;
    Exit;
  end;

  ProgDef := GetEnv('ProgramFiles');
  if (ProgDef <> '') and FileExists(AddBackslash(ProgDef) + 'PowerShell\7\pwsh.exe') then
  begin
    Result := True;
    Exit;
  end;

  // 4. MSIX package check in case the App Execution Alias was disabled
  Result := Exec(
    ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    '-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command "if (Get-AppxPackage -Name Microsoft.PowerShell) { exit 0 } else { exit 1 }"',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode) and (ResultCode = 0);
end;

function RunGitHubMsiFallback: Boolean;
var
  HelperPath, ScriptText: string;
  ResultCode: Integer;
begin
  HelperPath := ExpandConstant('{tmp}\Install-Pwsh7.ps1');
  ScriptText :=
    '[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12' + #13#10 +
    '$ErrorActionPreference = ''Stop''' + #13#10 +
    '$rel = Invoke-RestMethod -Uri ''https://api.github.com/repos/PowerShell/PowerShell/releases/latest'' -Headers @{ ''User-Agent'' = ''PwshInstaller'' } -TimeoutSec 30' + #13#10 +
    '$asset = $rel.assets | Where-Object { $_.name -match ''^PowerShell-[\d.]+-win-x64\.msi$'' } | Select-Object -First 1' + #13#10 +
    'if (-not $asset) { exit 1 }' + #13#10 +
    '$msi = Join-Path $env:TEMP $asset.name' + #13#10 +
    'Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $msi -UseBasicParsing' + #13#10 +
    '$p = Start-Process -FilePath ''msiexec.exe'' -ArgumentList "/i `"$msi`" /qb" -Verb RunAs -Wait -PassThru' + #13#10 +
    'Remove-Item -LiteralPath $msi -Force -ErrorAction SilentlyContinue' + #13#10 +
    'exit $p.ExitCode' + #13#10;

  SaveStringToFile(HelperPath, ScriptText, False);
  Result := Exec(
    ExpandConstant('{sys}\WindowsPowerShell\v1.0\powershell.exe'),
    '-NoProfile -ExecutionPolicy Bypass -File "' + HelperPath + '"',
    '', SW_SHOWNORMAL, ewWaitUntilTerminated, ResultCode) and (ResultCode = 0);
end;

procedure InstallPowerShell7;
var
  WingetPath: string;
  ResultCode: Integer;
  ErrorCode: Integer;
begin
  if SuppressibleMsgBox(
       'PowerShell 7 is required to run this app and was not detected on this PC.' + #13#10 + #13#10 +
       'Download and install PowerShell 7 now?',
       mbConfirmation, MB_YESNO, IDYES) <> IDYES then
  begin
    Exit;
  end;

  // Try winget first (no admin prompt on standard Windows 10/11 App Installer)
  WingetPath := ExpandConstant('{localappdata}\Microsoft\WindowsApps\winget.exe');
  if not FileExists(WingetPath) then
  begin
    if FileExistsOnPath('winget') then
      WingetPath := 'winget'
    else
      WingetPath := '';
  end;

  if WingetPath <> '' then
  begin
    Exec(WingetPath,
      'install --id Microsoft.PowerShell --source winget --exact --silent --accept-package-agreements --accept-source-agreements',
      '', SW_SHOWNORMAL, ewWaitUntilTerminated, ResultCode);

    if IsPowerShell7Installed then
      Exit;
  end;

  // Fallback: download latest official win-x64 MSI from GitHub and run msiexec
  if RunGitHubMsiFallback and IsPowerShell7Installed then
    Exit;

  if SuppressibleMsgBox(
       'Automatic installation of PowerShell 7 could not complete.' + #13#10 + #13#10 +
       'Open the official PowerShell releases page in your browser?',
       mbInformation, MB_YESNO, IDNO) = IDYES then
  begin
    ShellExec('open', 'https://github.com/PowerShell/PowerShell/releases/latest', '', '', SW_SHOWNORMAL, ewNoWait, ErrorCode);
  end;
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
  begin
    if not IsPowerShell7Installed then
      InstallPowerShell7;
  end;
end;
'@

function Invoke-BuildEmbeddedExe {
    param([switch]$Compile)

    $ps1Path = $txtPs1Path.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($ps1Path) -or -not (Test-Path -LiteralPath $ps1Path -PathType Leaf)) {
        [System.Windows.MessageBox]::Show($window, 'Choose a valid source .ps1 script to embed inside the EXE.', 'Missing Script', 'OK', 'Warning') | Out-Null
        return
    }

    # Re-read GUID, exact Version, Copyright, and nearby LICENSE/README from the .ps1 / folder
    # while preserving any manual UI edits
    Sync-Ps1Metadata -Path $ps1Path

    $outRoot = $txtOutDir.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($outRoot)) {
        [System.Windows.MessageBox]::Show($window, 'Choose an output folder first.', 'Missing Output Folder', 'OK', 'Warning') | Out-Null
        return
    }

    $iconPath = $txtIconPath.Text.Trim()
    $hasIcon = -not [string]::IsNullOrWhiteSpace($iconPath)
    if ($hasIcon -and -not (Test-Path -LiteralPath $iconPath -PathType Leaf)) {
        [System.Windows.MessageBox]::Show($window, 'The selected .ico file does not exist.', 'Icon Not Found', 'OK', 'Warning') | Out-Null
        return
    }

    $licensePath = $txtLicensePath.Text.Trim()
    $hasLicense = -not [string]::IsNullOrWhiteSpace($licensePath)
    if ($hasLicense -and -not (Test-Path -LiteralPath $licensePath -PathType Leaf)) {
        [System.Windows.MessageBox]::Show($window, 'The selected LICENSE file does not exist.', 'License File Not Found', 'OK', 'Warning') | Out-Null
        return
    }

    $readmePath = $txtReadmePath.Text.Trim()
    $hasReadme = -not [string]::IsNullOrWhiteSpace($readmePath)
    if ($hasReadme -and -not (Test-Path -LiteralPath $readmePath -PathType Leaf)) {
        [System.Windows.MessageBox]::Show($window, 'The selected README file does not exist.', 'README File Not Found', 'OK', 'Warning') | Out-Null
        return
    }

    $exactVer    = $txtVersion.Text.Trim()
    $manifestVer = ConvertTo-NormalizedVersion -Raw $exactVer
    if (-not $manifestVer) {
        [System.Windows.MessageBox]::Show($window, 'Version must be 1 to 4 numeric parts (for example: 3.0.2 or 1.0.0.0).', 'Invalid Version', 'OK', 'Warning') | Out-Null
        return
    }
    $txtVersion.Text = $exactVer

    $exeName = ConvertTo-SafeExeName -Name $txtExeName.Text
    $txtExeName.Text = $exeName

    $appTitle           = if ([string]::IsNullOrWhiteSpace($txtAppTitle.Text)) { $exeName } else { $txtAppTitle.Text.Trim() }
    $publisher          = $txtPublisher.Text.Trim()
    $copyright          = $txtCopyright.Text.Trim()
    $hideConsole        = [bool]$chkHideConsole.IsChecked
    $execLevel          = if ($rbRequireAdmin.IsChecked) { 'requireAdministrator' } else { 'asInvoker' }
    $genIss             = [bool]$chkGenIss.IsChecked
    $includePs1InSetup  = [bool]$chkIncludePs1.IsChecked
    $includeLicensePage = [bool]$chkLicensePrompt.IsChecked
    $compileIss         = [bool]$chkCompileIss.IsChecked -and $genIss -and ($null -ne $script:IsccExe)

    $guidFromPs1 = $false
    if ($script:DetectedPs1Guid) {
        $issGuid = $script:DetectedPs1Guid
        $guidFromPs1 = $true
    }
    else {
        $issGuid = ([Guid]::NewGuid().ToString('D')).ToUpperInvariant()
    }

    $appDir       = Join-Path $outRoot 'app'
    $sourceDir    = Join-Path $outRoot 'source'
    $installerDir = Join-Path $outRoot 'installer'
    New-Item -ItemType Directory -Path $appDir -Force | Out-Null
    New-Item -ItemType Directory -Path $sourceDir -Force | Out-Null
    if ($genIss) { New-Item -ItemType Directory -Path $installerDir -Force | Out-Null }

    $script:LastOutRoot = $outRoot
    $outExePath = Join-Path $appDir "$exeName.exe"

    # 1. Read source .ps1 (auto-detecting UTF-8/UTF-16 BOM), convert to UTF-8 without BOM, GZip-compress
    $sr = New-Object System.IO.StreamReader($ps1Path, [System.Text.Encoding]::UTF8, $true)
    try {
        $scriptText = $sr.ReadToEnd()
    }
    finally {
        $sr.Dispose()
    }
    $rawBytes = $script:Utf8NoBom.GetBytes($scriptText)

    $payloadPath = Join-Path $sourceDir 'app.ps1.gz'
    $ms = New-Object System.IO.MemoryStream
    try {
        $gz = New-Object System.IO.Compression.GZipStream($ms, [System.IO.Compression.CompressionMode]::Compress, $true)
        $gz.Write($rawBytes, 0, $rawBytes.Length)
        $gz.Dispose()
        $gzBytes = $ms.ToArray()
    }
    finally {
        $ms.Dispose()
    }
    [System.IO.File]::WriteAllBytes($payloadPath, $gzBytes)

    # 2. Write EmbeddedPwshHost.cs
    $hostCsPath = Join-Path $sourceDir 'EmbeddedPwshHost.cs'
    [System.IO.File]::WriteAllText($hostCsPath, $script:EmbeddedHostCs, $script:Utf8NoBom)

    # 3. Write AssemblyInfo.cs (4-part numeric version for CLR/Win32 headers + exact InformationalVersion, Copyright & GUID)
    $csTitle = ConvertTo-CSharpLiteral -Text $appTitle
    $csPub   = ConvertTo-CSharpLiteral -Text $publisher
    $csCopy  = ConvertTo-CSharpLiteral -Text $copyright
    $assemblyInfoCs = @"
using System.Reflection;
using System.Runtime.InteropServices;

[assembly: AssemblyTitle("$csTitle")]
[assembly: AssemblyProduct("$csTitle")]
[assembly: AssemblyDescription("$csTitle (PowerShell 7 Embedded)")]
[assembly: AssemblyCompany("$csPub")]
[assembly: AssemblyCopyright("$csCopy")]
[assembly: AssemblyVersion("$manifestVer")]
[assembly: AssemblyFileVersion("$manifestVer")]
[assembly: AssemblyInformationalVersion("$exactVer")]
[assembly: Guid("$issGuid")]
"@
    $assemblyInfoPath = Join-Path $sourceDir 'AssemblyInfo.cs'
    [System.IO.File]::WriteAllText($assemblyInfoPath, $assemblyInfoCs, $script:Utf8NoBom)

    # 4. Write app.manifest (Windows SxS strictly requires 4-part M.m.b.r in assemblyIdentity)
    $safeIdentity = ($exeName -replace '[^A-Za-z0-9._-]', '_') + '.app'
    $manifestXml = @"
<?xml version="1.0" encoding="utf-8"?>
<assembly manifestVersion="1.0" xmlns="urn:schemas-microsoft-com:asm.v1">
  <assemblyIdentity version="$manifestVer" name="$safeIdentity"/>
  <trustInfo xmlns="urn:schemas-microsoft-com:asm.v2">
    <security>
      <requestedPrivileges xmlns="urn:schemas-microsoft-com:asm.v3">
        <requestedExecutionLevel level="$execLevel" uiAccess="false" />
      </requestedPrivileges>
    </security>
  </trustInfo>
  <compatibility xmlns="urn:schemas-microsoft-com:compatibility.v1">
    <application>
      <!-- Windows 10 and Windows 11 -->
      <supportedOS Id="{8e0f7a12-bfb3-4fe8-b9a5-48fd50a15a9a}" />
    </application>
  </compatibility>
</assembly>
"@
    $manifestPath = Join-Path $sourceDir 'app.manifest'
    [System.IO.File]::WriteAllText($manifestPath, $manifestXml, $script:Utf8NoBom)

    # 5. Copy optional icon into source\
    $localIconPath = $null
    if ($hasIcon) {
        $localIconPath = Join-Path $sourceDir 'app.ico'
        Copy-Item -LiteralPath $iconPath -Destination $localIconPath -Force
    }

    # 6. Build csc.exe command arguments (relative filenames in WorkingDirectory = $sourceDir)
    $targetFlag = if ($hideConsole) { '/target:winexe' } else { '/target:exe' }
    $defineList = New-Object System.Collections.Generic.List[string]
    if (-not $hideConsole) { [void]$defineList.Add('CONSOLE_MODE') }
    if ($localIconPath)    { [void]$defineList.Add('HAS_ICON') }
    $defineFlag = if ($defineList.Count -gt 0) { '/define:' + ($defineList -join ';') + ' ' } else { '' }
    $iconFlag   = if ($localIconPath) { '/win32icon:app.ico ' } else { '' }
    $cscArgs    = "/nologo $targetFlag $defineFlag/optimize+ /platform:anycpu /out:`"$outExePath`" $iconFlag/win32manifest:app.manifest /resource:app.ps1.gz,app.ps1.gz /r:System.Core.dll /r:System.Windows.Forms.dll EmbeddedPwshHost.cs AssemblyInfo.cs"

    # 7. Write standalone rebuild script inside source\
    $buildPs1Def  = if ($defineList.Count -gt 0) { "'/define:" + ($defineList -join ';') + "'" } else { '' }
    $buildPs1Icon = if ($localIconPath) { "'/win32icon:app.ico'" } else { '' }
    $buildArgLines = @(
        "'/nologo'",
        "'$targetFlag'",
        $buildPs1Def,
        "'/optimize+'",
        "'/platform:anycpu'",
        "`"/out:`$outExe`"",
        $buildPs1Icon,
        "'/win32manifest:app.manifest'",
        "'/resource:app.ps1.gz,app.ps1.gz'",
        "'/r:System.Core.dll'",
        "'/r:System.Windows.Forms.dll'",
        "'EmbeddedPwshHost.cs'",
        "'AssemblyInfo.cs'"
    ) | Where-Object { $_ -ne '' }

    $buildPs1 = @"
`$here = Split-Path -Parent `$MyInvocation.MyCommand.Path
`$appDir = Join-Path (Split-Path -Parent `$here) 'app'
New-Item -ItemType Directory -Path `$appDir -Force | Out-Null
`$outExe = Join-Path `$appDir '$exeName.exe'
`$csc = Join-Path `$env:WINDIR 'Microsoft.NET\Framework64\v4.0.30319\csc.exe'
if (-not (Test-Path -LiteralPath `$csc -PathType Leaf)) {
    `$csc = Join-Path `$env:WINDIR 'Microsoft.NET\Framework\v4.0.30319\csc.exe'
}
Push-Location `$here
try {
    `$argList = @(
        $($buildArgLines -join ",`r`n        ")
    )
    & `$csc @argList
    if (`$LASTEXITCODE -eq 0) {
        Write-Host "Built: `$outExe" -ForegroundColor Green
    } else {
        Write-Error "csc.exe failed with exit code `$LASTEXITCODE"
    }
}
finally {
    Pop-Location
}
"@
    $buildPs1Path = Join-Path $sourceDir 'build.ps1'
    [System.IO.File]::WriteAllText($buildPs1Path, $buildPs1, $script:Utf8NoBom)

    # 8. Generate per-user Inno Setup script (packages the EXE + optional .ps1 / LICENSE / README)
    $issPath = $null
    if ($genIss) {
        $issAppName  = $appTitle.Replace('"', '')
        $issPub      = $publisher.Replace('"', '').Replace("`r", '').Replace("`n", ' ')
        $issCopy     = $copyright.Replace("`r", '').Replace("`n", ' ')
        $issIconLine = if ($localIconPath) { "SetupIconFile=$localIconPath" } else { '; SetupIconFile=C:\path\to\app.ico' }
        $issPubLine  = if ($issPub) { "AppPublisher=$issPub" } else { '; AppPublisher=Your Name' }
        $issCopyLine = if ($issCopy) { "AppCopyright=$issCopy" } else { '; AppCopyright=Copyright (C) Your Name' }

        $issPs1FileEntry = if ($includePs1InSetup) {
            "Source: `"$ps1Path`"; DestDir: `"{app}`"; Flags: ignoreversion"
        }
        else {
            '; (Source .ps1 not included in installer)'
        }

        $issLicenseLine      = '; LicenseFile=license.txt'
        $issLicenseFileEntry = '; (No license file selected)'
        if ($hasLicense) {
            $issLicenseFileEntry = "Source: `"$licensePath`"; DestDir: `"{app}`"; Flags: ignoreversion"

            if ($includeLicensePage) {
                $licExt = [IO.Path]::GetExtension($licensePath)
                if ($licExt -ieq '.txt' -or $licExt -ieq '.rtf') {
                    $issLicenseLine = "LicenseFile=$licensePath"
                }
                else {
                    $stagedLicenseTxt = Join-Path $installerDir 'license.txt'
                    $licReader = New-Object System.IO.StreamReader($licensePath, [System.Text.Encoding]::UTF8, $true)
                    try {
                        $licText = $licReader.ReadToEnd()
                    }
                    finally {
                        $licReader.Dispose()
                    }
                    [System.IO.File]::WriteAllText($stagedLicenseTxt, $licText, $script:Utf8WithBom)
                    $issLicenseLine = "LicenseFile=$stagedLicenseTxt"
                }
            }
        }

        $issReadmeFileEntry = if ($hasReadme) {
            "Source: `"$readmePath`"; DestDir: `"{app}`"; Flags: ignoreversion"
        }
        else {
            '; (No README file selected)'
        }

        $issContent = $script:IssTemplate
        $issContent = $issContent.Replace('__APP_NAME__', $issAppName)
        $issContent = $issContent.Replace('__APP_VERSION__', $exactVer)
        $issContent = $issContent.Replace('__EXE_NAME__', $exeName)
        $issContent = $issContent.Replace('__APP_GUID__', $issGuid)
        $issContent = $issContent.Replace('__PUBLISHER_LINE__', $issPubLine)
        $issContent = $issContent.Replace('__COPYRIGHT_LINE__', $issCopyLine)
        $issContent = $issContent.Replace('__INSTALLER_DIR__', $installerDir)
        $issContent = $issContent.Replace('__ICON_LINE__', $issIconLine)
        $issContent = $issContent.Replace('__LICENSE_LINE__', $issLicenseLine)
        $issContent = $issContent.Replace('__OUT_EXE_PATH__', $outExePath)
        $issContent = $issContent.Replace('__PS1_FILE_ENTRY__', $issPs1FileEntry)
        $issContent = $issContent.Replace('__LICENSE_FILE_ENTRY__', $issLicenseFileEntry)
        $issContent = $issContent.Replace('__README_FILE_ENTRY__', $issReadmeFileEntry)

        $issPath = Join-Path $installerDir 'Setup.iss'
        [System.IO.File]::WriteAllText($issPath, $issContent, $script:Utf8WithBom)
    }

    # Log summary
    $rawKb = [Math]::Round(($rawBytes.Length / 1KB), 1)
    $gzKb  = [Math]::Round(($gzBytes.Length / 1KB), 1)
    $verNote   = if ($script:DetectedPs1Version -and ($exactVer -eq $script:DetectedPs1Version)) { ' (from .ps1)' } else { '' }
    $verDetail = if ($exactVer -ne $manifestVer) { "$exactVer (manifest: $manifestVer)$verNote" } else { "$exactVer$verNote" }

    $txtLog.Clear()
    Write-Log "Source files written to: $sourceDir"
    Write-Log "  Script     : $ps1Path ($rawKb KB raw -> $gzKb KB embedded app.ps1.gz$(if ($genIss -and $includePs1InSetup) { ' + copied to {app} by Setup' }))"
    Write-Log "  Target EXE : $outExePath"
    Write-Log "  Mode       : $(if ($hideConsole) { 'GUI (WinExe, -WindowStyle Hidden -STA)' } else { 'Console (Exe, waits for exit code)' })"
    Write-Log "  Manifest   : $execLevel  |  Version: $verDetail"
    Write-Log "  App GUID   : {$issGuid} ($(if ($guidFromPs1) { 'from .ps1' } else { 'generated - none found in .ps1' }))"
    if ($copyright) {
        $copyNote = if ($script:DetectedPs1Copyright -and ($copyright -eq $script:DetectedPs1Copyright)) { ' (from .ps1)' } else { '' }
        Write-Log "  Copyright  : $copyright$copyNote"
    }
    if ($hasIcon) { Write-Log "  Icon       : $iconPath (embedded in EXE + runtime window/taskbar icon hook)" }
    if ($hasLicense) {
        $licNote = if ($script:DetectedPs1License -and ($licensePath -eq $script:DetectedPs1License)) { ' (auto-detected)' } else { '' }
        $licDest = if ($genIss -and $includeLicensePage) { 'copied to {app} + Setup LicenseFile page' } else { 'copied to {app}' }
        Write-Log "  License    : $licensePath$licNote ($licDest)"
    }
    if ($hasReadme) {
        $rdNote = if ($script:DetectedPs1Readme -and ($readmePath -eq $script:DetectedPs1Readme)) { ' (auto-detected)' } else { '' }
        Write-Log "  README     : $readmePath$rdNote (copied to {app})"
    }
    if ($issPath) { Write-Log "  Installer  : $issPath" }

    if ($scriptText -match '(?i)(\$PSCommandPath|\$PSScriptRoot|\$MyInvocation\.MyCommand\.Path)') {
        Write-Log ""
        Write-Log "[Heads-up] Your script uses `$PSCommandPath, `$PSScriptRoot, or `$MyInvocation.MyCommand.Path."
        Write-Log "           Because the script runs from memory (like ps2exe), those are empty inside the EXE."
        Write-Log "           Use `$env:PWSHHOST_EXE_PATH (EXE path) and `$env:PWSHHOST_APP_DIR (folder) when"
        Write-Log "           `$env:PWSHHOST_IS_COMPILED -eq '1'."
    }

    if (-not $Compile) {
        Write-Log ""
        Write-Log "Done (source files only). Run source\build.ps1 or click 'Build Embedded .EXE' anytime."
        $txtBuildState.Text = 'Source generated'
        return
    }

    if (-not $script:CscExe) {
        Write-Log ""
        Write-Log "[Error] Built-in Windows csc.exe was not found under Framework64\v4.0.30319."
        $txtBuildState.Text = 'Missing csc.exe'
        return
    }

    Write-Log ""
    Write-Log "Compiling with $($script:CscExe) ..."
    $res = Invoke-NativeTool -FilePath $script:CscExe -Arguments $cscArgs -WorkingDirectory $sourceDir
    if ($res.StdOut) { Write-Log $res.StdOut.TrimEnd() }
    if ($res.StdErr) { Write-Log $res.StdErr.TrimEnd() }

    if ($res.ExitCode -ne 0 -or -not (Test-Path -LiteralPath $outExePath -PathType Leaf)) {
        Write-Log ""
        Write-Log "BUILD FAILED (csc.exe exit code: $($res.ExitCode))."
        $txtBuildState.Text = "Failed (exit $($res.ExitCode))"
        return
    }

    $exeKb = [Math]::Round(((Get-Item -LiteralPath $outExePath).Length / 1KB), 1)
    Write-Log "SUCCESS: Built self-contained embedded EXE: $outExePath ($exeKb KB)"

    if ($compileIss) {
        Write-Log ""
        Write-Log "Compiling Inno Setup installer with $($script:IsccExe) ..."
        $isccRes = Invoke-NativeTool -FilePath $script:IsccExe -Arguments "`"$issPath`"" -WorkingDirectory $installerDir
        if ($isccRes.StdOut) { Write-Log $isccRes.StdOut.TrimEnd() }
        if ($isccRes.StdErr) { Write-Log $isccRes.StdErr.TrimEnd() }

        $setupExe = Join-Path $installerDir "$exeName-Setup-$exactVer.exe"
        if ($isccRes.ExitCode -eq 0 -and (Test-Path -LiteralPath $setupExe -PathType Leaf)) {
            $setupKb = [Math]::Round(((Get-Item -LiteralPath $setupExe).Length / 1KB), 1)
            Write-Log "SUCCESS: Built installer $setupExe ($setupKb KB)"
            $txtBuildState.Text = "Done ($exeKb KB EXE + Setup)"
        }
        else {
            Write-Log "INSTALLER FAILED (ISCC exit code: $($isccRes.ExitCode))."
            $txtBuildState.Text = "EXE OK ($exeKb KB), Setup failed"
        }
    }
    else {
        $txtBuildState.Text = "Done ($exeKb KB)"
    }
}

# Theme & Window Chrome Event Wiring
Apply-ActiveTheme

$window.Add_SourceInitialized({ Apply-ActiveTheme })

$prefHandler = [Microsoft.Win32.UserPreferenceChangedEventHandler]{
    param($sender, $e)
    if ($script:CurrentThemeMode -eq 'Auto') {
        $window.Dispatcher.Invoke([Action]{
            Apply-ActiveTheme
        })
    }
}
[Microsoft.Win32.SystemEvents]::add_UserPreferenceChanged($prefHandler)
$window.Add_Closed({
    [Microsoft.Win32.SystemEvents]::remove_UserPreferenceChanged($prefHandler)
})

$rbThemeAuto.Add_Checked({
    $script:CurrentThemeMode = 'Auto'
    Apply-ActiveTheme
})
$rbThemeDark.Add_Checked({
    $script:CurrentThemeMode = 'Dark'
    Apply-ActiveTheme
})
$rbThemeLight.Add_Checked({
    $script:CurrentThemeMode = 'Light'
    Apply-ActiveTheme
})

# Builder Event Handlers
$btnBrowsePs1.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Select PowerShell 7 Script to Embed'
    $dlg.Filter = 'PowerShell Scripts (*.ps1)|*.ps1|All Files (*.*)|*.*'
    if ($dlg.ShowDialog($window) -eq $true) {
        $txtPs1Path.Text = $dlg.FileName
        $base = [IO.Path]::GetFileNameWithoutExtension($dlg.FileName)
        $txtExeName.Text = $base
        $txtAppTitle.Text = $base
        Sync-Ps1Metadata -Path $dlg.FileName -ForceFields -LogDetection
    }
})

$txtPs1Path.Add_LostFocus({
    $p = $txtPs1Path.Text.Trim()
    if (-not [string]::IsNullOrWhiteSpace($p) -and (Test-Path -LiteralPath $p -PathType Leaf) -and ($script:LastLoadedPs1Path -ne $p)) {
        $base = [IO.Path]::GetFileNameWithoutExtension($p)
        if ([string]::IsNullOrWhiteSpace($txtExeName.Text) -or $txtExeName.Text.Trim() -eq 'MyApp') {
            $txtExeName.Text = $base
        }
        if ([string]::IsNullOrWhiteSpace($txtAppTitle.Text)) {
            $txtAppTitle.Text = $base
        }
        Sync-Ps1Metadata -Path $p -ForceFields -LogDetection
    }
})

$btnBrowseIcon.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Select Application Icon (.ico)'
    $dlg.Filter = 'Icon Files (*.ico)|*.ico|All Files (*.*)|*.*'
    $ps1Dir = if (-not [string]::IsNullOrWhiteSpace($txtPs1Path.Text)) { Split-Path -Parent $txtPs1Path.Text.Trim() } else { '' }
    if ($ps1Dir -and (Test-Path -LiteralPath $ps1Dir -PathType Container)) {
        $dlg.InitialDirectory = $ps1Dir
    }
    if ($dlg.ShowDialog($window) -eq $true) {
        $txtIconPath.Text = $dlg.FileName
        Update-IconPreview
    }
})

$btnClearIcon.Add_Click({
    $txtIconPath.Text = ''
    $imgIconPreview.Source = $null
})

$txtIconPath.Add_LostFocus({ Update-IconPreview })

$btnBrowseLicense.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Select License File'
    $dlg.Filter = 'License Files (LICENSE*;*.txt;*.md;*.rtf)|LICENSE*;*.txt;*.md;*.rtf|All Files (*.*)|*.*'
    $ps1Dir = if (-not [string]::IsNullOrWhiteSpace($txtPs1Path.Text)) { Split-Path -Parent $txtPs1Path.Text.Trim() } else { '' }
    if ($ps1Dir -and (Test-Path -LiteralPath $ps1Dir -PathType Container)) {
        $dlg.InitialDirectory = $ps1Dir
    }
    if ($dlg.ShowDialog($window) -eq $true) {
        $txtLicensePath.Text = $dlg.FileName
        $script:LastAutoSetLicense = $null
    }
})

$btnClearLicense.Add_Click({
    $txtLicensePath.Text = ''
    $script:LastAutoSetLicense = '__CLEARED__'
})

$btnBrowseReadme.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Select README File'
    $dlg.Filter = 'README Files (README*;*.md;*.txt;*.rst)|README*;*.md;*.txt;*.rst|All Files (*.*)|*.*'
    $ps1Dir = if (-not [string]::IsNullOrWhiteSpace($txtPs1Path.Text)) { Split-Path -Parent $txtPs1Path.Text.Trim() } else { '' }
    if ($ps1Dir -and (Test-Path -LiteralPath $ps1Dir -PathType Container)) {
        $dlg.InitialDirectory = $ps1Dir
    }
    if ($dlg.ShowDialog($window) -eq $true) {
        $txtReadmePath.Text = $dlg.FileName
        $script:LastAutoSetReadme = $null
    }
})

$btnClearReadme.Add_Click({
    $txtReadmePath.Text = ''
    $script:LastAutoSetReadme = '__CLEARED__'
})

$btnBrowseOut.Add_Click({
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = 'Select output folder for app, source, and installer'
    if ($dlg.PSObject.Properties['UseDescriptionForTitle']) {
        $dlg.UseDescriptionForTitle = $true
    }
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
        $txtOutDir.Text = $dlg.SelectedPath
    }
})

$chkGenIss.Add_Click({
    $genEnabled = [bool]$chkGenIss.IsChecked
    $chkIncludePs1.IsEnabled    = $genEnabled
    $chkLicensePrompt.IsEnabled = $genEnabled
    $compileEnabled = $genEnabled -and ($null -ne $script:IsccExe)
    $chkCompileIss.IsEnabled = $compileEnabled
    if (-not $compileEnabled) { $chkCompileIss.IsChecked = $false }
})

$btnGenerateOnly.Add_Click({ Invoke-BuildEmbeddedExe })
$btnBuildExe.Add_Click({ Invoke-BuildEmbeddedExe -Compile })

$btnOpenOut.Add_Click({
    $target = if ($script:LastOutRoot -and (Test-Path -LiteralPath $script:LastOutRoot)) {
        $script:LastOutRoot
    }
    elseif (Test-Path -LiteralPath $txtOutDir.Text.Trim()) {
        $txtOutDir.Text.Trim()
    }
    else {
        $null
    }
    if ($target) {
        Start-Process -FilePath 'explorer.exe' -ArgumentList "`"$target`""
    }
    else {
        Write-Log '[Info] Output folder does not exist yet.'
    }
})

$btnClearLog.Add_Click({ $txtLog.Clear() })

$window.Add_ContentRendered({
    Find-BuildTools
    Apply-ActiveTheme
    $edition = if ($PSVersionTable.PSEdition -eq 'Core') { 'PowerShell' } else { 'Windows PowerShell' }
    Write-Log "PwshHost Studio ready (running on $edition $($PSVersionTable.PSVersion))."
    if ($script:CscExe) { Write-Log "Compiler: $($script:CscExe)" }
    if ($script:IsccExe) {
        Write-Log "Inno Setup: $($script:IsccExe)"
    }
    else {
        Write-Log "Inno Setup: not detected (Setup.iss will still be generated so you can compile it later)."
    }
})

[void]$window.ShowDialog()

