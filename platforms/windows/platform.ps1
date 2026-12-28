# Windows 11 platform module - dot-sourced by install.ps1.
# Keep this file ASCII-only (Windows PowerShell 5.1 reads BOM-less files as ANSI).

$script:WindowsDir = Join-Path $script:DotfilesDir "platforms\windows"

function Set-PlatformHostname {
    param([string]$Name)

    Write-Info "Setting hostname to '$Name'..."
    $registryName = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName").ComputerName
    if ($registryName -ieq $Name) { Write-Info "Hostname is already '$Name'."; return }

    try {
        if (Test-IsAdmin) {
            Rename-Computer -NewName $Name -Force -ErrorAction Stop
        } else {
            # Only this one step needs admin rights: elevate just for it and carry on afterwards
            Write-Info "Requesting administrator rights for the rename (UAC prompt) ..."
            Start-Process powershell -Verb RunAs -Wait -ArgumentList @(
                "-NoProfile", "-ExecutionPolicy", "Bypass",
                "-Command", "Rename-Computer -NewName '$Name' -Force"
            )
        }
        $registryName = (Get-ItemProperty "HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName").ComputerName
        if ($registryName -ieq $Name) {
            Write-Warn "You must restart your computer for the hostname change to take effect."
        } else {
            Write-Err "Hostname was not changed (UAC declined or the name is invalid)."
        }
    } catch {
        Write-Err "Failed to set hostname. Error: $_"
    }
}

function Install-PlatformPackages {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        Write-Err "winget not found. Install 'App Installer' from the Microsoft Store and re-run."
        return
    }
    if (Test-IsAdmin) {
        Write-Warn "Running elevated: some installers (e.g. Spotify) refuse to install from an admin shell."
    }

    foreach ($id in Get-ListEntries (Join-Path $script:WindowsDir "packages.txt")) {
        winget list --id $id --exact --accept-source-agreements 2>&1 | Out-Null
        if ($LASTEXITCODE -eq 0) { Write-Info "$id already installed, skipping."; continue }

        Write-Info "Installing $id ..."
        winget install --id $id --source winget --exact --silent --accept-package-agreements --accept-source-agreements
        if ($LASTEXITCODE -ne 0) { Write-Warn "Could not install $id (exit code $LASTEXITCODE)." }
    }
    Update-SessionPath
}

# Per-user font installation (no admin rights): copy to %LOCALAPPDATA%\Microsoft\Windows\Fonts and register in HKCU
function Install-PlatformFonts {
    $fontDir = Join-Path $env:LOCALAPPDATA "Microsoft\Windows\Fonts"
    $regPath = "HKCU:\Software\Microsoft\Windows NT\CurrentVersion\Fonts"
    New-Item -ItemType Directory -Path $fontDir -Force | Out-Null
    if (-not (Test-Path $regPath)) { New-Item -Path $regPath -Force | Out-Null }

    $changed = 0
    $files = Get-ChildItem (Join-Path $script:DotfilesDir "fonts") -Recurse -File | Where-Object { $_.Extension -in ".ttf", ".otf" }
    foreach ($font in $files) {
        $dest = Join-Path $fontDir $font.Name
        $same = (Test-Path $dest) -and ((Get-FileHash $dest).Hash -eq (Get-FileHash $font.FullName).Hash)
        if (-not $same) {
            try { Copy-Item $font.FullName $dest -Force; $changed++ }
            catch { Write-Warn "Could not copy $($font.Name) (in use? close apps using it and re-run)."; continue }
        }
        $type = if ($font.Extension -eq ".otf") { "OpenType" } else { "TrueType" }
        Set-ItemProperty -Path $regPath -Name "$($font.BaseName) ($type)" -Value $dest -Type String
    }
    Write-Info "Fonts: $changed file(s) installed or updated in $fontDir"

    if ($changed -gt 0) {
        # Tell running programs that the font list changed (new terminal windows pick it up either way)
        try {
            Add-Type -Namespace Win32 -Name FontNotify -MemberDefinition '[DllImport("user32.dll", SetLastError=true)] public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, IntPtr lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);' -ErrorAction SilentlyContinue
            $result = [UIntPtr]::Zero
            [void][Win32.FontNotify]::SendMessageTimeout([IntPtr]0xffff, 0x001D, [UIntPtr]::Zero, [IntPtr]::Zero, 2, 1000, [ref]$result)
        } catch {
            Write-Warn "Could not broadcast the font change - restart Windows Terminal if it does not show the font."
        }
    }
}

# Sets every property from terminal-defaults.json (color scheme, font, ...) as profiles.defaults in a
# Windows Terminal settings.json. Keeps a backup. Throws if the settings cannot be parsed.
function Merge-TerminalDefaults {
    param([string]$SettingsPath, [string]$DefaultsPath)

    # Fails on files with comments in Windows PowerShell 5.1 - then the settings stay untouched
    $settings = Get-Content $SettingsPath -Raw | ConvertFrom-Json -ErrorAction Stop
    $wanted   = Get-Content $DefaultsPath -Raw | ConvertFrom-Json -ErrorAction Stop

    if (-not $settings.PSObject.Properties["profiles"]) {
        $settings | Add-Member -NotePropertyName profiles -NotePropertyValue ([pscustomobject]@{})
    }
    if (-not $settings.profiles.PSObject.Properties["defaults"]) {
        $settings.profiles | Add-Member -NotePropertyName defaults -NotePropertyValue ([pscustomobject]@{})
    }
    $defaults = $settings.profiles.defaults
    foreach ($prop in $wanted.PSObject.Properties) {
        if ($defaults.PSObject.Properties[$prop.Name]) { $defaults.($prop.Name) = $prop.Value }
        else { $defaults | Add-Member -NotePropertyName $prop.Name -NotePropertyValue $prop.Value }
    }

    Copy-Item $SettingsPath "$SettingsPath.bak" -Force
    $settings | ConvertTo-Json -Depth 32 | Set-Content $SettingsPath -Encoding UTF8
}

# Windows Terminal: register the Predawn color scheme (settings fragment), then make scheme + font the default
function Set-PlatformTerminal {
    $fragmentDir = Join-Path $env:LOCALAPPDATA "Microsoft\Windows Terminal\Fragments\dotfiles"
    New-Item -ItemType Directory -Path $fragmentDir -Force | Out-Null
    Copy-Item (Join-Path $script:WindowsDir "predawn.scheme.json") (Join-Path $fragmentDir "predawn.json") -Force
    Write-Info "Registered the Predawn color scheme for Windows Terminal."

    $settingsPath = Join-Path $env:LOCALAPPDATA "Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"
    if (-not (Test-Path $settingsPath)) {
        Write-Warn "Windows Terminal settings not found - pick the 'Predawn' scheme and the font manually."
        return
    }

    try {
        Merge-TerminalDefaults -SettingsPath $settingsPath -DefaultsPath (Join-Path $script:WindowsDir "terminal-defaults.json")
        Write-Info "Predawn + Source Code Pro are now the Windows Terminal defaults (backup: settings.json.bak)."
    } catch {
        Write-Warn "Could not edit Windows Terminal settings automatically - set the 'Predawn' scheme and the font in Settings > Appearance."
    }
}

function Set-RegistryDword {
    param([string]$Path, [string]$Name, [int]$Value)
    if (-not (Test-Path $Path)) { New-Item -Path $Path -Force | Out-Null }
    Set-ItemProperty -Path $Path -Name $Name -Value $Value -Type DWord
}

function Restart-Explorer {
    Write-Info "Restarting explorer.exe..."
    Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
    Start-Sleep -Seconds 2
    # Windows normally restarts the shell on its own - only start it if that did not happen
    if (-not (Get-Process -Name explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
}

# Returns $true when a change requires an Explorer restart
function Enable-ClassicContextMenu {
    Write-Info "Enabling classic context menu..."

    $clsid = "{86ca1aa0-34aa-4e8b-a509-50c905bae2a2}"
    if (Test-Path "HKCU:\Software\Classes\CLSID\$clsid\InprocServer32") {
        Write-Info "Classic context menu is already enabled."
        return $false
    }
    reg.exe add "HKCU\Software\Classes\CLSID\$clsid\InprocServer32" /f /ve | Out-Null
    Write-Info "Classic context menu enabled."
    return $true
}

function Set-SystemTweaks {
    Write-Info "Applying tweaks..."
    $personalize = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize"
    $advanced    = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\Advanced"
    $sessionInfo = "HKCU:\Software\Microsoft\Windows\CurrentVersion\Explorer\SessionInfo"

    # Enable the system dark mode
    Set-RegistryDword $personalize "AppsUseLightTheme" 0
    Set-RegistryDword $personalize "SystemUsesLightTheme" 0

    # Explorer tweaks
    Set-RegistryDword $advanced "HideFileExt" 0
    Set-RegistryDword $advanced "Hidden" 1
    Set-RegistryDword $advanced "FullPathAddressBar" 1
    Set-RegistryDword $sessionInfo "RestorePreviousFolder" 1
}
