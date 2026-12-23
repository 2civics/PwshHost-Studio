# PwshHost Studio

[![PowerShell Gallery](https://img.shields.io/powershellgallery/v/PwshHost-Studio?label=PowerShell%20Gallery&color=0078D6&cacheSeconds=3600)](https://www.powershellgallery.com/packages/PwshHost-Studio/)
[![GitHub Release](https://img.shields.io/github/v/release/2civics/PwshHost-Studio?label=GitHub%20Release&color=2EA44F&cacheSeconds=3600)](https://github.com/2civics/PwshHost-Studio/releases/latest/)
[![Builder Host 5.1 | 7.x](https://img.shields.io/badge/Builder%20Host-5.1%20%7C%207.x-5391FE)](https://www.powershellgallery.com/packages/PwshHost-Studio/)
[![Target EXE PowerShell 7.x](https://img.shields.io/badge/Target%20EXE-PowerShell%207.x%20only-2563EB)](https://github.com/2civics/PwshHost-Studio)
[![Platform Windows](https://img.shields.io/badge/Platform-Windows%2010%20%7C%2011-0078D6)](https://github.com/2civics/PwshHost-Studio)
[![License: MIT](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)

A Windows desktop GUI (PowerShell + WPF) for wrapping PowerShell scripts into **PowerShell 7.x (`pwsh.exe`)** Windows `.exe` launchers and per-user Inno Setup installers without messing with command-line flags by hand. You can run the studio itself from either **Windows PowerShell 5.1** or **PowerShell 7.x**, while the executables it builds target **PowerShell 7.x only**.

No cloud build service, no hardcoded personal paths, and no manual `Setup.iss` editing just to bump a version number. Pick your `.ps1`, check the populated metadata, attach an icon, and build.

---

<img width="886" height="1203" alt="Screenshot 2026-12-22 211630" src="https://github.com/user-attachments/assets/1574174a-70de-4faa-bf7e-212f9795fd0b" />

---

## What It Does

* **PowerShell 7.x Executable Wrappers**
  * Builds standalone Windows `.exe` launchers that target PowerShell 7.x (`pwsh.exe`) at runtime.
  * Streams the packaged script cleanly into PowerShell 7 so users get a double-click desktop launcher instead of a terminal prompt.
* **Automatic `#PSScriptInfo` Metadata Sync**
  * Reads `.VERSION` **verbatim** (for example, `3.0.2` instead of padding to `3.0.2.0`) and fills the version text box right when you pick a `.ps1` file.
  * Reads `.GUID` from `#PSScriptInfo` and keeps it steady as the installer `AppId` across releases so newer builds upgrade existing installs in place instead of piling up duplicate entries in **Installed apps**.
  * Handles scripts missing `.GUID`, `.VERSION`, or both without throwing errors.
* **Icon & Taskbar Integration**
  * Accepts multi-size transparent `.ico` assets and embeds them into the compiled `.exe` and installer.
  * Assigns window icons explicitly and supports `SetCurrentProcessExplicitAppUserModelID` so running apps do not fall back to the default PowerShell icon in the title bar or taskbar.
* **Inno Setup Packaging (`Setup.iss`)**
  * Generates per-user Inno Setup scripts wired with the app name, exact version, persistent `AppId`, icon, shortcuts, and PowerShell 7.x check.
  * Keeps source files, `LICENSE`, and `README.md` alongside the installed launcher when you want users to inspect what they are running.
* **Built-In Quality-of-Life Features**
  * Launches from either PowerShell 5.1 or PowerShell 7.x.
  * Uses file picker dialogs instead of assuming fixed folder paths.
  * Keeps build output readable so you can spot issues before compiling an installer.
* **Optional Azure Artifact Signing:** Sign the `.ps1` (staged copy or original in place), compiled `.EXE`, Inno Setup installer, and uninstaller in one build using per-user config stored outside your repo.

---

## Builder Host vs. Output EXE Compatibility

| Component | Supported Versions | Notes |
| :--- | :--- | :--- |
| **PwshHost Studio (`PwshHost-Studio.ps1`)** | Windows PowerShell 5.1 or PowerShell 7.x | Run the builder GUI from whichever PowerShell host you prefer |
| **Compiled `.exe` Wrapper Output** | PowerShell 7.x (`pwsh.exe`) **only** | Target machines need PowerShell 7.x installed to run the wrapper |
| **Installer Generation (Optional)** | Inno Setup (6 or 7) | Only needed if you want to compile `Setup.iss` into a `Setup.exe` |

## Optional Code Signing (Azure Artifact Signing)

Code signing is **off by default** and contains no hardcoded account settings. When enabled, **Build Embedded .EXE** signs and verifies outputs in order—`.ps1`, `.EXE`, uninstaller, and Setup installer—using `signtool.exe` and `Azure.CodeSigning.Dlib.dll`.

### Prerequisites (Only Needed If Signing)

- An **Azure Artifact Signing** account with an active **Public Trust** certificate profile and the **Artifact Signing Certificate Profile Signer** role assigned to your account.
- **Windows SDK `signtool.exe` (x64)** (any compatible build; SDK `10.0.20348` is skipped automatically).
- **Artifact Signing Client Tools** and **Azure CLI**:
  ```powershell
  winget install -e --id Microsoft.Azure.ArtifactSigningClientTools
  winget install -e --id Microsoft.AzureCLI
  az login

### What It Does Not Do
* **It does not compile Windows PowerShell 5.1 `.exe` wrappers.** The builder runs on 5.1 or 7.x, but the generated executables strictly target PowerShell 7.x.
* **It does not bundle the entire PowerShell 7 runtime inside the `.exe`.** The generated Inno Setup script handles prompting/checking for PowerShell 7.x on the target machine instead of bloating every small utility by hundreds of megabytes.
* **It does not bypass Windows SmartScreen on its own.** Unsigned or newly signed open-source binaries typically trigger SmartScreen warnings until they build download reputation.

---

## Requirements

* **Windows 10** or **Windows 11**
* **Windows PowerShell 5.1** or **PowerShell 7.x** to run `PwshHost-Studio.ps1`
* **PowerShell 7.x (`pwsh.exe`)** on any machine running the generated `.exe` wrappers
* **Inno Setup** (optional, required only when compiling `Setup.iss` into an installer)

---

## Installation

### Option 1: Install from the PowerShell Gallery

```powershell
Install-Script -Name PwshHost-Studio -Scope CurrentUser
```

Then launch it from any PowerShell terminal:

```powershell
PwshHost-Studio
```

### Option 2: Download from GitHub

Download `PwshHost-Studio.ps1` from the [Latest Release](https://github.com/2civics/PwshHost-Studio/releases/latest/) or clone the repository:

```powershell
git clone [https://github.com/2civics/PwshHost-Studio.git](https://github.com/2civics/PwshHost-Studio.git)
cd PwshHost-Studio
.\PwshHost-Studio.ps1
```

### Option 3: Windows Installer & Executable

Download the latest Windows installer (`*-Setup-*.exe`) from the **[Latest Release](https://github.com/2civics/PwshHost-Studio/releases/latest/)** page.

* **Native `.exe` launcher:** Installs a Windows executable with Start Menu (and optional Desktop) shortcuts—no manual script launch needed.
* **PowerShell 7.x requirement:** Compiled launcher builds require **PowerShell 7.x**. If it isn't installed yet, the installer can prompt to install it via `winget` or the official PowerShell GitHub release.
* **Open-source transparency:** Keeps the `.ps1` source script (along with `LICENSE` and `README.md`) in the install folder (`%LOCALAPPDATA%\Programs\<AppName>`) so you can inspect or run it directly anytime.

---

## Metadata & In-Place Upgrades

When you select a `.ps1` file in **PwshHost Studio**, the studio inspects its `#PSScriptInfo` header:

| `#PSScriptInfo` State | Version Box Behavior | Installer `AppId` Behavior |
| :--- | :--- | :--- |
| **Both `.GUID` and `.VERSION` present** | Populates `.VERSION` verbatim (e.g., `3.0.2`) | Reuses `.GUID` across every version so upgrades install in place |
| **`.GUID` present, `.VERSION` missing** | Keeps the field editable with a fallback version | Reuses `.GUID` cleanly |
| **`.GUID` missing, `.VERSION` present** | Populates `.VERSION` verbatim | Creates/reads a persistent per-script `<script>.appid` sidecar GUID so repeat builds stay matched |
| **Both missing** | Uses a fallback version (editable before build) | Uses the persistent `<script>.appid` sidecar GUID and logs a non-blocking note |

Keeping `.GUID` unchanged while bumping `.VERSION` is what lets Inno Setup replace the previous release cleanly in **Settings > Apps > Installed apps** instead of registering a second copy.

---

## Creating a Desktop Shortcut (Hidden Console Window)

Running a WPF script from a standard shortcut briefly flashes (or leaves behind) a console window unless it starts hidden. Here are two clean ways to set up a one-click shortcut:

### Method 1: Using PowerShell Desktop Shortcut Creator (GUI)

If you don't want to set shortcut flags by hand, use my [**PowerShell Desktop Shortcut Creator**](https://github.com/2civics/PowerShell-Desktop-Shortcut-Creator) — a dark-mode GUI made for creating `.lnk` desktop shortcuts with hidden console launch settings.

1. Download or install **PowerShell Desktop Shortcut Creator** from https://github.com/2civics/PowerShell-Desktop-Shortcut-Creator.
2. Browse to `PwshHost-Studio.ps1`:
   * **PowerShell 7 Gallery install location:** `%USERPROFILE%\Documents\PowerShell\Scripts\PwshHost-Studio.ps1`
   * **PowerShell 5.1 Gallery install location:** `%USERPROFILE%\Documents\WindowsPowerShell\Scripts\PwshHost-Studio.ps1`
   * **Manual GitHub download:** wherever you saved `PwshHost-Studio.ps1`
3. Pick `powershell.exe` or `pwsh.exe`, turn on the hidden console option, and save the shortcut to your Desktop.

### Method 2: Pure PowerShell Command

**For Windows PowerShell 5.1 (`powershell.exe`):**

```powershell
# Adjust $ScriptPath if you saved the script somewhere else
$ScriptPath = "$env:USERPROFILE\Documents\WindowsPowerShell\Scripts\PwshHost-Studio.ps1"
$ShortcutPath = "$env:USERPROFILE\Desktop\PwshHost Studio.lnk"

$WshShell = New-Object -ComObject WScript.Shell
$Shortcut = $WshShell.CreateShortcut($ShortcutPath)
$Shortcut.TargetPath = "$env:SystemRoot\System32\WindowsPowerShell\v1.0\powershell.exe"
$Shortcut.Arguments = "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$ScriptPath`""
$Shortcut.WorkingDirectory = Split-Path -Path $ScriptPath -Parent
$Shortcut.WindowStyle = 7
$Shortcut.Description = "PwshHost Studio"
$Shortcut.Save()
```

**For PowerShell 7 (`pwsh.exe`):**

```powershell
# Adjust $ScriptPath if you saved the script somewhere else
$ScriptPath = "$env:USERPROFILE\Documents\PowerShell\Scripts\PwshHost-Studio.ps1"
$ShortcutPath = "$env:USERPROFILE\Desktop\PwshHost Studio.lnk"

$WshShell = New-Object -ComObject WScript.Shell
$Shortcut = $WshShell.CreateShortcut($ShortcutPath)
$Shortcut.TargetPath = (Get-Command pwsh.exe).Source
$Shortcut.Arguments = "-NoProfile -STA -WindowStyle Hidden -ExecutionPolicy Bypass -File `"$ScriptPath`""
$Shortcut.WorkingDirectory = Split-Path -Path $ScriptPath -Parent
$Shortcut.WindowStyle = 7
$Shortcut.Description = "PwshHost Studio"
$Shortcut.Save()
```

*(Setting `$Shortcut.WindowStyle = 7` launches the host minimized/hidden from Explorer so you avoid the brief console flash.)*

---

## Tips, Tricks & Troubleshooting

* **Why Inno Setup opens a script instead of a visual wizard:**
  Inno Setup's built-in **Script Wizard** (`File > New...` in `ISIDE.exe`) is a one-way generator for brand-new scripts—it doesn't reload existing `.iss` files back into wizard screens. Let **PwshHost Studio** regenerate `Setup.iss` for you whenever settings change, or use a third-party round-trip GUI like **Inno Script Studio** if you prefer visual editing of existing `.iss` files.
* **Version showing as `3.0.2.0` instead of `3.0.2`:**
  Keep `.VERSION` parsed as a raw string rather than casting it through `[version]` (`System.Version`), which pads missing parts. Use the exact string for `AppVersion` in `Setup.iss`, and only pad to four parts for Windows PE version resources if a compiler specifically requires it.
* **Custom `.exe` icon works, but the title bar shows the PowerShell icon on launch:**
  Stamping the `.ico` into the `.exe` updates its Win32 resource table, not necessarily the WPF window icon at runtime. Make sure your script assigns `$window.Icon` (and icons on child dialogs) *before* calling `ShowDialog()`, and runs `SetCurrentProcessExplicitAppUserModelID` early so Windows doesn't group the window under `pwsh.exe`.
* **Duplicate entries in Installed apps after updating:**
  Make sure your target script keeps the same `.GUID` in `#PSScriptInfo` across versions (or keeps its `.appid` sidecar file next to it if it doesn't have a `.GUID`).
* **Blocked script after downloading directly from GitHub:**
  Run `Unblock-File` on the downloaded `.ps1` before running it:
  ```powershell
  Unblock-File -Path .\PwshHost-Studio.ps1
  ```

---

## Open-Source Distribution & Code Signing Notes

Commercial Authenticode certificates have gotten expensive and awkward for solo open-source developers because private keys now require hardware tokens or cloud HSMs. If you're shipping free utilities built with **PwshHost Studio**, the practical approaches usually come down to:

* **Keep the `.ps1` / PowerShell Gallery release front and center.** PowerShell users often prefer reading or installing the plain script via `Install-Script`, with the `.exe` / `Setup.exe` available as a convenience download.
* **Publish SHA-256 checksums (`Get-FileHash`) alongside GitHub Releases.** Build cleanly from public source (ideally via GitHub Actions) so anyone can verify the binaries match the repo.
* **Consider free open-source signing (like SignPath Foundation).** If you move builds into automated CI on a public OSS repo, you may qualify for free signing so your publisher identity carries across updates.
* **Report Defender false positives directly.** Heuristic scanners sometimes flag freshly compiled launcher binaries; submitting the specific release hash to Microsoft's false-positive portal is free.

---

## Release Notes

## v1.1.2 — `.ps1` Authenticode Signing & Verification Fix

### Fixed
- **Stale signature block stripping:** Fixed the regex in `Invoke-SignScriptInPlace` (which previously looked for `# SIG #` prefixes on signature body lines and failed to match real `# MII...` blocks) so existing and stacked signature blocks are cleanly removed before re-signing.
- **UTF-8 BOM & CRLF normalization:** Updated `Copy-ScriptAsUtf8Bom` to strictly validate UTF-8/UTF-16 bytes even when a BOM is already present, normalize line endings to Windows `CRLF`, strip any prior signature blocks, and write clean UTF-8 with BOM for both staged and in-place signing.

### Added
- **Full post-sign `.ps1` verification (`Assert-ScriptSignatureValid`):** After signing (and after overwriting the original file in in-place mode), verifies UTF-8 BOM, single trailing signature block structure, `Get-AuthenticodeSignature` (`Valid` + signer + RFC 3161 timestamp), and `signtool.exe verify /pa /q`, logging verified signer details in the Build Log.

## What's New in v1.1.0

### Added
- **Optional Azure Artifact Signing** (`signtool.exe` + `Azure.CodeSigning.Dlib.dll`) wired straight into the build pipeline—disabled by default with zero hardcoded account info.
- **Per-user config storage** saved to `%LOCALAPPDATA%\PwshHostStudio\signing-config.json` (never written into the script folder or repo).
- **Two config modes:** enter Endpoint URI, Account Name, and Profile Name inline (auto-generates `metadata.generated.json` with an option to exclude unused Azure credential providers) or point at an existing `metadata.json`.
- **Sequential signing and verification** for `.ps1` (UTF-8 with BOM), compiled `.EXE` (with `/d` and optional `/du`), and Inno Setup installer + uninstaller (`SignedUninstaller=yes` via `/Sazsign`).
- **Optional in-place `.ps1` signing** (unchecked by default): signs the original script in its current folder first using a temp copy, strips any old trailing `# SIG #` block, verifies the signature and timestamp, and only then overwrites the original so it is ready to zip or publish while the EXE and installer embed/pack that signed file.
- **Per-script `.PROJECTURI` auto-fill** for `/du` from `#PSScriptInfo` (not saved globally; manual edits stick for the currently loaded script).
- **Tool detection & diagnostics:** auto-discovers x64 `signtool.exe` (skipping `10.0.20348`), `Azure.CodeSigning.Dlib.dll`, and Azure CLI (`az`), with manual overrides, a **Check Signing Tools** button, and a header status badge (`Signing off` / `Signing ready` / `Signing incomplete`).

### Changed & Fixed
- **Code Signing Settings layout:** pinned **Save Settings**, **Clear Saved**, and **Check Signing Tools** outside the scroll area and auto-resized the window to fit the current monitor when expanded (restores prior height/position when collapsed).
- **Per-user installer finish page:** removed the `[Run]` post-install launch checkbox from generated `Setup.iss` files so non-elevated per-user installs don't throw errors when wrapping `requireAdministrator` apps.


### v1.0.0 — Initial Release

* Initial release of **PwshHost Studio** (launch from PowerShell 5.1 or 7.x to build **PowerShell 7.x** `.exe` wrappers).
* Reads `.VERSION` verbatim and `.GUID` from `#PSScriptInfo`, populating the version text box right away with safe fallbacks when either is missing.
* Keeps `AppId` steady across builds so upgrades replace existing installs in place.
* Supports multi-size transparent `.ico` assets, explicit window/dialog icons, and `SetCurrentProcessExplicitAppUserModelID` handling.
* Generates per-user Inno Setup scripts (`Setup.iss`) with PowerShell 7.x checking and shortcut configuration.

---

## License

Licensed under the [MIT License](LICENSE) — Copyright (c) 2026 Danny Wareham (`waresoft` / `2civics`).