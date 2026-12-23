<#PSScriptInfo

.VERSION 1.1.1

.GUID c746ac52-9bd0-4ae0-9854-fc3ab9918821

.AUTHOR waresoft

.COMPANYNAME waresoft

.COPYRIGHT Licensed under the MIT License — Copyright (c) 2026 Danny Wareham (waresoft / 2civics)

.TAGS PowerShell PowerShell7 PwshHost EXE Wrapper InnoSetup Packaging GUI Windows ScriptBuilder

.LICENSEURI https://opensource.org/licenses/MIT

.PROJECTURI https://github.com/2civics/PwshHost-Studio

.RELEASENOTES
- v1.1.1
- Fixed PowerShell script (.ps1) Authenticode re-signing where stale or stacked `# SIG #` blocks were not stripped, causing updated scripts to report `NotSigned` despite containing a signature block.
- Updated script staging (`Copy-ScriptAsUtf8Bom`) to strictly validate UTF-8/UTF-16 encoding, normalize line endings to Windows CRLF, strip all trailing signature blocks, and output clean UTF-8 with BOM before signing.
- Added post-sign script verification (`Assert-ScriptSignatureValid`) checking UTF-8 BOM integrity, single trailing signature block structure, `Get-AuthenticodeSignature` (`Valid` + RFC 3161 timestamp), and `signtool.exe verify /pa /q`.
- Re-verifies the final in-place source `.ps1` file after replacing it from the temp file and logs verified signer details for both in-place and staged `.ps1` builds.

- v1.1.0
- Added optional Authenticode code signing via Azure Artifact Signing (signtool.exe + Azure.CodeSigning.Dlib.dll), configurable for any user with no hardcoded account info.
- Saves signing settings per user at %LOCALAPPDATA%\PwshHostStudio\signing-config.json so personal Azure details stay out of Git repos.
- Supports entering Endpoint URI, Account Name, and Certificate Profile Name inline (writes metadata.generated.json with an option to restrict auth to Azure CLI) or browsing to an existing metadata.json file.
- Signs outputs in sequence during Build Embedded .EXE: .ps1 (UTF-8 with BOM), compiled .EXE (with /d and optional /du), and Inno Setup installer plus uninstaller (SignedUninstaller=yes via /Sazsign), verifying each signature and RFC 3161 timestamp.
- Defaults to signing a staged .ps1 copy in app\; adds an optional setting to sign the original source .ps1 in place first via a verified temp file (strips stale trailing # SIG # blocks before re-signing and only replaces the original after verification passes).
- Auto-fills Project URL (/du) from each script's #PSScriptInfo .PROJECTURI instead of saving one static URL globally, while preserving manual per-script edits.
- Auto-detects x64 signtool.exe (skipping SDK 10.0.20348), Azure.CodeSigning.Dlib.dll, and Azure CLI, with manual path overrides, a Check Signing Tools button, and a header status badge.
- Fixed the Code Signing Settings expander by pinning Save Settings, Clear Saved, and Check Signing Tools outside the scroll area and auto-resizing the window within the active monitor's work area when expanded.
- Removed the post-install [Run] launch entry from generated per-user Setup.iss files to avoid launch errors when an installer packages a requireAdministrator executable.
- Initial release of PwshHost Studio (run from PowerShell 5.1 or 7.x to build PowerShell 7.x .exe wrappers).
- v1.0.0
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
        Width="900" Height="870" MinWidth="800" MinHeight="740"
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
                            BorderThickness="1" CornerRadius="12" Padding="10,3" Margin="0,0,6,0">
                        <TextBlock x:Name="txtIsccBadge" Text="Checking ISCC..." FontSize="11"
                                   Foreground="{Binding BadgeNeutralFgBrush, Source={StaticResource Theme}}"/>
                    </Border>
                    <Border x:Name="brdSignBadge"
                            Background="{Binding BadgeNeutralBgBrush, Source={StaticResource Theme}}"
                            BorderBrush="{Binding BadgeNeutralBdBrush, Source={StaticResource Theme}}"
                            BorderThickness="1" CornerRadius="12" Padding="10,3">
                        <TextBlock x:Name="txtSignBadge" Text="Signing off" FontSize="11"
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

                <Border Height="1" Background="{Binding BorderSubBrush, Source={StaticResource Theme}}" Margin="0,8,0,8"/>

                <DockPanel Margin="0,0,0,4">
                    <TextBlock DockPanel.Dock="Right" x:Name="txtSignSummary" Text="Off"
                               FontSize="11.5" VerticalAlignment="Center"
                               Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}" Margin="10,0,0,0"/>
                    <CheckBox x:Name="chkEnableSigning" IsChecked="False"
                              Content="Enable Authenticode code signing (Azure Artifact Signing)"/>
                </DockPanel>

                <Expander x:Name="expSigning" IsExpanded="False" Margin="0,4,0,0"
                          Background="{Binding BgInputBrush, Source={StaticResource Theme}}"
                          Foreground="{Binding FgMainBrush, Source={StaticResource Theme}}"
                          BorderBrush="{Binding BorderSubBrush, Source={StaticResource Theme}}"
                          BorderThickness="1" Padding="8,6">
                    <Expander.Header>
                        <TextBlock Text="Code Signing Settings (stored per-user, never inside repo)"
                                   FontSize="12" FontWeight="SemiBold"
                                   Foreground="{Binding FgMainBrush, Source={StaticResource Theme}}"/>
                    </Expander.Header>
                    <DockPanel Margin="0,6,0,0" LastChildFill="True">
                        <DockPanel DockPanel.Dock="Bottom" Margin="0,8,0,0">
                            <StackPanel DockPanel.Dock="Left" Orientation="Horizontal">
                                <Button x:Name="btnSaveSignCfg" Style="{StaticResource DarkBtn}" Content="Save Settings" Margin="0,0,6,0"/>
                                <Button x:Name="btnResetSignCfg" Style="{StaticResource DarkBtn}" Content="Clear Saved" Margin="0,0,6,0"/>
                                <Button x:Name="btnCheckSignTools" Style="{StaticResource DarkBtn}" Content="Check Signing Tools"/>
                            </StackPanel>
                            <TextBlock x:Name="txtSignCfgPath" FontSize="10.5" VerticalAlignment="Center"
                                       HorizontalAlignment="Right" TextTrimming="CharacterEllipsis" Margin="10,0,0,0"
                                       Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}"/>
                        </DockPanel>
                        <ScrollViewer x:Name="svSigningFields" VerticalScrollBarVisibility="Auto">
                            <StackPanel Margin="0,0,6,0">
                            <WrapPanel Margin="0,0,0,4">
                                <CheckBox x:Name="chkSignPs1" IsChecked="True" Margin="0,0,16,0"
                                          Content="Sign .ps1 (UTF-8 BOM)"
                                          ToolTip="Authenticode-signs the script before building/packing. By default signs a staged copy in app\; enable the option below to sign the original source .ps1 in place."/>
                                <CheckBox x:Name="chkSignExe" IsChecked="True" Margin="0,0,16,0"
                                          Content="Sign compiled .EXE"
                                          ToolTip="Signs the built launcher .exe before Inno Setup packages it."/>
                                <CheckBox x:Name="chkSignInstaller" IsChecked="True"
                                          Content="Sign Setup &amp; uninstaller"
                                          ToolTip="Adds SignTool=azsign and SignedUninstaller=yes to Setup.iss and verifies the compiled installer."/>
                            </WrapPanel>
                            <CheckBox x:Name="chkSignPs1InPlace" IsChecked="False" Margin="18,0,0,6"
                                      Content="Sign source .ps1 in place first (leave original signed before EXE &amp; Setup)"
                                      ToolTip="Converts to UTF-8 with BOM and signs the original .ps1 in its current folder first (via a verified temp file), then embeds and packs that signed file directly."/>

                            <WrapPanel Margin="0,0,0,6">
                                <RadioButton x:Name="rbSignInline" Style="{StaticResource ManifestRadio}"
                                             GroupName="SignMode" IsChecked="True" Margin="0,0,18,0"
                                             Content="Enter Azure Artifact Signing info"/>
                                <RadioButton x:Name="rbSignMetaFile" Style="{StaticResource ManifestRadio}"
                                             GroupName="SignMode"
                                             Content="Use existing metadata.json file"/>
                            </WrapPanel>

                            <Grid x:Name="pnlSignInline" Margin="0,0,0,6">
                                <Grid.RowDefinitions>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="Auto"/>
                                </Grid.RowDefinitions>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="110"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="95"/>
                                    <ColumnDefinition Width="*"/>
                                </Grid.ColumnDefinitions>

                                <TextBlock Grid.Row="0" Grid.Column="0" Text="Endpoint URI" VerticalAlignment="Center"
                                           Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}" Margin="0,0,0,6"/>
                                <TextBox   Grid.Row="0" Grid.Column="1" Grid.ColumnSpan="3" x:Name="txtSignEndpoint" Margin="0,0,0,6"
                                           ToolTip="Exact regional Account URI from Azure Artifact Signing Overview (e.g. https://eus.codesigning.azure.net/)."/>

                                <TextBlock Grid.Row="1" Grid.Column="0" Text="Account Name" VerticalAlignment="Center"
                                           Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}" Margin="0,0,0,6"/>
                                <TextBox   Grid.Row="1" Grid.Column="1" x:Name="txtSignAccount" Margin="0,0,12,6"
                                           ToolTip="Your Azure Artifact Signing account resource name."/>

                                <TextBlock Grid.Row="1" Grid.Column="2" Text="Profile Name" VerticalAlignment="Center"
                                           Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}" Margin="0,0,0,6"/>
                                <TextBox   Grid.Row="1" Grid.Column="3" x:Name="txtSignProfile" Margin="0,0,0,6"
                                           ToolTip="Your active Public Trust certificate profile name."/>

                                <CheckBox  Grid.Row="2" Grid.Column="0" Grid.ColumnSpan="4" x:Name="chkExcludeUnusedCreds" IsChecked="True"
                                           Content="Exclude unused Azure credentials (use Azure CLI login only)"
                                           ToolTip="Writes ExcludeCredentials into the generated metadata JSON so DefaultAzureCredential uses AzureCliCredential without hanging or picking a different cached account."/>
                            </Grid>

                            <Grid x:Name="pnlSignMetaFile" Visibility="Collapsed" Margin="0,0,0,6">
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="110"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>

                                <TextBlock Grid.Column="0" Text="metadata.json" VerticalAlignment="Center"
                                           Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}"/>
                                <TextBox   Grid.Column="1" x:Name="txtSignMetaPath" Margin="0,0,8,0"
                                           ToolTip="Path to your own metadata.json containing Endpoint, CodeSigningAccountName, and CertificateProfileName."/>
                                <StackPanel Grid.Column="2" Orientation="Horizontal">
                                    <Button x:Name="btnBrowseSignMeta" Style="{StaticResource DarkBtn}" Content="Browse..." Width="82" Margin="0,0,6,0"/>
                                    <Button x:Name="btnClearSignMeta" Style="{StaticResource DarkBtn}" Content="Clear" Width="54"/>
                                </StackPanel>
                            </Grid>

                            <Border Height="1" Background="{Binding BorderSubBrush, Source={StaticResource Theme}}" Margin="0,2,0,6"/>

                            <Grid Margin="0,0,0,6">
                                <Grid.RowDefinitions>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="Auto"/>
                                    <RowDefinition Height="Auto"/>
                                </Grid.RowDefinitions>
                                <Grid.ColumnDefinitions>
                                    <ColumnDefinition Width="110"/>
                                    <ColumnDefinition Width="*"/>
                                    <ColumnDefinition Width="Auto"/>
                                </Grid.ColumnDefinitions>

                                <TextBlock Grid.Row="0" Grid.Column="0" Text="Timestamp URL" VerticalAlignment="Center"
                                           Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}" Margin="0,0,0,6"/>
                                <TextBox   Grid.Row="0" Grid.Column="1" Grid.ColumnSpan="2" x:Name="txtSignTimestamp"
                                           Text="http://timestamp.acs.microsoft.com" Margin="0,0,0,6"
                                           ToolTip="RFC 3161 SHA-256 timestamp server. Required because Artifact Signing certificates expire after 3 days."/>

                                <TextBlock Grid.Row="1" Grid.Column="0" Text="Project URL (/du)" VerticalAlignment="Center"
                                           Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}" Margin="0,0,0,6"/>
                                <TextBox   Grid.Row="1" Grid.Column="1" Grid.ColumnSpan="2" x:Name="txtSignUrl" Margin="0,0,0,6"
                                           ToolTip="Optional /du URL for signed .EXE and Setup installer (not applied to .ps1 files). Auto-filled per script from #PSScriptInfo .PROJECTURI; not saved globally."/>

                                <TextBlock Grid.Row="2" Grid.Column="0" Text="signtool.exe" VerticalAlignment="Center"
                                           Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}" Margin="0,0,0,6"/>
                                <TextBox   Grid.Row="2" Grid.Column="1" x:Name="txtSignToolPath" Margin="0,0,8,6"
                                           ToolTip="Leave blank to auto-detect the newest compatible x64 Windows SDK signtool.exe (skips 10.0.20348)."/>
                                <Button    Grid.Row="2" Grid.Column="2" x:Name="btnBrowseSignTool" Style="{StaticResource DarkBtn}"
                                           Content="Browse..." Width="82" Margin="0,0,0,6"/>

                                <TextBlock Grid.Row="3" Grid.Column="0" Text="Signing Dlib DLL" VerticalAlignment="Center"
                                           Foreground="{Binding FgMutedBrush, Source={StaticResource Theme}}"/>
                                <TextBox   Grid.Row="3" Grid.Column="1" x:Name="txtSignDlibPath" Margin="0,0,8,0"
                                           ToolTip="Leave blank to auto-detect Azure.CodeSigning.Dlib.dll (x64)."/>
                                <Button    Grid.Row="3" Grid.Column="2" x:Name="btnBrowseDlib" Style="{StaticResource DarkBtn}"
                                           Content="Browse..." Width="82"/>
                            </Grid>

                            </StackPanel>
                        </ScrollViewer>
                    </DockPanel>
                </Expander>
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
$chkCompileIss         = $window.FindName('chkCompileIss')
$brdSignBadge          = $window.FindName('brdSignBadge')
$txtSignBadge          = $window.FindName('txtSignBadge')
$txtSignSummary        = $window.FindName('txtSignSummary')
$chkEnableSigning      = $window.FindName('chkEnableSigning')
$expSigning            = $window.FindName('expSigning')
$svSigningFields       = $window.FindName('svSigningFields')
$chkSignPs1            = $window.FindName('chkSignPs1')
$chkSignPs1InPlace     = $window.FindName('chkSignPs1InPlace')
$chkSignExe            = $window.FindName('chkSignExe')
$chkSignInstaller      = $window.FindName('chkSignInstaller')
$rbSignInline          = $window.FindName('rbSignInline')
$rbSignMetaFile        = $window.FindName('rbSignMetaFile')
$pnlSignInline         = $window.FindName('pnlSignInline')
$pnlSignMetaFile       = $window.FindName('pnlSignMetaFile')
$txtSignEndpoint       = $window.FindName('txtSignEndpoint')
$txtSignAccount        = $window.FindName('txtSignAccount')
$txtSignProfile        = $window.FindName('txtSignProfile')
$chkExcludeUnusedCreds = $window.FindName('chkExcludeUnusedCreds')
$txtSignMetaPath       = $window.FindName('txtSignMetaPath')
$btnBrowseSignMeta     = $window.FindName('btnBrowseSignMeta')
$btnClearSignMeta      = $window.FindName('btnClearSignMeta')
$txtSignTimestamp      = $window.FindName('txtSignTimestamp')
$txtSignUrl            = $window.FindName('txtSignUrl')
$txtSignToolPath       = $window.FindName('txtSignToolPath')
$btnBrowseSignTool     = $window.FindName('btnBrowseSignTool')
$txtSignDlibPath       = $window.FindName('txtSignDlibPath')
$btnBrowseDlib         = $window.FindName('btnBrowseDlib')
$btnSaveSignCfg        = $window.FindName('btnSaveSignCfg')
$btnResetSignCfg       = $window.FindName('btnResetSignCfg')
$btnCheckSignTools     = $window.FindName('btnCheckSignTools')
$txtSignCfgPath        = $window.FindName('txtSignCfgPath')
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
$script:SignToolExe          = $null
$script:SignDlibDll          = $null
$script:AzCliExe             = $null
$script:DefaultTimestampUrl  = 'http://timestamp.acs.microsoft.com'
$script:SigningConfigDir     = Join-Path $env:LOCALAPPDATA 'PwshHostStudio'
$script:SigningConfigPath    = Join-Path $script:SigningConfigDir 'signing-config.json'
$script:GeneratedMetaPath    = Join-Path $script:SigningConfigDir 'metadata.generated.json'
$script:WinHeightBeforeSign  = $null
$script:WinTopBeforeSign     = $null
$script:LastOutRoot          = $null
$script:LastLoadedPs1Path    = $null
$script:DetectedPs1Guid      = $null
$script:DetectedPs1Version   = $null
$script:DetectedPs1Copyright = $null
$script:DetectedPs1License   = $null
$script:DetectedPs1Readme     = $null
$script:DetectedPs1ProjectUri = $null
$script:LastAutoSetVersion    = $null
$script:LastAutoSetCopyright  = $null
$script:LastAutoSetLicense    = $null
$script:LastAutoSetReadme     = $null
$script:LastAutoSetProjectUri = $null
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

    if ($null -eq $brdSignBadge -or $null -eq $txtSignBadge) { return }

    if (-not [bool]$chkEnableSigning.IsChecked) {
        $txtSignBadge.Text = 'Signing off'
        $txtSignBadge.ToolTip = 'Enable Authenticode code signing below to sign outputs.'
        $txtSignBadge.Foreground  = $themeMgr.BadgeNeutralFgBrush
        $brdSignBadge.Background  = $themeMgr.BadgeNeutralBgBrush
        $brdSignBadge.BorderBrush = $themeMgr.BadgeNeutralBdBrush
        if ($txtSignSummary) { $txtSignSummary.Text = 'Off' }
        return
    }

    $cfgReady = $false
    $summaryLabel = 'Incomplete config'
    if ([bool]$rbSignMetaFile.IsChecked) {
        $mp = $txtSignMetaPath.Text.Trim()
        if (-not [string]::IsNullOrWhiteSpace($mp) -and (Test-Path -LiteralPath $mp -PathType Leaf)) {
            $cfgReady = $true
            $summaryLabel = "File: $([IO.Path]::GetFileName($mp))"
        }
        else {
            $summaryLabel = 'Select metadata.json'
        }
    }
    else {
        $ep  = $txtSignEndpoint.Text.Trim()
        $acc = $txtSignAccount.Text.Trim()
        $prf = $txtSignProfile.Text.Trim()
        if ((-not [string]::IsNullOrWhiteSpace($ep)) -and (-not [string]::IsNullOrWhiteSpace($acc)) -and (-not [string]::IsNullOrWhiteSpace($prf))) {
            $cfgReady = $true
            $summaryLabel = "$acc / $prf"
        }
        else {
            $summaryLabel = 'Enter Endpoint / Account / Profile'
        }
    }

    if ($txtSignSummary) { $txtSignSummary.Text = $summaryLabel }

    $missing = New-Object System.Collections.Generic.List[string]
    if (-not $script:SignToolExe) { [void]$missing.Add('signtool.exe') }
    if (-not $script:SignDlibDll) { [void]$missing.Add('Azure.CodeSigning.Dlib.dll') }
    if (-not $cfgReady)           { [void]$missing.Add('Azure config') }

    if ($missing.Count -eq 0) {
        $txtSignBadge.Text = 'Signing ready'
        $txtSignBadge.ToolTip = "signtool: $($script:SignToolExe)`ndlib: $($script:SignDlibDll)"
        $txtSignBadge.Foreground  = $themeMgr.BadgeOkFgBrush
        $brdSignBadge.Background  = $themeMgr.BadgeOkBgBrush
        $brdSignBadge.BorderBrush = $themeMgr.BadgeOkBdBrush
    }
    else {
        $txtSignBadge.Text = 'Signing incomplete'
        $txtSignBadge.ToolTip = 'Missing: ' + ($missing -join ', ')
        $txtSignBadge.Foreground  = $themeMgr.BadgeWarnFgBrush
        $brdSignBadge.Background  = $themeMgr.BadgeWarnBgBrush
        $brdSignBadge.BorderBrush = $themeMgr.BadgeWarnBdBrush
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
    if ($window -and $window.IsVisible) {
        $window.Dispatcher.Invoke([Action]{}, [System.Windows.Threading.DispatcherPriority]::Background)
    }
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
        ProjectUri        = $null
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

    # 4. Extract Project URI from #PSScriptInfo .PROJECTURI (must be an absolute http/https URL)
    $scriptInfoMatch = [regex]::Match($text, '(?is)<#PSScriptInfo\b(.*?)#>')
    if ($scriptInfoMatch.Success) {
        $uriMatch = [regex]::Match($scriptInfoMatch.Groups[1].Value, '(?im)^\s*\.PROJECTURI\s+(\S+)\s*$')
        if ($uriMatch.Success) {
            $rawUri = $uriMatch.Groups[1].Value.Trim()
            [Uri]$parsedProjectUri = $null
            if ([Uri]::TryCreate($rawUri, [UriKind]::Absolute, [ref]$parsedProjectUri) -and
                ($parsedProjectUri.Scheme -eq 'http' -or $parsedProjectUri.Scheme -eq 'https')) {
                $result.ProjectUri = $rawUri
            }
        }
    }

    # 5. Detect nearby LICENSE and README files in the same directory as the .ps1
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
        $script:DetectedPs1Guid       = $null
        $script:DetectedPs1Version    = $null
        $script:DetectedPs1Copyright  = $null
        $script:DetectedPs1ProjectUri = $null
        $script:DetectedPs1License    = $null
        $script:DetectedPs1Readme     = $null
        return
    }

    $isNewFile = ($script:LastLoadedPs1Path -ne $trimmed)
    if ($isNewFile) {
        $script:LastAutoSetLicense = $null
        $script:LastAutoSetReadme  = $null
    }

    $meta = Get-Ps1Metadata -Path $trimmed
    $script:DetectedPs1Guid       = $meta.Guid
    $script:DetectedPs1Version    = $meta.Version
    $script:DetectedPs1Copyright  = $meta.Copyright
    $script:DetectedPs1ProjectUri = $meta.ProjectUri
    $script:DetectedPs1License    = $meta.LicenseFile
    $script:DetectedPs1Readme     = $meta.ReadmeFile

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

    # Sync Project URL (/du) field from #PSScriptInfo .PROJECTURI
    if ($null -ne $txtSignUrl) {
        $currentUri = $txtSignUrl.Text.Trim()
        $canUpdateUri = $ForceFields -or
                        $isNewFile -or
                        [string]::IsNullOrWhiteSpace($currentUri) -or
                        ($currentUri -eq $script:LastAutoSetProjectUri)

        if ($meta.ProjectUri) {
            if ($canUpdateUri) {
                $txtSignUrl.Text = $meta.ProjectUri
                $script:LastAutoSetProjectUri = $meta.ProjectUri
            }
        }
        elseif (($isNewFile -and $ForceFields) -or (-not [string]::IsNullOrWhiteSpace($script:LastAutoSetProjectUri) -and ($currentUri -eq $script:LastAutoSetProjectUri))) {
            $txtSignUrl.Text = ''
            $script:LastAutoSetProjectUri = $null
        }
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
        if ($meta.ProjectUri) {
            Write-Log "Detected Project URL (/du)  : $($meta.ProjectUri)"
        }
        else {
            Write-Log "Detected Project URL (/du)  : (none found in #PSScriptInfo)"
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

    Find-SigningTools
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
__SIGN_LINES__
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

function Update-SigningUiState {
    if ($null -eq $pnlSignInline -or $null -eq $pnlSignMetaFile) { return }
    $isMeta = [bool]$rbSignMetaFile.IsChecked
    $pnlSignInline.Visibility   = if ($isMeta) { 'Collapsed' } else { 'Visible' }
    $pnlSignMetaFile.Visibility = if ($isMeta) { 'Visible' } else { 'Collapsed' }

    $enabled = [bool]$chkEnableSigning.IsChecked
    $genEnabled = [bool]$chkGenIss.IsChecked
    $chkSignPs1.IsEnabled        = $enabled
    if ($chkSignPs1InPlace) {
        $chkSignPs1InPlace.IsEnabled = $enabled -and [bool]$chkSignPs1.IsChecked
    }
    $chkSignExe.IsEnabled        = $enabled
    $chkSignInstaller.IsEnabled  = $enabled -and $genEnabled
    Update-ToolBadges
}

function Find-SigningTools {
    # 1. signtool.exe (override -> newest compatible x64 Windows SDK excluding 10.0.20348 -> PATH)
    $script:SignToolExe = $null
    $stOverride = if ($txtSignToolPath) { $txtSignToolPath.Text.Trim() } else { '' }
    if (-not [string]::IsNullOrWhiteSpace($stOverride)) {
        if (Test-Path -LiteralPath $stOverride -PathType Leaf) {
            $script:SignToolExe = (Resolve-Path -LiteralPath $stOverride).Path
        }
    }
    else {
        $sdkRoots = @()
        if (${env:ProgramFiles(x86)}) { $sdkRoots += (Join-Path ${env:ProgramFiles(x86)} 'Windows Kits\10\bin') }
        if ($env:ProgramFiles)        { $sdkRoots += (Join-Path $env:ProgramFiles 'Windows Kits\10\bin') }
        $sdkCandidates = New-Object System.Collections.Generic.List[object]
        foreach ($root in ($sdkRoots | Select-Object -Unique)) {
            if (-not (Test-Path -LiteralPath $root -PathType Container)) { continue }
            Get-ChildItem -LiteralPath $root -Filter 'signtool.exe' -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
                if ($_.FullName -match '\\(\d+\.\d+\.\d+\.\d+)\\x64\\signtool\.exe$') {
                    $verStr = $Matches[1]
                    if ($verStr -notlike '10.0.20348.*') {
                        try {
                            $v = [version]$verStr
                            [void]$sdkCandidates.Add([PSCustomObject]@{ Path = $_.FullName; Version = $v })
                        }
                        catch { }
                    }
                }
            }
        }
        $bestSdk = $sdkCandidates | Sort-Object Version -Descending | Select-Object -First 1
        if ($bestSdk) {
            $script:SignToolExe = $bestSdk.Path
        }
        else {
            $cmdSt = Get-Command 'signtool.exe' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
            if ($cmdSt -and $cmdSt.Source) { $script:SignToolExe = $cmdSt.Source }
        }
    }

    # 2. Azure.CodeSigning.Dlib.dll (override -> standard WinGet/Microsoft/NuGet locations, prefer x64)
    $script:SignDlibDll = $null
    $dlOverride = if ($txtSignDlibPath) { $txtSignDlibPath.Text.Trim() } else { '' }
    if (-not [string]::IsNullOrWhiteSpace($dlOverride)) {
        if (Test-Path -LiteralPath $dlOverride -PathType Leaf) {
            $script:SignDlibDll = (Resolve-Path -LiteralPath $dlOverride).Path
        }
    }
    else {
        $dlibHits = New-Object System.Collections.Generic.List[string]
        $seenDlib = New-Object 'System.Collections.Generic.HashSet[string]' ([System.StringComparer]::OrdinalIgnoreCase)
        $addDlib = {
            param([string]$Candidate)
            if ($Candidate -and (Test-Path -LiteralPath $Candidate -PathType Leaf) -and $seenDlib.Add($Candidate)) {
                [void]$dlibHits.Add($Candidate)
            }
        }

        if ($env:LOCALAPPDATA) {
            & $addDlib (Join-Path $env:LOCALAPPDATA 'Microsoft\MicrosoftArtifactSigningClientTools\Azure.CodeSigning.Dlib.dll')
            $localMs = Join-Path $env:LOCALAPPDATA 'Microsoft'
            if (Test-Path -LiteralPath $localMs -PathType Container) {
                Get-ChildItem -LiteralPath $localMs -Filter 'Azure.CodeSigning.Dlib.dll' -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
                    & $addDlib $_.FullName
                }
            }
        }

        $pfRoots = @()
        if (${env:ProgramFiles(x86)}) { $pfRoots += ${env:ProgramFiles(x86)} }
        if ($env:ProgramFiles)        { $pfRoots += $env:ProgramFiles }
        foreach ($pf in ($pfRoots | Select-Object -Unique)) {
            if (-not (Test-Path -LiteralPath $pf -PathType Container)) { continue }
            Get-ChildItem -LiteralPath $pf -Directory -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match '(ArtifactSigning|TrustedSigning|CodeSigning)' } |
                ForEach-Object {
                    Get-ChildItem -LiteralPath $_.FullName -Filter 'Azure.CodeSigning.Dlib.dll' -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
                        & $addDlib $_.FullName
                    }
                }
        }

        if ($env:USERPROFILE) {
            Get-ChildItem -LiteralPath $env:USERPROFILE -Directory -ErrorAction SilentlyContinue |
                Where-Object { $_.Name -match '(ArtifactSigning|Trusted\.Signing)' } |
                ForEach-Object {
                    Get-ChildItem -LiteralPath $_.FullName -Filter 'Azure.CodeSigning.Dlib.dll' -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
                        & $addDlib $_.FullName
                    }
                }
            $nugetRoot = Join-Path $env:USERPROFILE '.nuget\packages'
            if (Test-Path -LiteralPath $nugetRoot -PathType Container) {
                foreach ($pkgName in @('microsoft.artifactsigning.client', 'microsoft.trusted.signing.client')) {
                    $pkgDir = Join-Path $nugetRoot $pkgName
                    if (Test-Path -LiteralPath $pkgDir -PathType Container) {
                        Get-ChildItem -LiteralPath $pkgDir -Filter 'Azure.CodeSigning.Dlib.dll' -Recurse -ErrorAction SilentlyContinue | ForEach-Object {
                            & $addDlib $_.FullName
                        }
                    }
                }
            }
        }

        $bestDlib = $dlibHits |
            Where-Object { $_ -notmatch '\\(x86|arm64)\\' } |
            Sort-Object {
                if ($_ -match '\\x64\\') { 0 }
                elseif ($_ -match 'MicrosoftArtifactSigningClientTools') { 1 }
                else { 2 }
            } |
            Select-Object -First 1
        if ($bestDlib) { $script:SignDlibDll = $bestDlib }
    }

    # 3. Azure CLI (az.cmd / az.exe)
    $script:AzCliExe = $null
    $cmdAz = Get-Command 'az.cmd', 'az.exe', 'az' -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($cmdAz -and $cmdAz.Source) {
        $script:AzCliExe = $cmdAz.Source
    }
    else {
        foreach ($azCand in @(
            'C:\Program Files\Microsoft SDKs\Azure\CLI2\wbin\az.cmd',
            'C:\Program Files (x86)\Microsoft SDKs\Azure\CLI2\wbin\az.cmd'
        )) {
            if (Test-Path -LiteralPath $azCand -PathType Leaf) {
                $script:AzCliExe = $azCand
                break
            }
        }
    }

    if ($script:ToolsChecked) { Update-ToolBadges }
}

function Get-SigningConfigObject {
    $ts = $txtSignTimestamp.Text.Trim()
    if ([string]::IsNullOrWhiteSpace($ts)) { $ts = $script:DefaultTimestampUrl }
    return [PSCustomObject]@{
        Enabled                = [bool]$chkEnableSigning.IsChecked
        SignPs1                = [bool]$chkSignPs1.IsChecked
        SignPs1InPlace         = [bool]$chkSignPs1InPlace.IsChecked
        SignExe                = [bool]$chkSignExe.IsChecked
        SignInstaller          = [bool]$chkSignInstaller.IsChecked
        Mode                   = if ([bool]$rbSignMetaFile.IsChecked) { 'MetadataFile' } else { 'Inline' }
        Endpoint               = $txtSignEndpoint.Text.Trim()
        CodeSigningAccountName = $txtSignAccount.Text.Trim()
        CertificateProfileName = $txtSignProfile.Text.Trim()
        ExcludeUnusedCreds     = [bool]$chkExcludeUnusedCreds.IsChecked
        MetadataPath           = $txtSignMetaPath.Text.Trim()
        TimestampUrl           = $ts
        DescriptionUrl         = $txtSignUrl.Text.Trim()
        SignToolPath           = $txtSignToolPath.Text.Trim()
        DlibPath               = $txtSignDlibPath.Text.Trim()
    }
}

function Save-SigningConfig {
    if (-not (Test-Path -LiteralPath $script:SigningConfigDir -PathType Container)) {
        New-Item -ItemType Directory -Path $script:SigningConfigDir -Force | Out-Null
    }
    $cfg = Get-SigningConfigObject
    # Project URL (/du) is per-script (auto-filled from .PROJECTURI), so do not persist one static URL
    $cfg.PSObject.Properties.Remove('DescriptionUrl')
    $json = $cfg | ConvertTo-Json -Depth 4
    [System.IO.File]::WriteAllText($script:SigningConfigPath, $json, $script:Utf8NoBom)
    if ($txtSignCfgPath) {
        $txtSignCfgPath.Text = $script:SigningConfigPath
        $txtSignCfgPath.ToolTip = $script:SigningConfigPath
    }
    Find-SigningTools
    Update-SigningUiState
    Write-Log "Saved signing settings to: $($script:SigningConfigPath)"
}

function Load-SigningConfig {
    if ($txtSignCfgPath) {
        $txtSignCfgPath.Text = $script:SigningConfigPath
        $txtSignCfgPath.ToolTip = $script:SigningConfigPath
    }
    if (-not (Test-Path -LiteralPath $script:SigningConfigPath -PathType Leaf)) {
        Update-SigningUiState
        return
    }
    try {
        $cfg = [System.IO.File]::ReadAllText($script:SigningConfigPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        if ($null -ne $cfg.Enabled)            { $chkEnableSigning.IsChecked = [bool]$cfg.Enabled }
        if ($null -ne $cfg.SignPs1)            { $chkSignPs1.IsChecked = [bool]$cfg.SignPs1 }
        if ($null -ne $cfg.SignPs1InPlace)     { $chkSignPs1InPlace.IsChecked = [bool]$cfg.SignPs1InPlace }
        if ($null -ne $cfg.SignExe)            { $chkSignExe.IsChecked = [bool]$cfg.SignExe }
        if ($null -ne $cfg.SignInstaller)      { $chkSignInstaller.IsChecked = [bool]$cfg.SignInstaller }
        if ($cfg.Mode -eq 'MetadataFile') {
            $rbSignMetaFile.IsChecked = $true
        }
        else {
            $rbSignInline.IsChecked = $true
        }
        if ($null -ne $cfg.Endpoint)               { $txtSignEndpoint.Text = [string]$cfg.Endpoint }
        if ($null -ne $cfg.CodeSigningAccountName) { $txtSignAccount.Text = [string]$cfg.CodeSigningAccountName }
        if ($null -ne $cfg.CertificateProfileName) { $txtSignProfile.Text = [string]$cfg.CertificateProfileName }
        if ($null -ne $cfg.ExcludeUnusedCreds)     { $chkExcludeUnusedCreds.IsChecked = [bool]$cfg.ExcludeUnusedCreds }
        if ($null -ne $cfg.MetadataPath)           { $txtSignMetaPath.Text = [string]$cfg.MetadataPath }
        if (-not [string]::IsNullOrWhiteSpace([string]$cfg.TimestampUrl)) {
            $txtSignTimestamp.Text = [string]$cfg.TimestampUrl
        }
        else {
            $txtSignTimestamp.Text = $script:DefaultTimestampUrl
        }
        # Project URL (/du) is intentionally not restored from global config; it auto-fills from each script's .PROJECTURI
        if ($null -ne $cfg.SignToolPath)           { $txtSignToolPath.Text = [string]$cfg.SignToolPath }
        if ($null -ne $cfg.DlibPath)               { $txtSignDlibPath.Text = [string]$cfg.DlibPath }
    }
    catch {
        Write-Log "[Warning] Could not load signing settings from $($script:SigningConfigPath): $($_.Exception.Message)"
    }
    Update-SigningUiState
}

function Reset-SigningConfig {
    foreach ($p in @($script:SigningConfigPath, $script:GeneratedMetaPath)) {
        if (Test-Path -LiteralPath $p -PathType Leaf) {
            Remove-Item -LiteralPath $p -Force -ErrorAction SilentlyContinue
        }
    }
    $chkEnableSigning.IsChecked      = $false
    $chkSignPs1.IsChecked            = $true
    $chkSignPs1InPlace.IsChecked     = $false
    $chkSignExe.IsChecked            = $true
    $chkSignInstaller.IsChecked      = $true
    $rbSignInline.IsChecked          = $true
    $txtSignEndpoint.Text            = ''
    $txtSignAccount.Text             = ''
    $txtSignProfile.Text             = ''
    $chkExcludeUnusedCreds.IsChecked = $true
    $txtSignMetaPath.Text            = ''
    $txtSignTimestamp.Text           = $script:DefaultTimestampUrl
    $txtSignUrl.Text                 = ''
    $script:LastAutoSetProjectUri    = $null
    $txtSignToolPath.Text            = ''
    $txtSignDlibPath.Text            = ''
    Find-SigningTools
    Update-SigningUiState
    Write-Log 'Cleared saved signing settings.'
}

function Resolve-SigningMetadata {
    $cfg = Get-SigningConfigObject
    if ($cfg.Mode -eq 'MetadataFile') {
        if ([string]::IsNullOrWhiteSpace($cfg.MetadataPath) -or -not (Test-Path -LiteralPath $cfg.MetadataPath -PathType Leaf)) {
            throw 'Select a valid metadata.json file under Code Signing Settings.'
        }
        $metaObj = [System.IO.File]::ReadAllText($cfg.MetadataPath, [System.Text.Encoding]::UTF8) | ConvertFrom-Json
        foreach ($key in @('Endpoint', 'CodeSigningAccountName', 'CertificateProfileName')) {
            if ([string]::IsNullOrWhiteSpace([string]$metaObj.$key)) {
                throw "metadata.json is missing required property: $key"
            }
        }
        $excludes = @()
        if ($null -ne $metaObj.ExcludeCredentials) {
            $excludes = @($metaObj.ExcludeCredentials | ForEach-Object { [string]$_ })
        }
        return [PSCustomObject]@{
            MetadataPath   = (Resolve-Path -LiteralPath $cfg.MetadataPath).Path
            RequiresAzCli  = ($excludes -notcontains 'AzureCliCredential')
            TimestampUrl   = $cfg.TimestampUrl
            DescriptionUrl = $cfg.DescriptionUrl
            Mode           = 'MetadataFile'
        }
    }

    foreach ($pair in @(
        @{ Name = 'Endpoint URI'; Value = $cfg.Endpoint },
        @{ Name = 'Account Name'; Value = $cfg.CodeSigningAccountName },
        @{ Name = 'Profile Name'; Value = $cfg.CertificateProfileName }
    )) {
        if ([string]::IsNullOrWhiteSpace($pair.Value)) {
            throw "Enter $($pair.Name) under Code Signing Settings (or switch to metadata.json mode)."
        }
    }

    $parsedUri = $null
    if (-not [Uri]::TryCreate($cfg.Endpoint, [UriKind]::Absolute, [ref]$parsedUri) -or $parsedUri.Scheme -ne 'https') {
        throw "Endpoint URI must be a valid https:// URL (got: $($cfg.Endpoint))."
    }

    if (-not (Test-Path -LiteralPath $script:SigningConfigDir -PathType Container)) {
        New-Item -ItemType Directory -Path $script:SigningConfigDir -Force | Out-Null
    }

    $metaHt = [ordered]@{
        Endpoint               = $cfg.Endpoint
        CodeSigningAccountName = $cfg.CodeSigningAccountName
        CertificateProfileName = $cfg.CertificateProfileName
    }
    if ($cfg.ExcludeUnusedCreds) {
        $metaHt['ExcludeCredentials'] = @(
            'EnvironmentCredential',
            'ManagedIdentityCredential',
            'SharedTokenCacheCredential',
            'VisualStudioCredential',
            'VisualStudioCodeCredential',
            'AzurePowerShellCredential',
            'AzureDeveloperCliCredential'
        )
    }

    $metaJson = $metaHt | ConvertTo-Json -Depth 4
    [System.IO.File]::WriteAllText($script:GeneratedMetaPath, $metaJson, $script:Utf8NoBom)

    return [PSCustomObject]@{
        MetadataPath   = $script:GeneratedMetaPath
        RequiresAzCli  = $true
        TimestampUrl   = $cfg.TimestampUrl
        DescriptionUrl = $cfg.DescriptionUrl
        Mode           = 'Inline'
    }
}

function Invoke-AzCliCheck {
    if (-not $script:AzCliExe) {
        throw 'Azure CLI (az) was not found. Install Microsoft.AzureCLI and run "az login" before signing.'
    }
    $ext = [IO.Path]::GetExtension($script:AzCliExe).ToLowerInvariant()
    if ($ext -eq '.cmd' -or $ext -eq '.bat') {
        $comSpec = if ($env:ComSpec) { $env:ComSpec } else { 'cmd.exe' }
        $res = Invoke-NativeTool -FilePath $comSpec -Arguments "/d /s /c `"`"$($script:AzCliExe)`" account get-access-token --output none`"" -WorkingDirectory $env:TEMP
    }
    else {
        $res = Invoke-NativeTool -FilePath $script:AzCliExe -Arguments 'account get-access-token --output none' -WorkingDirectory $env:TEMP
    }
    if ($res.ExitCode -ne 0) {
        $detail = if ($res.StdErr) { $res.StdErr.Trim() } else { 'No active login session.' }
        throw "Azure CLI session missing or expired. Run `"az login`" and retry.`r`n$detail"
    }
}

function Copy-ScriptAsUtf8Bom {
    param(
        [Parameter(Mandatory)][string]$SourcePath,
        [Parameter(Mandatory)][string]$DestinationPath
    )
    $resolvedSrc = (Resolve-Path -LiteralPath $SourcePath).Path
    $destDir = Split-Path -Parent $DestinationPath
    if ($destDir -and -not (Test-Path -LiteralPath $destDir -PathType Container)) {
        New-Item -ItemType Directory -Path $destDir -Force | Out-Null
    }

    $bytes = [System.IO.File]::ReadAllBytes($resolvedSrc)
    $hasUtf8Bom    = ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF)
    $hasUtf16LeBom = ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE)
    $hasUtf16BeBom = ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF)

    $text = $null
    if ($hasUtf16LeBom) {
        $utf16Le = New-Object System.Text.UnicodeEncoding($false, $true, $true)
        try {
            $text = $utf16Le.GetString($bytes, 2, $bytes.Length - 2)
        }
        catch [System.Text.DecoderFallbackException] {
            throw "Source script contains invalid UTF-16 LE bytes: $resolvedSrc"
        }
    }
    elseif ($hasUtf16BeBom) {
        $utf16Be = New-Object System.Text.UnicodeEncoding($true, $true, $true)
        try {
            $text = $utf16Be.GetString($bytes, 2, $bytes.Length - 2)
        }
        catch [System.Text.DecoderFallbackException] {
            throw "Source script contains invalid UTF-16 BE bytes: $resolvedSrc"
        }
    }
    else {
        $utf8Strict = [System.Text.UTF8Encoding]::new($false, $true)
        $offset = if ($hasUtf8Bom) { 3 } else { 0 }
        try {
            $text = $utf8Strict.GetString($bytes, $offset, $bytes.Length - $offset)
        }
        catch [System.Text.DecoderFallbackException] {
            $kind = if ($hasUtf8Bom) { 'UTF-8 with BOM (malformed UTF-8 bytes)' } else { 'UTF-8 (no BOM)' }
            throw "Source script is not valid $($kind): $resolvedSrc. Convert/repair its encoding to valid UTF-8 with BOM before signing."
        }
    }

    # Normalize to Windows CRLF so pwrshsip.dll hashes and parses the signature block consistently
    $text = $text -replace "`r`n|`r|`n", "`r`n"

    # Strip all prior trailing Authenticode signature blocks (including stacked blocks from prior runs)
    $sigBlockPattern = '(?s)(?:\r\n|^)# SIG # Begin signature block[ \t]*\r\n(?:#[^\r\n]*\r\n)*?# SIG # End signature block[ \t]*(?:\r\n)*\z'
    while ([regex]::IsMatch($text, $sigBlockPattern)) {
        $text = [regex]::Replace($text, $sigBlockPattern, '')
    }

    if ($text.Length -gt 0 -and -not $text.EndsWith("`r`n")) {
        $text += "`r`n"
    }

    [System.IO.File]::WriteAllText($DestinationPath, $text, $script:Utf8WithBom)
}

function Assert-ScriptSignatureValid {
    param(
        [Parameter(Mandatory)][string]$FilePath
    )
    $resolved = (Resolve-Path -LiteralPath $FilePath).Path

    $rawBytes = [System.IO.File]::ReadAllBytes($resolved)
    $hasUtf8Bom = ($rawBytes.Length -ge 3 -and $rawBytes[0] -eq 0xEF -and $rawBytes[1] -eq 0xBB -and $rawBytes[2] -eq 0xBF)
    if (-not $hasUtf8Bom) {
        throw "Signed script verification failed for $resolved (missing UTF-8 BOM)."
    }

    $utf8Strict = [System.Text.UTF8Encoding]::new($false, $true)
    try {
        $rawText = $utf8Strict.GetString($rawBytes, 3, $rawBytes.Length - 3)
    }
    catch [System.Text.DecoderFallbackException] {
        throw "Signed script verification failed for $resolved (contains invalid UTF-8 bytes)."
    }

    $trailingSigPattern = '(?s)(?:\r\n|^)# SIG # Begin signature block[ \t]*\r\n(?:#(?! SIG # Begin signature block)[^\r\n]*\r\n)+?# SIG # End signature block[ \t]*(?:\r\n)*\z'
    if (-not [regex]::IsMatch($rawText, $trailingSigPattern)) {
        throw "Signed script verification failed for $resolved (missing or malformed trailing Authenticode signature block)."
    }

    $sig = Get-AuthenticodeSignature -LiteralPath $resolved
    if ($null -eq $sig -or $sig.Status -ne 'Valid') {
        $statusVal = if ($sig) { $sig.Status } else { 'Null' }
        $statusMsg = if ($sig -and $sig.StatusMessage) { " - $($sig.StatusMessage.Trim())" } else { '' }
        throw "Script signature verification failed for $resolved (Status: $statusVal$statusMsg)."
    }
    if ($null -eq $sig.SignerCertificate) {
        throw "Script signature verification failed for $resolved (missing SignerCertificate)."
    }
    if ($null -eq $sig.TimeStamperCertificate) {
        throw "Script signature verification failed for $resolved (Status: $($sig.Status), Timestamped: False)."
    }

    if ($script:SignToolExe) {
        $verRes = Invoke-NativeTool -FilePath $script:SignToolExe -Arguments "verify /pa /q `"$resolved`"" -WorkingDirectory (Split-Path -Parent $resolved)
        if ($verRes.ExitCode -ne 0) {
            $msg = "signtool verify /pa failed (exit $($verRes.ExitCode)) on $resolved"
            if ($verRes.StdOut) { $msg += "`r`n" + $verRes.StdOut.Trim() }
            if ($verRes.StdErr) { $msg += "`r`n" + $verRes.StdErr.Trim() }
            throw $msg
        }
    }

    return $sig
}

function Invoke-SignScriptInPlace {
    param(
        [Parameter(Mandatory)][string]$ScriptPath,
        [Parameter(Mandatory)][string]$MetadataPath,
        [Parameter(Mandatory)][string]$TimestampUrl
    )

    $resolvedSrc = (Resolve-Path -LiteralPath $ScriptPath).Path
    $srcItem = Get-Item -LiteralPath $resolvedSrc
    if ($srcItem.IsReadOnly) {
        throw "Source script is read-only and cannot be signed in place: $resolvedSrc"
    }

    $srcDir = Split-Path -Parent $resolvedSrc
    $tempPs1 = Join-Path $srcDir ('__pwshhost-sign-' + [Guid]::NewGuid().ToString('N') + '.ps1')
    try {
        Copy-ScriptAsUtf8Bom -SourcePath $resolvedSrc -DestinationPath $tempPs1

        Invoke-ArtifactSign -FilePath $tempPs1 -MetadataPath $MetadataPath -TimestampUrl $TimestampUrl

        # Overwrite the original only after temp signing and verification succeeded
        [System.IO.File]::Copy($tempPs1, $resolvedSrc, $true)

        # Re-verify the final in-place file on disk
        return (Assert-ScriptSignatureValid -FilePath $resolvedSrc)
    }
    finally {
        if (Test-Path -LiteralPath $tempPs1 -PathType Leaf) {
            Remove-Item -LiteralPath $tempPs1 -Force -ErrorAction SilentlyContinue
        }
    }
}

function ConvertTo-InnoSignValue {
    param([string]$Text)
    if ($null -eq $Text) { return '' }
    return $Text.Replace('"', '').Replace("`r", '').Replace("`n", ' ').Replace('$', '$$')
}

function Invoke-ArtifactSign {
    param(
        [Parameter(Mandatory)][string]$FilePath,
        [Parameter(Mandatory)][string]$MetadataPath,
        [Parameter(Mandatory)][string]$TimestampUrl,
        [string]$Description,
        [string]$DescriptionUrl
    )
    $resolved = (Resolve-Path -LiteralPath $FilePath).Path
    $ext = [IO.Path]::GetExtension($resolved).ToLowerInvariant()
    $isScript  = @('.ps1', '.psm1', '.psd1') -contains $ext
    $isPeOrMsi = @('.exe', '.dll', '.msi') -contains $ext

    $parts = New-Object System.Collections.Generic.List[string]
    [void]$parts.Add('sign')
    [void]$parts.Add('/fd')
    [void]$parts.Add('SHA256')
    [void]$parts.Add('/tr')
    [void]$parts.Add("`"$TimestampUrl`"")
    [void]$parts.Add('/td')
    [void]$parts.Add('SHA256')
    [void]$parts.Add('/dlib')
    [void]$parts.Add("`"$($script:SignDlibDll)`"")
    [void]$parts.Add('/dmdf')
    [void]$parts.Add("`"$MetadataPath`"")

    if ($isPeOrMsi) {
        if (-not [string]::IsNullOrWhiteSpace($Description)) {
            $cleanDesc = $Description.Replace('"', '').Replace("`r", '').Replace("`n", ' ').TrimEnd('\')
            if ($cleanDesc) {
                [void]$parts.Add('/d')
                [void]$parts.Add("`"$cleanDesc`"")
            }
        }
        if (-not [string]::IsNullOrWhiteSpace($DescriptionUrl)) {
            $cleanUrl = $DescriptionUrl.Replace('"', '').Replace("`r", '').Replace("`n", ' ').Trim()
            if ($cleanUrl) {
                [void]$parts.Add('/du')
                [void]$parts.Add("`"$cleanUrl`"")
            }
        }
    }
    [void]$parts.Add("`"$resolved`"")

    $signRes = Invoke-NativeTool -FilePath $script:SignToolExe -Arguments ($parts -join ' ') -WorkingDirectory (Split-Path -Parent $resolved)
    if ($signRes.ExitCode -ne 0) {
        $msg = "signtool.exe failed (exit $($signRes.ExitCode)) on $resolved"
        if ($signRes.StdOut) { $msg += "`r`n" + $signRes.StdOut.Trim() }
        if ($signRes.StdErr) { $msg += "`r`n" + $signRes.StdErr.Trim() }
        throw $msg
    }

    if ($isScript) {
        [void](Assert-ScriptSignatureValid -FilePath $resolved)
    }
    else {
        $verRes = Invoke-NativeTool -FilePath $script:SignToolExe -Arguments "verify /pa /q `"$resolved`"" -WorkingDirectory (Split-Path -Parent $resolved)
        if ($verRes.ExitCode -ne 0) {
            $msg = "signtool verify /pa failed (exit $($verRes.ExitCode)) on $resolved"
            if ($verRes.StdErr) { $msg += "`r`n" + $verRes.StdErr.Trim() }
            throw $msg
        }
    }
}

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
    $enableSigning      = [bool]$chkEnableSigning.IsChecked
    $signPs1            = $enableSigning -and [bool]$chkSignPs1.IsChecked
    $signPs1InPlace     = $signPs1 -and [bool]$chkSignPs1InPlace.IsChecked
    $signExe            = $enableSigning -and [bool]$chkSignExe.IsChecked
    $signInstaller      = $enableSigning -and [bool]$chkSignInstaller.IsChecked -and $genIss
    $willSignNow        = $Compile -and $enableSigning -and ($signPs1 -or $signExe -or ($signInstaller -and $compileIss))
    $signMeta           = $null

    if ($willSignNow) {
        Find-SigningTools
        if (-not $script:SignToolExe) {
            [System.Windows.MessageBox]::Show($window, 'No compatible x64 signtool.exe found (SDK 10.0.20348 is not supported). Install Windows SDK or set the path under Code Signing Settings.', 'Missing signtool.exe', 'OK', 'Warning') | Out-Null
            return
        }
        if (-not $script:SignDlibDll) {
            [System.Windows.MessageBox]::Show($window, 'Azure.CodeSigning.Dlib.dll was not found. Install Microsoft.Azure.ArtifactSigningClientTools or set the path under Code Signing Settings.', 'Missing Signing Dlib', 'OK', 'Warning') | Out-Null
            return
        }
        try {
            $signMeta = Resolve-SigningMetadata
            if ($signMeta.RequiresAzCli) {
                Invoke-AzCliCheck
            }
        }
        catch {
            [System.Windows.MessageBox]::Show($window, $_.Exception.Message, 'Code Signing Setup Error', 'OK', 'Warning') | Out-Null
            return
        }
    }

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

    # 0. Sign the source .ps1 in its original folder FIRST (before embedding or generating Setup.iss)
    $sourcePs1WasSignedInPlace = $false
    $sourcePs1Sig = $null
    if ($Compile -and $signPs1InPlace) {
        if (-not $script:CscExe) {
            Write-Log ''
            Write-Log '[Error] Built-in Windows csc.exe was not found under Framework64\v4.0.30319. Source .ps1 was left untouched.'
            $txtBuildState.Text = 'Missing csc.exe'
            return
        }
        Write-Log "Signing source .ps1 in place: $ps1Path ..."
        try {
            $sourcePs1Sig = Invoke-SignScriptInPlace -ScriptPath $ps1Path -MetadataPath $signMeta.MetadataPath -TimestampUrl $signMeta.TimestampUrl
            $sourcePs1WasSignedInPlace = $true
        }
        catch {
            Write-Log "[Error] SOURCE SCRIPT SIGNING FAILED (original left untouched): $($_.Exception.Message)"
            $txtBuildState.Text = 'Source sign failed'
            return
        }
    }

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

        $signedPs1Target = $null
        if ($Compile -and $signPs1 -and (-not $signPs1InPlace)) {
            $signedPs1Target = Join-Path $appDir (Split-Path -Leaf $ps1Path)
            if ([IO.Path]::GetFullPath($signedPs1Target) -ieq [IO.Path]::GetFullPath($ps1Path)) {
                $signedPs1Target = Join-Path $appDir (([IO.Path]::GetFileNameWithoutExtension($ps1Path)) + '-signed.ps1')
            }
        }
        $ps1ForSetup = if ($signedPs1Target) { $signedPs1Target } else { $ps1Path }
        $issPs1FileEntry = if ($includePs1InSetup) {
            "Source: `"$ps1ForSetup`"; DestDir: `"{app}`"; Flags: ignoreversion"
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
        $issSignLines = if ($signInstaller) {
            "SignTool=azsign`r`nSignedUninstaller=yes`r`nSignToolRetryCount=2"
        }
        else {
            '; (Code signing disabled)'
        }
        $issContent = $issContent.Replace('__LICENSE_LINE__', $issLicenseLine)
        $issContent = $issContent.Replace('__SIGN_LINES__', $issSignLines)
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
    $ps1SignNote = if ($sourcePs1WasSignedInPlace) { ' [SIGNED & VERIFIED IN PLACE]' } else { '' }
    Write-Log "  Script     : $ps1Path$ps1SignNote ($rawKb KB raw -> $gzKb KB embedded app.ps1.gz$(if ($genIss -and $includePs1InSetup) { ' + copied to {app} by Setup' }))"
    if ($sourcePs1Sig) {
        Write-Log "  Script Sig : $($sourcePs1Sig.Status) | $($sourcePs1Sig.SignerCertificate.Subject)"
    }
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

    if ($signPs1 -and (-not $signPs1InPlace)) {
        $signedPs1Path = Join-Path $appDir (Split-Path -Leaf $ps1Path)
        if ([IO.Path]::GetFullPath($signedPs1Path) -ieq [IO.Path]::GetFullPath($ps1Path)) {
            $signedPs1Path = Join-Path $appDir (([IO.Path]::GetFileNameWithoutExtension($ps1Path)) + '-signed.ps1')
        }
        Write-Log ""
        Write-Log "Staging (UTF-8 BOM) and signing .ps1 copy: $signedPs1Path ..."
        try {
            Copy-ScriptAsUtf8Bom -SourcePath $ps1Path -DestinationPath $signedPs1Path
            Invoke-ArtifactSign -FilePath $signedPs1Path -MetadataPath $signMeta.MetadataPath -TimestampUrl $signMeta.TimestampUrl
            $stagedSig = Assert-ScriptSignatureValid -FilePath $signedPs1Path
            Write-Log "SUCCESS: Signed and verified script: $signedPs1Path ($($stagedSig.Status) | $($stagedSig.SignerCertificate.Subject))"
        }
        catch {
            Write-Log "[Error] SCRIPT SIGNING FAILED: $($_.Exception.Message)"
            $txtBuildState.Text = 'Script sign failed'
            return
        }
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

    if ($signExe) {
        Write-Log ""
        Write-Log "Signing EXE with Azure Artifact Signing ..."
        try {
            Invoke-ArtifactSign -FilePath $outExePath -MetadataPath $signMeta.MetadataPath -TimestampUrl $signMeta.TimestampUrl -Description $appTitle -DescriptionUrl $signMeta.DescriptionUrl
            $exeKb = [Math]::Round(((Get-Item -LiteralPath $outExePath).Length / 1KB), 1)
            Write-Log "SUCCESS: Signed and verified EXE: $outExePath ($exeKb KB)"
        }
        catch {
            Write-Log "[Error] EXE SIGNING FAILED: $($_.Exception.Message)"
            $txtBuildState.Text = 'EXE sign failed'
            return
        }
    }

    if ($compileIss) {
        Write-Log ""
        Write-Log "Compiling Inno Setup installer with $($script:IsccExe) ..."
        $isccArgs = "`"$issPath`""
        if ($signInstaller) {
            $stSafe   = ConvertTo-InnoSignValue -Text $script:SignToolExe
            $tsSafe   = ConvertTo-InnoSignValue -Text $signMeta.TimestampUrl
            $dlibSafe = ConvertTo-InnoSignValue -Text $script:SignDlibDll
            $metaSafe = ConvertTo-InnoSignValue -Text $signMeta.MetadataPath
            $descSafe = (ConvertTo-InnoSignValue -Text $appTitle).TrimEnd('\')
            $cmdParts = @(
                "`$q$stSafe`$q",
                'sign',
                '/fd', 'SHA256',
                '/tr', "`$q$tsSafe`$q",
                '/td', 'SHA256',
                '/dlib', "`$q$dlibSafe`$q",
                '/dmdf', "`$q$metaSafe`$q"
            )
            if (-not [string]::IsNullOrWhiteSpace($descSafe)) {
                $cmdParts += '/d'
                $cmdParts += "`$q$descSafe`$q"
            }
            if (-not [string]::IsNullOrWhiteSpace($signMeta.DescriptionUrl)) {
                $duSafe = ConvertTo-InnoSignValue -Text $signMeta.DescriptionUrl
                $cmdParts += '/du'
                $cmdParts += "`$q$duSafe`$q"
            }
            $cmdParts += '$f'
            $azSignDef = $cmdParts -join ' '
            $isccArgs = "`"/Sazsign=$azSignDef`" `"$issPath`""
            Write-Log 'Inno Setup signing enabled (Setup + uninstaller via /Sazsign).'
        }

        $isccRes = Invoke-NativeTool -FilePath $script:IsccExe -Arguments $isccArgs -WorkingDirectory $installerDir
        if ($isccRes.StdOut) { Write-Log $isccRes.StdOut.TrimEnd() }
        if ($isccRes.StdErr) { Write-Log $isccRes.StdErr.TrimEnd() }

        $setupExe = Join-Path $installerDir "$exeName-Setup-$exactVer.exe"
        if ($isccRes.ExitCode -eq 0 -and (Test-Path -LiteralPath $setupExe -PathType Leaf)) {
            $setupKb = [Math]::Round(((Get-Item -LiteralPath $setupExe).Length / 1KB), 1)
            if ($signInstaller) {
                $verSetup = Invoke-NativeTool -FilePath $script:SignToolExe -Arguments "verify /pa /q `"$setupExe`"" -WorkingDirectory $installerDir
                if ($verSetup.ExitCode -ne 0) {
                    Write-Log "[Error] INSTALLER SIGNATURE VERIFICATION FAILED (exit $($verSetup.ExitCode)): $setupExe"
                    if ($verSetup.StdErr) { Write-Log $verSetup.StdErr.TrimEnd() }
                    $txtBuildState.Text = 'Setup verify failed'
                    return
                }
                Write-Log "SUCCESS: Built, signed, and verified installer: $setupExe ($setupKb KB)"
                $txtBuildState.Text = "Signed ($exeKb KB EXE + Setup)"
            }
            else {
                Write-Log "SUCCESS: Built installer $setupExe ($setupKb KB)"
                $txtBuildState.Text = "Done ($exeKb KB EXE + Setup)"
            }
        }
        else {
            Write-Log "INSTALLER FAILED (ISCC exit code: $($isccRes.ExitCode))."
            $txtBuildState.Text = "EXE OK ($exeKb KB), Setup failed"
        }
    }
    else {
        $txtBuildState.Text = if ($signExe -or $signPs1) { "Signed ($exeKb KB)" } else { "Done ($exeKb KB)" }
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
    Update-SigningUiState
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

function Get-WindowWorkAreaDip {
    $fallback = [System.Windows.SystemParameters]::WorkArea
    try {
        $hwnd = ([System.Windows.Interop.WindowInteropHelper]::new($window)).Handle
        if ($hwnd -ne [IntPtr]::Zero) {
            $screenWa = [System.Windows.Forms.Screen]::FromHandle($hwnd).WorkingArea
            $src = [System.Windows.PresentationSource]::FromVisual($window)
            if ($src -and $src.CompositionTarget) {
                $m = $src.CompositionTarget.TransformFromDevice
                $tl = $m.Transform([System.Windows.Point]::new($screenWa.Left, $screenWa.Top))
                $br = $m.Transform([System.Windows.Point]::new($screenWa.Right, $screenWa.Bottom))
                return [System.Windows.Rect]::new($tl, $br)
            }
        }
    }
    catch { }
    return $fallback
}

function Set-SigningExpanderWindowSize {
    param([bool]$Expanded)

    if (-not $Expanded) {
        if ($svSigningFields) { $svSigningFields.MaxHeight = [double]::PositiveInfinity }
        if ($window.WindowState -eq 'Normal') {
            if ($null -ne $script:WinHeightBeforeSign) { $window.Height = $script:WinHeightBeforeSign }
            if ($null -ne $script:WinTopBeforeSign)    { $window.Top    = $script:WinTopBeforeSign }
        }
        $script:WinHeightBeforeSign = $null
        $script:WinTopBeforeSign    = $null
        return
    }

    if ($window.WindowState -eq 'Normal' -and $null -eq $script:WinHeightBeforeSign) {
        $script:WinHeightBeforeSign = $window.ActualHeight
        $script:WinTopBeforeSign    = $window.Top
    }

    $wa = Get-WindowWorkAreaDip
    $extraNeeded  = 340.0
    $maxWinHeight = [Math]::Max($window.MinHeight, ($wa.Height - 16.0))

    if ($window.WindowState -eq 'Normal') {
        $desiredHeight = $script:WinHeightBeforeSign + $extraNeeded
        $newHeight = [Math]::Min($desiredHeight, $maxWinHeight)
        if ($newHeight -gt $window.ActualHeight) {
            $window.Height = $newHeight
        }
        if (($window.Top + $window.Height) -gt ($wa.Bottom - 8.0)) {
            $window.Top = [Math]::Max($wa.Top, ($wa.Bottom - 8.0 - $window.Height))
        }
    }

    if ($svSigningFields) {
        $svSigningFields.MaxHeight = [Math]::Max(110.0, ($maxWinHeight - 720.0))
    }
}

$expSigning.Add_Expanded({ Set-SigningExpanderWindowSize -Expanded $true })
$expSigning.Add_Collapsed({ Set-SigningExpanderWindowSize -Expanded $false })

$chkEnableSigning.Add_Click({ Update-SigningUiState })
$chkSignPs1.Add_Click({ Update-SigningUiState })
$chkSignPs1InPlace.Add_Click({ Update-SigningUiState })
$chkSignExe.Add_Click({ Update-SigningUiState })
$chkSignInstaller.Add_Click({ Update-SigningUiState })
$rbSignInline.Add_Checked({ Update-SigningUiState })
$rbSignMetaFile.Add_Checked({ Update-SigningUiState })
$txtSignEndpoint.Add_LostFocus({ Update-ToolBadges })
$txtSignAccount.Add_LostFocus({ Update-ToolBadges })
$txtSignProfile.Add_LostFocus({ Update-ToolBadges })
$txtSignMetaPath.Add_LostFocus({ Update-ToolBadges })
$txtSignToolPath.Add_LostFocus({ Find-SigningTools })
$txtSignDlibPath.Add_LostFocus({ Find-SigningTools })

$btnBrowseSignMeta.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Select Azure Artifact Signing metadata.json'
    $dlg.Filter = 'JSON Files (*.json)|*.json|All Files (*.*)|*.*'
    if ($dlg.ShowDialog($window) -eq $true) {
        $txtSignMetaPath.Text = $dlg.FileName
        Update-ToolBadges
    }
})

$btnClearSignMeta.Add_Click({
    $txtSignMetaPath.Text = ''
    Update-ToolBadges
})

$btnBrowseSignTool.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Select signtool.exe (x64)'
    $dlg.Filter = 'signtool.exe|signtool.exe|Executables (*.exe)|*.exe|All Files (*.*)|*.*'
    if ($dlg.ShowDialog($window) -eq $true) {
        $txtSignToolPath.Text = $dlg.FileName
        Find-SigningTools
    }
})

$btnBrowseDlib.Add_Click({
    $dlg = New-Object Microsoft.Win32.OpenFileDialog
    $dlg.Title = 'Select Azure.CodeSigning.Dlib.dll (x64)'
    $dlg.Filter = 'Azure.CodeSigning.Dlib.dll|Azure.CodeSigning.Dlib.dll|DLL Files (*.dll)|*.dll|All Files (*.*)|*.*'
    if ($dlg.ShowDialog($window) -eq $true) {
        $txtSignDlibPath.Text = $dlg.FileName
        Find-SigningTools
    }
})

$btnSaveSignCfg.Add_Click({
    try {
        Save-SigningConfig
    }
    catch {
        Write-Log "[Error] Failed to save signing settings: $($_.Exception.Message)"
    }
})

$btnResetSignCfg.Add_Click({ Reset-SigningConfig })

$btnCheckSignTools.Add_Click({
    Find-SigningTools
    Write-Log ''
    Write-Log '--- Code Signing Check ---'
    Write-Log "signtool.exe : $(if ($script:SignToolExe) { $script:SignToolExe } else { 'NOT FOUND (install Windows SDK >= 10.0.22621, not 20348)' })"
    Write-Log "Signing Dlib : $(if ($script:SignDlibDll) { $script:SignDlibDll } else { 'NOT FOUND (winget install -e --id Microsoft.Azure.ArtifactSigningClientTools)' })"
    Write-Log "Azure CLI    : $(if ($script:AzCliExe) { $script:AzCliExe } else { 'NOT FOUND (winget install -e --id Microsoft.AzureCLI)' })"
    try {
        $m = Resolve-SigningMetadata
        Write-Log "Metadata     : OK ($($m.MetadataPath))"
        if ($m.RequiresAzCli) {
            Invoke-AzCliCheck
            Write-Log 'Azure Login  : OK (active token retrieved)'
        }
        else {
            Write-Log 'Azure Login  : skipped (AzureCliCredential excluded in metadata.json)'
        }
    }
    catch {
        Write-Log "Config/Auth  : $($_.Exception.Message)"
    }
})

$window.Add_ContentRendered({
    Load-SigningConfig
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
    if ([bool]$chkEnableSigning.IsChecked) {
        Write-Log "Code Signing: enabled (config: $($script:SigningConfigPath))"
    }
})

[void]$window.ShowDialog()


# SIG # Begin signature block
# MII9HAYJKoZIhvcNAQcCoII9DTCCPQkCAQExDzANBglghkgBZQMEAgEFADB5Bgor
# BgEEAYI3AgEEoGswaTA0BgorBgEEAYI3AgEeMCYCAwEAAAQQH8w7YFlLCE63JNLG
# KX7zUQIBAAIBAAIBAAIBAAIBADAxMA0GCWCGSAFlAwQCAQUABCA1ye8VvQ7PYnWk
# w9feGP6NKrpdDPIIOYZZ5gQaYFPUpaCCId4wggXMMIIDtKADAgECAhBUmNLR1FsZ
# lUgTecgRwIeZMA0GCSqGSIb3DQEBDAUAMHcxCzAJBgNVBAYTAlVTMR4wHAYDVQQK
# ExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xSDBGBgNVBAMTP01pY3Jvc29mdCBJZGVu
# dGl0eSBWZXJpZmljYXRpb24gUm9vdCBDZXJ0aWZpY2F0ZSBBdXRob3JpdHkgMjAy
# MDAeFw0yMDA0MTYxODM2MTZaFw00NTA0MTYxODQ0NDBaMHcxCzAJBgNVBAYTAlVT
# MR4wHAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xSDBGBgNVBAMTP01pY3Jv
# c29mdCBJZGVudGl0eSBWZXJpZmljYXRpb24gUm9vdCBDZXJ0aWZpY2F0ZSBBdXRo
# b3JpdHkgMjAyMDCCAiIwDQYJKoZIhvcNAQEBBQADggIPADCCAgoCggIBALORKgeD
# Bmf9np3gx8C3pOZCBH8Ppttf+9Va10Wg+3cL8IDzpm1aTXlT2KCGhFdFIMeiVPvH
# or+Kx24186IVxC9O40qFlkkN/76Z2BT2vCcH7kKbK/ULkgbk/WkTZaiRcvKYhOuD
# PQ7k13ESSCHLDe32R0m3m/nJxxe2hE//uKya13NnSYXjhr03QNAlhtTetcJtYmrV
# qXi8LW9J+eVsFBT9FMfTZRY33stuvF4pjf1imxUs1gXmuYkyM6Nix9fWUmcIxC70
# ViueC4fM7Ke0pqrrBc0ZV6U6CwQnHJFnni1iLS8evtrAIMsEGcoz+4m+mOJyoHI1
# vnnhnINv5G0Xb5DzPQCGdTiO0OBJmrvb0/gwytVXiGhNctO/bX9x2P29Da6SZEi3
# W295JrXNm5UhhNHvDzI9e1eM80UHTHzgXhgONXaLbZ7LNnSrBfjgc10yVpRnlyUK
# xjU9lJfnwUSLgP3B+PR0GeUw9gb7IVc+BhyLaxWGJ0l7gpPKWeh1R+g/OPTHU3mg
# trTiXFHvvV84wRPmeAyVWi7FQFkozA8kwOy6CXcjmTimthzax7ogttc32H83rwjj
# O3HbbnMbfZlysOSGM1l0tRYAe1BtxoYT2v3EOYI9JACaYNq6lMAFUSw0rFCZE4e7
# swWAsk0wAly4JoNdtGNz764jlU9gKL431VulAgMBAAGjVDBSMA4GA1UdDwEB/wQE
# AwIBhjAPBgNVHRMBAf8EBTADAQH/MB0GA1UdDgQWBBTIftJqhSobyhmYBAcnz1AQ
# T2ioojAQBgkrBgEEAYI3FQEEAwIBADANBgkqhkiG9w0BAQwFAAOCAgEAr2rd5hnn
# LZRDGU7L6VCVZKUDkQKL4jaAOxWiUsIWGbZqWl10QzD0m/9gdAmxIR6QFm3FJI9c
# Zohj9E/MffISTEAQiwGf2qnIrvKVG8+dBetJPnSgaFvlVixlHIJ+U9pW2UYXeZJF
# xBA2CFIpF8svpvJ+1Gkkih6PsHMNzBxKq7Kq7aeRYwFkIqgyuH4yKLNncy2RtNwx
# AQv3Rwqm8ddK7VZgxCwIo3tAsLx0J1KH1r6I3TeKiW5niB31yV2g/rarOoDXGpc8
# FzYiQR6sTdWD5jw4vU8w6VSp07YEwzJ2YbuwGMUrGLPAgNW3lbBeUU0i/OxYqujY
# lLSlLu2S3ucYfCFX3VVj979tzR/SpncocMfiWzpbCNJbTsgAlrPhgzavhgplXHT2
# 6ux6anSg8Evu75SjrFDyh+3XOjCDyft9V77l4/hByuVkrrOj7FjshZrM77nq81YY
# uVxzmq/FdxeDWds3GhhyVKVB0rYjdaNDmuV3fJZ5t0GNv+zcgKCf0Xd1WF81E+Al
# GmcLfc4l+gcK5GEh2NQc5QfGNpn0ltDGFf5Ozdeui53bFv0ExpK91IjmqaOqu/dk
# ODtfzAzQNb50GQOmxapMomE2gj4d8yu8l13bS3g7LfU772Aj6PXsCyM2la+YZr9T
# 03u4aUoqlmZpxJTG9F9urJh4iIAGXKKy7aIwggacMIIEhKADAgECAhMzAA5QoBzA
# 6RqoUzgTAAAADlCgMA0GCSqGSIb3DQEBDAUAMFoxCzAJBgNVBAYTAlVTMR4wHAYD
# VQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xKzApBgNVBAMTIk1pY3Jvc29mdCBJ
# RCBWZXJpZmllZCBDUyBFT0MgQ0EgMDMwHhcNMjYxMjIzMDA0NTU1WhcNMjYxMjI2
# MDA0NTU1WjBdMQswCQYDVQQGEwJVUzELMAkGA1UECBMCcGExETAPBgNVBAcTCEFu
# bnZpbGxlMRYwFAYDVQQKEw1EYW5ueSBXYXJlaGFtMRYwFAYDVQQDEw1EYW5ueSBX
# YXJlaGFtMIIBojANBgkqhkiG9w0BAQEFAAOCAY8AMIIBigKCAYEAiTAUMp6jgfJZ
# t2Obo1DtszAzjKqmTTOAUBiJdsKbK7j9/Ke3Li4xUsdYWAvYZJqHvZvd70caa1pY
# Fnk/4t4mVFeEhLrFSkLA3y9t/tiwFHsvaChOSsIEKo/u888ELANwjYVb24NMh2n5
# NR+zqrz3z91axyZiB0MBnRhM+Q2LegC9mzVTmyhKOMbQQTkObM/0sLxqeK+668xz
# H7FCepttVPUIBVYlo1G9EXzz0LeX9u0PhJLwQsLcshjBzP+Lw8+0jhvCCJAHXLnL
# Of21IGsDIqtgxLf0Nhj++QFGRcj601PbXzUhFINxS8GaUjxPZc7Nd0wwmVu6voe5
# Q9KotGxQkz3Amg93bL4qDwDfGQFF60z8ZuxXrLaC4t9D/OkCppisVSAAFgQfpR2N
# KfHzVzHHTwN7dqhyDACcsMIB67DBFq3q4ymAXBD75yF5bhGmZWZVVXuraRUrVJxU
# uq2mDExwiedKbVQysvoDVLlo3xLr/+3qYDNJertIjGZEaqX1YGe1AgMBAAGjggHW
# MIIB0jAMBgNVHRMBAf8EAjAAMA4GA1UdDwEB/wQEAwIHgDA9BgNVHSUENjA0Bgor
# BgEEAYI3YQEABggrBgEFBQcDAwYcKwYBBAGCN2GCzMacVYPZpoJ1g5y2qSaCwfeU
# ZjAdBgNVHQ4EFgQU2wDWOZDbuEbBZaIuOqdy9w88onUwHwYDVR0jBBgwFoAUa16l
# NMMFxWJKIVqOq3NgYtSsY4UwZwYDVR0fBGAwXjBcoFqgWIZWaHR0cDovL3d3dy5t
# aWNyb3NvZnQuY29tL3BraW9wcy9jcmwvTWljcm9zb2Z0JTIwSUQlMjBWZXJpZmll
# ZCUyMENTJTIwRU9DJTIwQ0ElMjAwMy5jcmwwdAYIKwYBBQUHAQEEaDBmMGQGCCsG
# AQUFBzAChlhodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtpb3BzL2NlcnRzL01p
# Y3Jvc29mdCUyMElEJTIwVmVyaWZpZWQlMjBDUyUyMEVPQyUyMENBJTIwMDMuY3J0
# MFQGA1UdIARNMEswSQYEVR0gADBBMD8GCCsGAQUFBwIBFjNodHRwOi8vd3d3Lm1p
# Y3Jvc29mdC5jb20vcGtpb3BzL0RvY3MvUmVwb3NpdG9yeS5odG0wDQYJKoZIhvcN
# AQEMBQADggIBAC1kWY+lIQpI/hIsKkaJzsOqKLeXlASV3k0M48MwgzmSh5/vGU09
# RYMtqQI+t2mmcJr9166c4MOUD8IwHIxSGh+lvsT4K+eap81ExdG+Y/z/y2N33aAO
# C3s1rI2rSydMBjwDjF92uG/bDB1gYfXgQxWKosjfH14on3shIHZ14hB7+7+1+xTS
# Jevda7AmaVDpzwSyn9oeBw0wWj+7TibguPG2Ug5Zoy15/H2x3v3lIiuIz0SpFUaR
# YLKSID1ywn7FlPUP7rUrjoJkn3SI3RvBieZRgvgYIW29dSeWCOiDhiYyef35NSrU
# J28o15bfSXYDMd1stp3z2CjbfsuoJ4YyZTqd/Se/sazINYlIncVsj81uRgrpAMn8
# joNmPAXlPC+fV57wMLanoqssN+V8JMUougxZ4O2yqfsjBBwXF1IULm4Eg4B2V8DU
# WSrKlnVdHMHZFPgbFEo/7372AqjfU37/L0uvEZThEPbe5m1d/Hnz2C1g5oLf8pUx
# cpyMd57cN4v5XcyMQDxtbujlVr2lCXm2CUFydhWJjBsnK8dHtOy9zS+oL+66UKZt
# 8mvTafxOwrQ605P1C3jmkoqUbqFWOgb/ooUAP22nDnD1us9z6F/GWrNKQk/D/D5+
# fznpMk10LnIN076UhamQdPL8eLKtOwoFL5bboMuTGCU2nxkpMvNM3hR6MIIGnDCC
# BISgAwIBAgITMwAOUKAcwOkaqFM4EwAAAA5QoDANBgkqhkiG9w0BAQwFADBaMQsw
# CQYDVQQGEwJVUzEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9uMSswKQYD
# VQQDEyJNaWNyb3NvZnQgSUQgVmVyaWZpZWQgQ1MgRU9DIENBIDAzMB4XDTI2MTIy
# MzAwNDU1NVoXDTI2MTIyNjAwNDU1NVowXTELMAkGA1UEBhMCVVMxCzAJBgNVBAgT
# AnBhMREwDwYDVQQHEwhBbm52aWxsZTEWMBQGA1UEChMNRGFubnkgV2FyZWhhbTEW
# MBQGA1UEAxMNRGFubnkgV2FyZWhhbTCCAaIwDQYJKoZIhvcNAQEBBQADggGPADCC
# AYoCggGBAIkwFDKeo4HyWbdjm6NQ7bMwM4yqpk0zgFAYiXbCmyu4/fynty4uMVLH
# WFgL2GSah72b3e9HGmtaWBZ5P+LeJlRXhIS6xUpCwN8vbf7YsBR7L2goTkrCBCqP
# 7vPPBCwDcI2FW9uDTIdp+TUfs6q898/dWscmYgdDAZ0YTPkNi3oAvZs1U5soSjjG
# 0EE5DmzP9LC8anivuuvMcx+xQnqbbVT1CAVWJaNRvRF889C3l/btD4SS8ELC3LIY
# wcz/i8PPtI4bwgiQB1y5yzn9tSBrAyKrYMS39DYY/vkBRkXI+tNT2181IRSDcUvB
# mlI8T2XOzXdMMJlbur6HuUPSqLRsUJM9wJoPd2y+Kg8A3xkBRetM/GbsV6y2guLf
# Q/zpAqaYrFUgABYEH6UdjSnx81cxx08De3aocgwAnLDCAeuwwRat6uMpgFwQ++ch
# eW4RpmVmVVV7q2kVK1ScVLqtpgxMcInnSm1UMrL6A1S5aN8S6//t6mAzSXq7SIxm
# RGql9WBntQIDAQABo4IB1jCCAdIwDAYDVR0TAQH/BAIwADAOBgNVHQ8BAf8EBAMC
# B4AwPQYDVR0lBDYwNAYKKwYBBAGCN2EBAAYIKwYBBQUHAwMGHCsGAQQBgjdhgszG
# nFWD2aaCdYOctqkmgsH3lGYwHQYDVR0OBBYEFNsA1jmQ27hGwWWiLjqncvcPPKJ1
# MB8GA1UdIwQYMBaAFGtepTTDBcViSiFajqtzYGLUrGOFMGcGA1UdHwRgMF4wXKBa
# oFiGVmh0dHA6Ly93d3cubWljcm9zb2Z0LmNvbS9wa2lvcHMvY3JsL01pY3Jvc29m
# dCUyMElEJTIwVmVyaWZpZWQlMjBDUyUyMEVPQyUyMENBJTIwMDMuY3JsMHQGCCsG
# AQUFBwEBBGgwZjBkBggrBgEFBQcwAoZYaHR0cDovL3d3dy5taWNyb3NvZnQuY29t
# L3BraW9wcy9jZXJ0cy9NaWNyb3NvZnQlMjBJRCUyMFZlcmlmaWVkJTIwQ1MlMjBF
# T0MlMjBDQSUyMDAzLmNydDBUBgNVHSAETTBLMEkGBFUdIAAwQTA/BggrBgEFBQcC
# ARYzaHR0cDovL3d3dy5taWNyb3NvZnQuY29tL3BraW9wcy9Eb2NzL1JlcG9zaXRv
# cnkuaHRtMA0GCSqGSIb3DQEBDAUAA4ICAQAtZFmPpSEKSP4SLCpGic7Dqii3l5QE
# ld5NDOPDMIM5koef7xlNPUWDLakCPrdppnCa/deunODDlA/CMByMUhofpb7E+Cvn
# mqfNRMXRvmP8/8tjd92gDgt7NayNq0snTAY8A4xfdrhv2wwdYGH14EMViqLI3x9e
# KJ97ISB2deIQe/u/tfsU0iXr3WuwJmlQ6c8Esp/aHgcNMFo/u04m4LjxtlIOWaMt
# efx9sd795SIriM9EqRVGkWCykiA9csJ+xZT1D+61K46CZJ90iN0bwYnmUYL4GCFt
# vXUnlgjog4YmMnn9+TUq1CdvKNeW30l2AzHdbLad89go237LqCeGMmU6nf0nv7Gs
# yDWJSJ3FbI/NbkYK6QDJ/I6DZjwF5Twvn1ee8DC2p6KrLDflfCTFKLoMWeDtsqn7
# IwQcFxdSFC5uBIOAdlfA1FkqypZ1XRzB2RT4GxRKP+9+9gKo31N+/y9LrxGU4RD2
# 3uZtXfx589gtYOaC3/KVMXKcjHee3DeL+V3MjEA8bW7o5Va9pQl5tglBcnYViYwb
# JyvHR7Tsvc0vqC/uulCmbfJr02n8TsK0OtOT9Qt45pKKlG6hVjoG/6KFAD9tpw5w
# 9brPc+hfxlqzSkJPw/w+fn856TJNdC5yDdO+lIWpkHTy/HiyrTsKBS+W26DLkxgl
# Np8ZKTLzTN4UejCCBygwggUQoAMCAQICEzMAAAAVBT5uGY6TKdkAAAAAABUwDQYJ
# KoZIhvcNAQEMBQAwYzELMAkGA1UEBhMCVVMxHjAcBgNVBAoTFU1pY3Jvc29mdCBD
# b3Jwb3JhdGlvbjE0MDIGA1UEAxMrTWljcm9zb2Z0IElEIFZlcmlmaWVkIENvZGUg
# U2lnbmluZyBQQ0EgMjAyMTAeFw0yNjAzMjYxODExMjhaFw0zMTAzMjYxODExMjha
# MFoxCzAJBgNVBAYTAlVTMR4wHAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24x
# KzApBgNVBAMTIk1pY3Jvc29mdCBJRCBWZXJpZmllZCBDUyBFT0MgQ0EgMDMwggIi
# MA0GCSqGSIb3DQEBAQUAA4ICDwAwggIKAoICAQDg9Ms9AqovDnMePvMOe+KybhCd
# 8+lokzYORlS3kBVXseecbyGwBcsenlm5bLtMGPjiIFLzBQF+ghlVV/U29q5GcdeE
# EBCHTTGhL2koIrLc4UrliMRcbv9mOMtR/l7/xAmv0Fx4BJHn1dHt37fvrBqXmKjK
# fGf5DpyO/+hnV7TEreMtS19iO+bjZ/9Hnpg3PCk0e7YSbRTFkx97FZwRWpC4s3Ne
# pRfRXQh/WMAj7JmsYeVZohi4TF5yW2JMrJZqwHcyzJZYtD2Hlno5ZEJkdiZcEaxH
# OobmwO06Z1J9c23ps9PGIhGaq1sKLEAz9Doc5rLkYWGteDrscKhAp2kIc/oYlH9I
# j6BkOqqgWINEkEtC8ZNG1Mak+h3o65aj0iQKmdxW7IZaHO5cuyoMi+KtYfXeIIg3
# sVIbS2EL8kUtsDGdEqNqAq/isqTi1jXqLe6iKp1ni1SPdvPW9G03CTsYF68b/yuI
# QRwbdoBCXemMNJCS0dorCRY4b2WAAy4ng7SANcEgrBgZf535+QfLU5hGzrKjIpbM
# abauWb5FKWUKkMsPcXFkXRWO4noKPm4KWlFypqOpbJ/KONVReIlxHQRegAOBzIhR
# B7gr9IDQ1sc2MgOgQ+xVGW4oq4HD0mfAiwiyLskZrkaQ7JoanYjBNcR9RS26YxAV
# bcBtLitFTzCIEg5ZdQIDAQABo4IB3DCCAdgwDgYDVR0PAQH/BAQDAgGGMBAGCSsG
# AQQBgjcVAQQDAgEAMB0GA1UdDgQWBBRrXqU0wwXFYkohWo6rc2Bi1KxjhTBUBgNV
# HSAETTBLMEkGBFUdIAAwQTA/BggrBgEFBQcCARYzaHR0cDovL3d3dy5taWNyb3Nv
# ZnQuY29tL3BraW9wcy9Eb2NzL1JlcG9zaXRvcnkuaHRtMBkGCSsGAQQBgjcUAgQM
# HgoAUwB1AGIAQwBBMBIGA1UdEwEB/wQIMAYBAf8CAQAwHwYDVR0jBBgwFoAU2UEp
# sA8PY2zvadf1zSmepEhqMOYwcAYDVR0fBGkwZzBloGOgYYZfaHR0cDovL3d3dy5t
# aWNyb3NvZnQuY29tL3BraW9wcy9jcmwvTWljcm9zb2Z0JTIwSUQlMjBWZXJpZmll
# ZCUyMENvZGUlMjBTaWduaW5nJTIwUENBJTIwMjAyMS5jcmwwfQYIKwYBBQUHAQEE
# cTBvMG0GCCsGAQUFBzAChmFodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtpb3Bz
# L2NlcnRzL01pY3Jvc29mdCUyMElEJTIwVmVyaWZpZWQlMjBDb2RlJTIwU2lnbmlu
# ZyUyMFBDQSUyMDIwMjEuY3J0MA0GCSqGSIb3DQEBDAUAA4ICAQBdbiI8zwXLX8gl
# JEh/8Q22UMCUhWBO46Z9FPhwOR3mdlqRVLkYOon/MczUwrjDhx3X99SPH5PSflkG
# oTvnO9ZWHM5YFVYpO7NYuB+mfVSGAGZwiGOASWk0i2B7vn9nElJJmoiXxugfH5Yd
# BsrUgTt0AFNXkzmqTgk+S1Hxb1u/0HCqEHVZPk2A/6eJXYbtpRM5Fcz00jisUl9B
# RZgSebODV85bBzOveqyC3f0PnHCxRJNhMb8xP/sB/VI7pf2rheSV7zqUSv8vn/fI
# MblXeaVIlpqoq8SP9BJMjE/CoVXJxnkZQRM1Fa7kN9yztvReOhxSgPgpZx/Xl/jk
# wyEFVJTBfBp3sTgfIc/pmqv2ehtakL2AEj78EmOPQohxJT3wyX+P78GA25tLpAvz
# j3RMMHd8z18ZuuVi+60MAzGpOASH1L8Nlr3fZRZnQO+pyye2DCvYmHaIfdUgYJqn
# 7noxxGVv89+RaETh1tgCDvwNpFCSG7vl5A4ako+2fx409r9TWjXC7Oif1IQ5ZJzB
# 4Rf8GvBiHYjvMmHpledp1FGRLdSRFVpC3/OKpZY6avIqZp7+8pP/WQP903DdgrvA
# T6W4xPOBxXPa4tGksN3SuqJaiFYHSNyeBufn8iseujW4IbBSbHD4BPqbF3qZ+7nG
# 9d/d/G2/Lx4kH9cCmBfmsZdSkHmukDCCB54wggWGoAMCAQICEzMAAAAHh6M0o3ul
# jhwAAAAAAAcwDQYJKoZIhvcNAQEMBQAwdzELMAkGA1UEBhMCVVMxHjAcBgNVBAoT
# FU1pY3Jvc29mdCBDb3Jwb3JhdGlvbjFIMEYGA1UEAxM/TWljcm9zb2Z0IElkZW50
# aXR5IFZlcmlmaWNhdGlvbiBSb290IENlcnRpZmljYXRlIEF1dGhvcml0eSAyMDIw
# MB4XDTIxMDQwMTIwMDUyMFoXDTM2MDQwMTIwMTUyMFowYzELMAkGA1UEBhMCVVMx
# HjAcBgNVBAoTFU1pY3Jvc29mdCBDb3Jwb3JhdGlvbjE0MDIGA1UEAxMrTWljcm9z
# b2Z0IElEIFZlcmlmaWVkIENvZGUgU2lnbmluZyBQQ0EgMjAyMTCCAiIwDQYJKoZI
# hvcNAQEBBQADggIPADCCAgoCggIBALLwwK8ZiCji3VR6TElsaQhVCbRS/3pK+MHr
# JSj3Zxd3KU3rlfL3qrZilYKJNqztA9OQacr1AwoNcHbKBLbsQAhBnIB34zxf52bD
# pIO3NJlfIaTE/xrweLoQ71lzCHkD7A4As1Bs076Iu+mA6cQzsYYH/Cbl1icwQ6C6
# 5rU4V9NQhNUwgrx9rGQ//h890Q8JdjLLw0nV+ayQ2Fbkd242o9kH82RZsH3HEyqj
# AB5a8+Ae2nPIPc8sZU6ZE7iRrRZywRmrKDp5+TcmJX9MRff241UaOBs4NmHOyke8
# oU1TYrkxh+YeHgfWo5tTgkoSMoayqoDpHOLJs+qG8Tvh8SnifW2Jj3+ii11TS8/F
# GngEaNAWrbyfNrC69oKpRQXY9bGH6jn9NEJv9weFxhTwyvx9OJLXmRGbAUXN1U9n
# f4lXezky6Uh/cgjkVd6CGUAf0K+Jw+GE/5VpIVbcNr9rNE50Sbmy/4RTCEGvOq3G
# hjITbCa4crCzTTHgYYjHs1NbOc6brH+eKpWLtr+bGecy9CrwQyx7S/BfYJ+ozst7
# +yZtG2wR461uckFu0t+gCwLdN0A6cFtSRtR8bvxVFyWwTtgMMFRuBa3vmUOTnfKL
# sLefRaQcVTgRnzeLzdpt32cdYKp+dhr2ogc+qM6K4CBI5/j4VFyC4QFeUP2YAidL
# tvpXRRo3AgMBAAGjggI1MIICMTAOBgNVHQ8BAf8EBAMCAYYwEAYJKwYBBAGCNxUB
# BAMCAQAwHQYDVR0OBBYEFNlBKbAPD2Ns72nX9c0pnqRIajDmMFQGA1UdIARNMEsw
# SQYEVR0gADBBMD8GCCsGAQUFBwIBFjNodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20v
# cGtpb3BzL0RvY3MvUmVwb3NpdG9yeS5odG0wGQYJKwYBBAGCNxQCBAweCgBTAHUA
# YgBDAEEwDwYDVR0TAQH/BAUwAwEB/zAfBgNVHSMEGDAWgBTIftJqhSobyhmYBAcn
# z1AQT2ioojCBhAYDVR0fBH0wezB5oHegdYZzaHR0cDovL3d3dy5taWNyb3NvZnQu
# Y29tL3BraW9wcy9jcmwvTWljcm9zb2Z0JTIwSWRlbnRpdHklMjBWZXJpZmljYXRp
# b24lMjBSb290JTIwQ2VydGlmaWNhdGUlMjBBdXRob3JpdHklMjAyMDIwLmNybDCB
# wwYIKwYBBQUHAQEEgbYwgbMwgYEGCCsGAQUFBzAChnVodHRwOi8vd3d3Lm1pY3Jv
# c29mdC5jb20vcGtpb3BzL2NlcnRzL01pY3Jvc29mdCUyMElkZW50aXR5JTIwVmVy
# aWZpY2F0aW9uJTIwUm9vdCUyMENlcnRpZmljYXRlJTIwQXV0aG9yaXR5JTIwMjAy
# MC5jcnQwLQYIKwYBBQUHMAGGIWh0dHA6Ly9vbmVvY3NwLm1pY3Jvc29mdC5jb20v
# b2NzcDANBgkqhkiG9w0BAQwFAAOCAgEAfyUqnv7Uq+rdZgrbVyNMul5skONbhls5
# fccPlmIbzi+OwVdPQ4H55v7VOInnmezQEeW4LqK0wja+fBznANbXLB0KrdMCbHQp
# bLvG6UA/Xv2pfpVIE1CRFfNF4XKO8XYEa3oW8oVH+KZHgIQRIwAbyFKQ9iyj4aOW
# eAzwk+f9E5StNp5T8FG7/VEURIVWArbAzPt9ThVN3w1fAZkF7+YU9kbq1bCR2YD+
# MtunSQ1Rft6XG7b4e0ejRA7mB2IoX5hNh3UEauY0byxNRG+fT2MCEhQl9g2i2fs6
# VOG19CNep7SquKaBjhWmirYyANb0RJSLWjinMLXNOAga10n8i9jqeprzSMU5ODmr
# MCJE12xS/NWShg/tuLjAsKP6SzYZ+1Ry358ZTFcx0FS/mx2vSoU8s8HRvy+rnXqy
# UJ9HBqS0DErVLjQwK8VtsBdekBmdTbQVoCgPCqr+PDPB3xajYnzevs7eidBsM71P
# INK2BoE2UfMwxCCX3mccFgx6UsQeRSdVVVNSyALQe6PT12418xon2iDGE81OGCre
# LzDcMAZnrUAx4XQLUz6ZTl65yPUiOh3k7Yww94lDf+8oG2oZmDh5O1Qe38E+M3vh
# KwmzIeoB1dVLlz4i3IpaDcR+iuGjH2TdaC1ZOmBXiCRKJLj4DT2uhJ04ji+tHD6n
# 58vhavFIrmcxghqUMIIakAIBATBxMFoxCzAJBgNVBAYTAlVTMR4wHAYDVQQKExVN
# aWNyb3NvZnQgQ29ycG9yYXRpb24xKzApBgNVBAMTIk1pY3Jvc29mdCBJRCBWZXJp
# ZmllZCBDUyBFT0MgQ0EgMDMCEzMADlCgHMDpGqhTOBMAAAAOUKAwDQYJYIZIAWUD
# BAIBBQCgXjAQBgorBgEEAYI3AgEMMQIwADAZBgkqhkiG9w0BCQMxDAYKKwYBBAGC
# NwIBBDAvBgkqhkiG9w0BCQQxIgQgTaCVP9KJaceoH0yTXMshNEcqpUunw+SE9pEu
# fSA99HUwDQYJKoZIhvcNAQEBBQAEggGAJw2X1VVuhBIqRCPle6pV80/ZkjLPgyQY
# JvGsrlRlx1+RdAuwh5C6uC1bFgCgIQpLQROA04qoJGvYbpzbHy+mQ3/TT5DGcSW6
# Ni0weO0IORSmbR+bfAUBEHlEP2jNtOB2Ui+eF6c+y+itJync1EkgX9F4ugcmOL2Z
# qjcd3vYldJ2hK3f/yGjXPHWr9qS2WpvIymnrz1YAzXUH7DQd8q19mgQ1triWRmah
# KcrfmX+intaScdzC0HXy0t5JjyJf7XhShSAOl+X2UMLdIcSkLXld+3UO31neEAEo
# pJsZJZHuTiNcZdJXSzcgPJ1cYWyHhuUoyYrOjLu0NfnaMb7ITuXBIvBSf6AcuwK/
# a1s0gEHI2gPVRbVaQN7kDp5rzEjz4BfUc2CIsb9sR6UosxLeR5vF4r6DlgNrwW1A
# svc0h8yF5VakckEhwhCmrfnEuFC7hISkwcX9C3mKVUQ69Mz5dNfu78QMBx0lCl6H
# dg2Xs0sXwwDxjQXdlj3f521FmW+8hinqoYIYFDCCGBAGCisGAQQBgjcDAwExghgA
# MIIX/AYJKoZIhvcNAQcCoIIX7TCCF+kCAQMxDzANBglghkgBZQMEAgEFADCCAWIG
# CyqGSIb3DQEJEAEEoIIBUQSCAU0wggFJAgEBBgorBgEEAYRZCgMBMDEwDQYJYIZI
# AWUDBAIBBQAEIBY04owfX6p2fT9zXfb5pO59iEO45NGu2B1nyNeWgEtWAgZrKmKI
# gI4YEzIwMjYxMjIzMTE1ODQ3LjM1OFowBIACAfSggeGkgd4wgdsxCzAJBgNVBAYT
# AlVTMRMwEQYDVQQIEwpXYXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25kMR4wHAYD
# VQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xJTAjBgNVBAsTHE1pY3Jvc29mdCBB
# bWVyaWNhIE9wZXJhdGlvbnMxJzAlBgNVBAsTHm5TaGllbGQgVFNTIEVTTjpBNTAw
# LTA1RTAtRDk0NzE1MDMGA1UEAxMsTWljcm9zb2Z0IFB1YmxpYyBSU0EgVGltZSBT
# dGFtcGluZyBBdXRob3JpdHmggg8hMIIHgjCCBWqgAwIBAgITMwAAAAXlzw//Zi7J
# hwAAAAAABTANBgkqhkiG9w0BAQwFADB3MQswCQYDVQQGEwJVUzEeMBwGA1UEChMV
# TWljcm9zb2Z0IENvcnBvcmF0aW9uMUgwRgYDVQQDEz9NaWNyb3NvZnQgSWRlbnRp
# dHkgVmVyaWZpY2F0aW9uIFJvb3QgQ2VydGlmaWNhdGUgQXV0aG9yaXR5IDIwMjAw
# HhcNMjAxMTE5MjAzMjMxWhcNMzUxMTE5MjA0MjMxWjBhMQswCQYDVQQGEwJVUzEe
# MBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9uMTIwMAYDVQQDEylNaWNyb3Nv
# ZnQgUHVibGljIFJTQSBUaW1lc3RhbXBpbmcgQ0EgMjAyMDCCAiIwDQYJKoZIhvcN
# AQEBBQADggIPADCCAgoCggIBAJ5851Jj/eDFnwV9Y7UGIqMcHtfnlzPREwW9ZUZH
# d5HBXXBvf7KrQ5cMSqFSHGqg2/qJhYqOQxwuEQXG8kB41wsDJP5d0zmLYKAY8Zxv
# 3lYkuLDsfMuIEqvGYOPURAH+Ybl4SJEESnt0MbPEoKdNihwM5xGv0rGofJ1qOYST
# Ncc55EbBT7uq3wx3mXhtVmtcCEr5ZKTkKKE1CxZvNPWdGWJUPC6e4uRfWHIhZcgC
# sJ+sozf5EeH5KrlFnxpjKKTavwfFP6XaGZGWUG8TZaiTogRoAlqcevbiqioUz1Yt
# 4FRK53P6ovnUfANjIgM9JDdJ4e0qiDRm5sOTiEQtBLGd9Vhd1MadxoGcHrRCsS5r
# O9yhv2fjJHrmlQ0EIXmp4DhDBieKUGR+eZ4CNE3ctW4uvSDQVeSp9h1SaPV8UWEf
# yTxgGjOsRpeexIveR1MPTVf7gt8hY64XNPO6iyUGsEgt8c2PxF87E+CO7A28TpjN
# q5eLiiunhKbq0XbjkNoU5JhtYUrlmAbpxRjb9tSreDdtACpm3rkpxp7AQndnI0Sh
# u/fk1/rE3oWsDqMX3jjv40e8KN5YsJBnczyWB4JyeeFMW3JBfdeAKhzohFe8U5w9
# WuvcP1E8cIxLoKSDzCCBOu0hWdjzKNu8Y5SwB1lt5dQhABYyzR3dxEO/T1K/BVF3
# rV69AgMBAAGjggIbMIICFzAOBgNVHQ8BAf8EBAMCAYYwEAYJKwYBBAGCNxUBBAMC
# AQAwHQYDVR0OBBYEFGtpKDo1L0hjQM972K9J6T7ZPdshMFQGA1UdIARNMEswSQYE
# VR0gADBBMD8GCCsGAQUFBwIBFjNodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtp
# b3BzL0RvY3MvUmVwb3NpdG9yeS5odG0wEwYDVR0lBAwwCgYIKwYBBQUHAwgwGQYJ
# KwYBBAGCNxQCBAweCgBTAHUAYgBDAEEwDwYDVR0TAQH/BAUwAwEB/zAfBgNVHSME
# GDAWgBTIftJqhSobyhmYBAcnz1AQT2ioojCBhAYDVR0fBH0wezB5oHegdYZzaHR0
# cDovL3d3dy5taWNyb3NvZnQuY29tL3BraW9wcy9jcmwvTWljcm9zb2Z0JTIwSWRl
# bnRpdHklMjBWZXJpZmljYXRpb24lMjBSb290JTIwQ2VydGlmaWNhdGUlMjBBdXRo
# b3JpdHklMjAyMDIwLmNybDCBlAYIKwYBBQUHAQEEgYcwgYQwgYEGCCsGAQUFBzAC
# hnVodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtpb3BzL2NlcnRzL01pY3Jvc29m
# dCUyMElkZW50aXR5JTIwVmVyaWZpY2F0aW9uJTIwUm9vdCUyMENlcnRpZmljYXRl
# JTIwQXV0aG9yaXR5JTIwMjAyMC5jcnQwDQYJKoZIhvcNAQEMBQADggIBAF+Idsd+
# bbVaFXXnTHho+k7h2ESZJRWluLE0Oa/pO+4ge/XEizXvhs0Y7+KVYyb4nHlugBes
# nFqBGEdC2IWmtKMyS1OWIviwpnK3aL5JedwzbeBF7POyg6IGG/XhhJ3UqWeWTO+C
# zb1c2NP5zyEh89F72u9UIw+IfvM9lzDmc2O2END7MPnrcjWdQnrLn1Ntday7JSyr
# DvBdmgbNnCKNZPmhzoa8PccOiQljjTW6GePe5sGFuRHzdFt8y+bN2neF7Zu8hTO1
# I64XNGqst8S+w+RUdie8fXC1jKu3m9KGIqF4aldrYBamyh3g4nJPj/LR2CBaLyD+
# 2BuGZCVmoNR/dSpRCxlot0i79dKOChmoONqbMI8m04uLaEHAv4qwKHQ1vBzbV/nG
# 89LDKbRSSvijmwJwxRxLLpMQ/u4xXxFfR4f/gksSkbJp7oqLwliDm/h+w0aJ/U5c
# cnYhYb7vPKNMN+SZDWycU5ODIRfyoGl59BsXR/HpRGtiJquOYGmvA/pk5vC1lcnb
# eMrcWD/26ozePQ/TWfNXKBOmkFpvPE8CH+EeGGWzqTCjdAsno2jzTeNSxlx3glDG
# Jgcdz5D/AAxw9Sdgq/+rY7jjgs7X6fqPTXPmaCAJKVHAP19oEjJIBwD1LyHbaEgB
# xFCogYSOiUIr0Xqcr1nJfiWG2GwYe6ZoAF1bMIIHlzCCBX+gAwIBAgITMwAAAGBy
# BiSKSgW42QAAAAAAYDANBgkqhkiG9w0BAQwFADBhMQswCQYDVQQGEwJVUzEeMBwG
# A1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9uMTIwMAYDVQQDEylNaWNyb3NvZnQg
# UHVibGljIFJTQSBUaW1lc3RhbXBpbmcgQ0EgMjAyMDAeFw0yNjA5MTcxODU3Mjda
# Fw0yNzA5MTQxODU3MjdaMIHbMQswCQYDVQQGEwJVUzETMBEGA1UECBMKV2FzaGlu
# Z3RvbjEQMA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBv
# cmF0aW9uMSUwIwYDVQQLExxNaWNyb3NvZnQgQW1lcmljYSBPcGVyYXRpb25zMScw
# JQYDVQQLEx5uU2hpZWxkIFRTUyBFU046QTUwMC0wNUUwLUQ5NDcxNTAzBgNVBAMT
# LE1pY3Jvc29mdCBQdWJsaWMgUlNBIFRpbWUgU3RhbXBpbmcgQXV0aG9yaXR5MIIC
# IjANBgkqhkiG9w0BAQEFAAOCAg8AMIICCgKCAgEAmhNjS8BTx4r6Q3zHgEqciUf2
# JBMVwiIRCV82vlxzmNYRpAOmqNmne9T8FJFgZ6e9Oz6gezhRB+F8F49Si6nB++sT
# +uSdFsxXTlF8rnzmBBefi/Z4ohZK2txCV0nNcMw7hICTvEEqNgK4ZlpchXVr8chY
# +xULKyRUarNXGI7yabgviPWpmYB+W/GoHlnfV6Ld5anYNyH4USOTSVVQA/1IpX+9
# G4O70udmve0nNXTMHaZqtctuT7+iLalp6AD2UWkg0U/ozvL1ZVPGY3XIqpoP4RIO
# U2SJ+Q9v8IA3eZeINtAInBK88C+7AFvfydqru6PvgOyZwm778JAmrfBCA+FjOY4f
# yfaig1lJc11/9sR+L67BbLXrjxmbm6MNgxjJ96L9LjyVVKRW45MbEwoWfYpxkSZ7
# N5Vz908/a4togyXYqhpjcmzUdwYQfXvKSXZMEF5xUGKefzfhWcfOOREb6nfUKMTX
# NIIKEQPUVrSp04wKf9qQO1sk6KtoEP14ZE1hI2B8kLAppG//CWKDzKMUCTUNyz8T
# GeS/MwZ8sT5at4n8GYTj31LTva49YNTihJALBSZicyRn7i8E3NQG5LhlU6RTnKNG
# CVnMdIK/UFXxTlWYQQF3sN3FzRpSXm5k1DPajiOQqK9/GDEFFnOCoo7okLChqn6V
# HpLkuItQQPBuPbHI4t8CAwEAAaOCAcswggHHMB0GA1UdDgQWBBSIVCh0YVAEOxMJ
# uILekqO3XtpqYjAfBgNVHSMEGDAWgBRraSg6NS9IY0DPe9ivSek+2T3bITBsBgNV
# HR8EZTBjMGGgX6BdhltodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtpb3BzL2Ny
# bC9NaWNyb3NvZnQlMjBQdWJsaWMlMjBSU0ElMjBUaW1lc3RhbXBpbmclMjBDQSUy
# MDIwMjAuY3JsMHkGCCsGAQUFBwEBBG0wazBpBggrBgEFBQcwAoZdaHR0cDovL3d3
# dy5taWNyb3NvZnQuY29tL3BraW9wcy9jZXJ0cy9NaWNyb3NvZnQlMjBQdWJsaWMl
# MjBSU0ElMjBUaW1lc3RhbXBpbmclMjBDQSUyMDIwMjAuY3J0MAwGA1UdEwEB/wQC
# MAAwFgYDVR0lAQH/BAwwCgYIKwYBBQUHAwgwDgYDVR0PAQH/BAQDAgeAMGYGA1Ud
# IARfMF0wUQYMKwYBBAGCN0yDfQEBMEEwPwYIKwYBBQUHAgEWM2h0dHA6Ly93d3cu
# bWljcm9zb2Z0LmNvbS9wa2lvcHMvRG9jcy9SZXBvc2l0b3J5Lmh0bTAIBgZngQwB
# BAIwDQYJKoZIhvcNAQEMBQADggIBAFeL5n8pBTSXPRm05dicbm+CuaLpcAM/kCh7
# yxKbo7LY1xYhw5yIa/elOWLjphVWufGgnnEXBqq42uGDPOAzFRFHuBlw8h27Cxlu
# osTMcxs8Ers9rgQb7NgnHHNufczmr7lzn7dkITnLwYo4l12xbkkj2VwC1L0eYtbh
# JEjsqbgXnaOH1ArOPb/rxqXtnarEuDvZiBMwbNl7LkQXlTmDSjh8AnF5V8OCmvAe
# Sz7DMG3zDtxmFbfzV0BseJWTz1ZiJzTXvOCVGh0sCC0m+xVBxpn+fE8kstkKIVO8
# D4MZrAt9roQFYH/AKo3dnTjrq88UuA76qpRaZhr0+zf2iF0gKAHBgGYPNnPZ73IH
# QRJMQifSCq/MoWQa38O3sfacDR2vgxvDZ+jfo7LQFXg+CCgH2hz6HZfhfD8SnTe9
# mAYHY/RMaHhR9+jJ0qlbvFjHaEBF3isAqWopsTJWVDMPEy47hwOIfkAyL9c4/ccI
# lzS0nFHRKxhN54OX1N/bNwZxwbSHLoX7Y+VSdWEfp/wrnbUofI5Kyhage4gZOMZX
# t33cxxVFGBrTkqpNuxNrAYWv9thMfdSEQvGVelAgLyedMjQkV/e8UD/la7N58dWd
# zcNlXFbfNRe/Fhzsf4SrW1IllyFuXI2GsZyXY1KHhCnAGk8p4td4JIuDIVtq6RoB
# XhAl0gAWMYIHRjCCB0ICAQEweDBhMQswCQYDVQQGEwJVUzEeMBwGA1UEChMVTWlj
# cm9zb2Z0IENvcnBvcmF0aW9uMTIwMAYDVQQDEylNaWNyb3NvZnQgUHVibGljIFJT
# QSBUaW1lc3RhbXBpbmcgQ0EgMjAyMAITMwAAAGByBiSKSgW42QAAAAAAYDANBglg
# hkgBZQMEAgEFAKCCBJ8wEQYLKoZIhvcNAQkQAg8xAgUAMBoGCSqGSIb3DQEJAzEN
# BgsqhkiG9w0BCRABBDAcBgkqhkiG9w0BCQUxDxcNMjYxMjIzMTE1ODQ3WjAvBgkq
# hkiG9w0BCQQxIgQgFc3l+x3o/++qZt8SwmRahBUi2RStQ83X9jc4jN1PQpEwgbkG
# CyqGSIb3DQEJEAIvMYGpMIGmMIGjMIGgBCA3y4y58L0ueLrSqjysZnGJR+zq52tM
# XNNfTKV6UrYCszB8MGWkYzBhMQswCQYDVQQGEwJVUzEeMBwGA1UEChMVTWljcm9z
# b2Z0IENvcnBvcmF0aW9uMTIwMAYDVQQDEylNaWNyb3NvZnQgUHVibGljIFJTQSBU
# aW1lc3RhbXBpbmcgQ0EgMjAyMAITMwAAAGByBiSKSgW42QAAAAAAYDCCA2EGCyqG
# SIb3DQEJEAISMYIDUDCCA0yhggNIMIIDRDCCAiwCAQEwggEJoYHhpIHeMIHbMQsw
# CQYDVQQGEwJVUzETMBEGA1UECBMKV2FzaGluZ3RvbjEQMA4GA1UEBxMHUmVkbW9u
# ZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9uMSUwIwYDVQQLExxNaWNy
# b3NvZnQgQW1lcmljYSBPcGVyYXRpb25zMScwJQYDVQQLEx5uU2hpZWxkIFRTUyBF
# U046QTUwMC0wNUUwLUQ5NDcxNTAzBgNVBAMTLE1pY3Jvc29mdCBQdWJsaWMgUlNB
# IFRpbWUgU3RhbXBpbmcgQXV0aG9yaXR5oiMKAQEwBwYFKw4DAhoDFQCXvzPIwr1J
# ZPPiLWOtCVFio3VCN6BnMGWkYzBhMQswCQYDVQQGEwJVUzEeMBwGA1UEChMVTWlj
# cm9zb2Z0IENvcnBvcmF0aW9uMTIwMAYDVQQDEylNaWNyb3NvZnQgUHVibGljIFJT
# QSBUaW1lc3RhbXBpbmcgQ0EgMjAyMDANBgkqhkiG9w0BAQsFAAIFAO7WMoYwIhgP
# MjAyNjEyMjMxMTQ0MDZaGA8yMDI2MTIyNDExNDQwNlowdzA9BgorBgEEAYRZCgQB
# MS8wLTAKAgUA7tYyhgIBADAKAgEAAgIm9gIB/zAHAgEAAgISOjAKAgUA7teEBgIB
# ADA2BgorBgEEAYRZCgQCMSgwJjAMBgorBgEEAYRZCgMCoAowCAIBAAIDB6EgoQow
# CAIBAAIDAYagMA0GCSqGSIb3DQEBCwUAA4IBAQBOL5IYP3OnoyZ2sBHiSfdp/VSx
# hoS7ZAt/4CwQ8IHjadpXw7BM7K3tfNvuYZE5Nk7XX/BOpB95FCocnPHF2o0eXLED
# lbX4hb4/gRKBTeC6Rm/V5tlPEa5D0D208ruDMENgiZDPq13My+YW904fJ3atGXge
# zxd5G6Li5VF7bU9mAlOZxFQCxuW9YssxmZOAaoqmgBhP7omz/Ktg96pv8nLbLoVj
# Tn4uC1FUxgSj90fHUX66VVAeY7JWfYUQXsK6ox3/3nD/k2koO0AO2oZl9BnLwZFB
# YU4UbM6cXDdgQqDfQWsVZZDno0EcnNg4flp0x47ZeUGFHxbozB4Tny9kkHlyMA0G
# CSqGSIb3DQEBAQUABIICAEf5wxgM/lgwOzNfVc730gIhn8qCVIl4wzTwDwVPL+4B
# drBXE3DV6NXPIpdacK7//KjzT22cqoK/AUUXF2XX9auc8cSMA90J9Rtchx04s0QT
# tdlt1b/8sOidcPF/x6Ms3jukeE+2hYzNoafjkmYWK/e4wPbrqFuaE8JmUn0J+5Iv
# plrRsnj5B7PgfWHwOtBxud8qIe9cLQRfOyOWevQGbtKKeZI/n66FyJcpD9RCC5a9
# BX0nd/T3/9iL+4UjjRpcsi5tZxw+5Q7qmGw3xAcMuKC/cMedcjOMQ0UZ5R9khVMK
# IQPeoJ0jS+DhPTSzAYy1AaSEpmH5maGYT19ByihvGrhNjYUXZ7roQITec3xFMxI4
# xrVk04IrCWLp/ipBrHgqmQ1zpHk63boPa4a6JA7YyPYNhBauuR3/BgmrEGRMFpVO
# D6BTJr4UUXQsx/MT9Am8xamy5VOhLMXCBohlbjNE8LAietpcBaELctCCJ149k2pl
# o0ZnRqeV19cFzMJj1rurveewf1sXHKhsTOymsXte4ADutpXkU91W5NTuByghfz0X
# Z33A8YjTKNs2mN1NY3soYcrOQ9YxE27RLjg5qAigmAIi5X4ZTT3exEymFDepaRi2
# s8Ufx2Vf6/aJBwREDICtSuQez1FhhFNSdwoV+DH591wJSV0GChS1r5gP66euAJZx
# SIG # End signature block

