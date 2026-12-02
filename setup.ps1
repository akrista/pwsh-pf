$profileSourceUri = 'https://github.com/akrista/pwsh-pf/raw/master/Microsoft.PowerShell_profile.ps1'
$themeSourceUri = 'https://raw.githubusercontent.com/akrista/.akrista/refs/heads/master/config/omp/lambdageneration.omp.json'
$Force = $args -contains '--force' -or $args -contains '-f' -or $args -contains '-Force'
$AllowCopy = $args -contains '--allow-copy' -or $args -contains '-AllowCopy'

function Enable-Tls12 {
    try {
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
    } catch {
        Write-Verbose "Unable to enable TLS 1.2 explicitly: $_"
    }
}

Enable-Tls12

function Update-SessionPath {
    $extraDirs = @(
        (Join-Path $HOME '.local\bin'),
        (Join-Path $HOME '.bun\bin'),
        (Join-Path $HOME '.cargo\bin'),
        (Join-Path $HOME '.grok\bin'),
        (Join-Path $HOME '.opencode\bin'),
        (Join-Path $HOME 'scoop\shims'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links'),
        (Join-Path $env:APPDATA 'npm')
    )
    $machinePath = [Environment]::GetEnvironmentVariable('Path', 'Machine')
    $userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
    foreach ($entry in ($extraDirs + ($userPath -split ';') + ($machinePath -split ';'))) {
        if (-not [string]::IsNullOrWhiteSpace($entry) -and (Test-Path -LiteralPath $entry)) {
            $trimmed = $entry.TrimEnd('\')
            $existing = ($env:PATH -split ';') | ForEach-Object { $_.TrimEnd('\') }
            if ($existing -notcontains $trimmed) {
                $env:PATH = "$entry;$env:PATH"
            }
        }
    }
}

function Test-IsAdministrator {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]$identity
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Test-SymlinkSupport {
    $probeDir = Join-Path ([IO.Path]::GetTempPath()) ("symlink-probe-" + [guid]::NewGuid().ToString('N'))
    try {
        New-Item -ItemType Directory -Path $probeDir -Force | Out-Null
        $target = Join-Path $probeDir 'target.txt'
        Set-Content -LiteralPath $target -Value 'probe'
        New-Item -ItemType SymbolicLink -Path (Join-Path $probeDir 'link.txt') -Value $target -ErrorAction Stop | Out-Null
        return $true
    } catch {
        return $false
    } finally {
        Remove-Item -LiteralPath $probeDir -Recurse -Force -ErrorAction SilentlyContinue
    }
}

function Test-Command {
    param([Parameter(Mandatory)][string]$Name)
    $null -ne (Get-Command -Name $Name -ErrorAction SilentlyContinue)
}

function Save-UriToFile {
    param(
        [Parameter(Mandatory)][string]$Uri,
        [Parameter(Mandatory)][string]$OutFile
    )

    $client = New-Object System.Net.WebClient
    try {
        $client.DownloadFile($Uri, $OutFile)
    } finally {
        $client.Dispose()
    }
}

function Get-ProfileDir {
    switch ($PSVersionTable.PSEdition) {
        'Core' { Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'PowerShell'; break }
        'Desktop' { Join-Path ([Environment]::GetFolderPath('MyDocuments')) 'WindowsPowerShell'; break }
        default { throw "Unsupported PowerShell edition: $($PSVersionTable.PSEdition)" }
    }
}

function Test-InternetConnection {
    $response = $null
    try {
        $request = [System.Net.WebRequest]::Create('https://github.com')
        $request.Method = 'HEAD'
        $request.Timeout = 10000
        $response = $request.GetResponse()
        return $true
    } catch {
        Write-Warning 'Internet connection is required but GitHub is not reachable.'
        return $false
    } finally {
        if ($response) {
            $response.Close()
        }
    }
}

function Save-ProfileBackup {
    param([Parameter(Mandatory)][string]$ProfilePath)

    if (-not (Test-Path -Path $ProfilePath -PathType Leaf)) {
        return $null
    }

    $timestamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $backupPath = Join-Path (Split-Path -Path $ProfilePath -Parent) "oldprofile-$timestamp.ps1"
    Copy-Item -Path $ProfilePath -Destination $backupPath -Force
    return $backupPath
}

function Get-ProfileLinkTarget {
    param([Parameter(Mandatory)][string]$ProfilePath)

    $item = Get-Item -LiteralPath $ProfilePath -Force -ErrorAction SilentlyContinue
    if ($item -and $item.LinkType -eq 'SymbolicLink') {
        return @($item.Target)[0]
    }
    return $null
}

function New-ProfileLink {
    param(
        [Parameter(Mandatory)][string]$ProfilePath,
        [Parameter(Mandatory)][string]$Target
    )

    # The previous profile (file or stale link) was backed up by the caller.
    if (Test-Path -LiteralPath $ProfilePath) {
        Remove-Item -LiteralPath $ProfilePath -Force
    }
    try {
        New-Item -ItemType SymbolicLink -Path $ProfilePath -Target $Target -ErrorAction Stop | Out-Null
        return $true
    } catch {
        return $false
    }
}

function Install-Profile {
    param(
        [Parameter(Mandatory)][string]$SourceUri,
        [Parameter(Mandatory)][string]$ProfilePath
    )

    $profileDir = Split-Path -Path $ProfilePath -Parent
    if (-not (Test-Path -Path $profileDir)) {
        New-Item -Path $profileDir -ItemType Directory -Force | Out-Null
    }

    # Run from a checkout: link the profile to it so `git pull` (uak) updates the profile and
    # local commits take effect without a push. Without symlink rights, fall back to a copy.
    $localProfile = if ($PSScriptRoot) { Join-Path $PSScriptRoot 'Microsoft.PowerShell_profile.ps1' } else { $null }
    if ($localProfile -and (Test-Path -Path $localProfile -PathType Leaf)) {
        $currentTarget = Get-ProfileLinkTarget -ProfilePath $ProfilePath
        if ($currentTarget -and ([IO.Path]::GetFullPath($currentTarget) -eq [IO.Path]::GetFullPath($localProfile))) {
            Write-Host "PowerShell profile is already linked to [$localProfile]."
            return
        }

        $backupPath = Save-ProfileBackup -ProfilePath $ProfilePath
        if (New-ProfileLink -ProfilePath $ProfilePath -Target $localProfile) {
            Write-Host "PowerShell profile [$ProfilePath] linked to [$localProfile]."
        } else {
            Copy-Item -Path $localProfile -Destination $ProfilePath -Force
            Write-Warning 'Could not create a symlink (needs Developer Mode or an elevated shell); copied the profile instead.'
            Write-Host "PowerShell profile installed to [$ProfilePath]."
        }
        if ($backupPath) {
            Write-Host "Previous profile backed up to [$backupPath]."
        }
        return
    }

    $tempProfile = Join-Path $env:TEMP 'Microsoft.PowerShell_profile.ps1'
    try {
        Save-UriToFile -Uri $SourceUri -OutFile $tempProfile
        $backupPath = Save-ProfileBackup -ProfilePath $ProfilePath
        Copy-Item -Path $tempProfile -Destination $ProfilePath -Force

        Write-Host "PowerShell profile installed to [$ProfilePath]."
        if ($backupPath) {
            Write-Host "Previous profile backed up to [$backupPath]."
        }
    } finally {
        Remove-Item -Path $tempProfile -ErrorAction SilentlyContinue
    }
}

function Install-CustomProfile {
    param(
        [Parameter(Mandatory)][string]$ProfilePath
    )

    $profileDir = Split-Path -Path $ProfilePath -Parent
    if (-not (Test-Path -Path $profileDir)) {
        New-Item -Path $profileDir -ItemType Directory -Force | Out-Null
    }
    $customTarget = Join-Path $profileDir 'custom.ps1'

    # Same link-or-copy rule as the profile: from a checkout link it (git pull keeps it current),
    # otherwise download it from the repository.
    $localCustom = if ($PSScriptRoot) { Join-Path $PSScriptRoot 'custom.ps1' } else { $null }
    if ($localCustom -and (Test-Path -Path $localCustom -PathType Leaf)) {
        $item = Get-Item -LiteralPath $customTarget -Force -ErrorAction SilentlyContinue
        if ($item -and $item.LinkType -eq 'SymbolicLink' -and
            ([IO.Path]::GetFullPath(@($item.Target)[0]) -eq [IO.Path]::GetFullPath($localCustom))) {
            Write-Host "custom.ps1 is already linked to [$localCustom]."
            return
        }
        Remove-Item -LiteralPath $customTarget -Force -ErrorAction SilentlyContinue
        try {
            New-Item -ItemType SymbolicLink -Path $customTarget -Target $localCustom -ErrorAction Stop | Out-Null
            Write-Host "custom.ps1 [$customTarget] linked to [$localCustom]."
        } catch {
            Copy-Item -Path $localCustom -Destination $customTarget -Force
            Write-Warning 'Could not symlink custom.ps1; copied it instead.'
        }
        return
    }

    $tempCustom = Join-Path $env:TEMP 'custom.ps1'
    try {
        Save-UriToFile -Uri ($profileSourceUri -replace 'Microsoft\.PowerShell_profile\.ps1', 'custom.ps1') -OutFile $tempCustom
        Copy-Item -Path $tempCustom -Destination $customTarget -Force
        Write-Host "custom.ps1 installed to [$customTarget]."
    } catch {
        Write-Warning "Failed to install custom.ps1. Error: $_"
    } finally {
        Remove-Item -Path $tempCustom -ErrorAction SilentlyContinue
    }
}

function Install-WinGetPackage {
    param(
        [Parameter(Mandatory)][string]$Id,
        [Parameter(Mandatory)][string]$Name
    )

    if (-not (Test-Command winget)) {
        Write-Warning "winget was not found. Skipping $Name."
        return $false
    }

    try {
        winget install --id $Id --exact --source winget --accept-source-agreements --accept-package-agreements --silent
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "winget failed to install $Name. Exit code: $LASTEXITCODE"
            return $false
        }
        return $true
    } catch {
        Write-Warning "Failed to install $Name. Error: $_"
        return $false
    }
}

function Install-OhMyPoshTheme {
    param(
        [string]$ThemeName = 'lambdageneration',
        [string]$ThemeUri = $themeSourceUri
    )

    $profileDir = Get-ProfileDir
    if (-not (Test-Path -Path $profileDir)) {
        New-Item -Path $profileDir -ItemType Directory -Force | Out-Null
    }

    $themePath = Join-Path $profileDir "$ThemeName.omp.json"
    $localTheme = Join-Path $HOME ".akrista\config\omp\$ThemeName.omp.json"

    try {
        if (Test-Path -Path $localTheme -PathType Leaf) {
            Copy-Item -Path $localTheme -Destination $themePath -Force
        } else {
            Save-UriToFile -Uri $ThemeUri -OutFile $themePath
        }
        Write-Host "Oh My Posh theme installed to [$themePath]."
        return $themePath
    } catch {
        Write-Warning "Failed to install Oh My Posh theme. Error: $_"
        return $null
    }
}

function Get-InstalledFontName {
    try {
        Add-Type -AssemblyName System.Drawing -ErrorAction Stop
        return (New-Object System.Drawing.Text.InstalledFontCollection).Families.Name
    } catch {
        Write-Warning "Unable to inspect installed fonts. Error: $_"
        return @()
    }
}

function Install-NerdFont {
    param(
        [string]$FontName = 'CascadiaCode',
        [string]$FontDisplayName = 'CaskaydiaCove NF',
        [string]$Version = '3.2.1'
    )

    if ((Get-InstalledFontName) -contains $FontDisplayName) {
        Write-Host "Font [$FontDisplayName] is already installed."
        return $true
    }

    if (-not (Test-IsAdministrator) -and -not (Test-Command gsudo)) {
        Write-Warning "Skipping machine font installation for [$FontDisplayName] (requires Administrator or gsudo)."
        return $false
    }

    $fontZipUrl = "https://github.com/ryanoasis/nerd-fonts/releases/download/v$Version/$FontName.zip"
    $zipFilePath = Join-Path $env:TEMP "$FontName.zip"
    $extractPath = Join-Path $env:TEMP $FontName

    try {
        Remove-Item -Path $extractPath -Recurse -Force -ErrorAction SilentlyContinue
        Save-UriToFile -Uri $fontZipUrl -OutFile $zipFilePath
        Expand-Archive -Path $zipFilePath -DestinationPath $extractPath -Force

        if (Test-IsAdministrator) {
            $fontShellFolder = (New-Object -ComObject Shell.Application).Namespace(0x14)
            Get-ChildItem -Path $extractPath -Recurse -Filter '*.ttf' | ForEach-Object {
                if (-not (Test-Path "C:\Windows\Fonts\$($_.Name)")) {
                    $fontShellFolder.CopyHere($_.FullName, 0x10)
                }
            }
        } else {
            gsudo {
                param($dir)
                $fontShellFolder = (New-Object -ComObject Shell.Application).Namespace(0x14)
                Get-ChildItem -Path $dir -Recurse -Filter '*.ttf' | ForEach-Object {
                    if (-not (Test-Path "C:\Windows\Fonts\$($_.Name)")) {
                        $fontShellFolder.CopyHere($_.FullName, 0x10)
                    }
                }
            } -args $extractPath
        }

        Write-Host "Font [$FontDisplayName] installed."
        return $true
    } catch {
        Write-Warning "Failed to install $FontDisplayName. Error: $_"
        return $false
    } finally {
        Remove-Item -Path $extractPath -Recurse -Force -ErrorAction SilentlyContinue
        Remove-Item -Path $zipFilePath -Force -ErrorAction SilentlyContinue
    }
}

function Install-TerminalIconsModule {
    if (Get-Module -ListAvailable -Name Terminal-Icons) {
        Write-Host 'Terminal-Icons module is already installed.'
        return $true
    }

    try {
        Install-Module -Name Terminal-Icons -Repository PSGallery -Scope CurrentUser -Force -SkipPublisherCheck
        Write-Host 'Terminal-Icons module installed.'
        return $true
    } catch {
        Write-Warning "Failed to install Terminal-Icons. Error: $_"
        return $false
    }
}

function Test-ScoopInstalled {
    return (Test-Command scoop)
}

function Install-Scoop {
    if (Test-ScoopInstalled) {
        Write-Host 'Scoop is already installed. Skipping installation.'
        return $true
    }

    try {
        Set-ExecutionPolicy -ExecutionPolicy RemoteSigned -Scope Process -Force
        if (Test-IsAdministrator) {
            Invoke-Expression "& {$(Invoke-RestMethod -Uri https://get.scoop.sh)} -RunAsAdmin"
        } else {
            Invoke-RestMethod -Uri https://get.scoop.sh | Invoke-Expression
        }
        if (-not (Test-ScoopInstalled)) {
            Write-Warning 'Scoop install did not finish cleanly. Please re-run this script.'
            return $false
        }
        Write-Host 'Scoop installed successfully.'
        return $true
    } catch {
        Write-Warning "Failed to install Scoop. Error: $_"
        return $false
    }
}

function Install-ScoopPackage {
    param(
        [Parameter(Mandatory)][string]$Name
    )

    if (-not (Test-ScoopInstalled)) {
        Write-Warning "Scoop is not installed. Skipping $Name."
        return $false
    }

    try {
        if (scoop list $Name 2>$null | Select-String -Quiet $Name) {
            Write-Host "$Name is already installed. Skipping."
            return $true
        }
        scoop install $Name
        if ($LASTEXITCODE -ne 0) {
            Write-Warning "Scoop failed to install $Name. Exit code: $LASTEXITCODE"
            return $false
        }
        return $true
    } catch {
        Write-Warning "Failed to install $Name. Error: $_"
        return $false
    }
}

function Set-TelemetryOptOut {
    try {
        [Environment]::SetEnvironmentVariable('POWERSHELL_TELEMETRY_OPTOUT', '1', [EnvironmentVariableTarget]::User)
    } catch {
        Write-Warning "Unable to set user-level PowerShell telemetry opt-out. Error: $_"
    }

    if ([Environment]::GetEnvironmentVariable('POWERSHELL_TELEMETRY_OPTOUT', [EnvironmentVariableTarget]::Machine) -eq '1') {
        return
    }

    if (Test-IsAdministrator) {
        try {
            [Environment]::SetEnvironmentVariable('POWERSHELL_TELEMETRY_OPTOUT', '1', [EnvironmentVariableTarget]::Machine)
        } catch {
            Write-Warning "Unable to set machine-level PowerShell telemetry opt-out. Error: $_"
        }
    } elseif (Test-Command gsudo) {
        try {
            gsudo { [Environment]::SetEnvironmentVariable('POWERSHELL_TELEMETRY_OPTOUT', '1', [EnvironmentVariableTarget]::Machine) } | Out-Null
        } catch {
            Write-Warning "Unable to elevate with gsudo for machine-level telemetry opt-out. User-level opt-out is active."
        }
    } else {
        Write-Warning 'Not running as Administrator and gsudo is unavailable; machine-level telemetry opt-out skipped (user-level opt-out is active).'
    }
}

function Install-DeveloperRuntimes {
    Update-SessionPath

    if (Test-Command uv) {
        Write-Host 'Checking for Astral uv updates...'
        uv self update 2>$null
    } else {
        Write-Host 'Installing Astral uv...'
        try {
            Invoke-RestMethod https://astral.sh/uv/install.ps1 | Invoke-Expression
            Update-SessionPath
        } catch {
            Write-Warning "Failed to install Astral uv: $($_.Exception.Message)"
        }
    }

    if (Test-Command bun) {
        Write-Host 'Checking for Bun updates...'
        bun upgrade 2>$null
    } else {
        Write-Host 'Installing Bun...'
        try {
            Invoke-RestMethod https://bun.sh/install.ps1 | Invoke-Expression
            Update-SessionPath
        } catch {
            Write-Warning "Failed to install Bun: $($_.Exception.Message)"
        }
    }

    if (Test-Command rustup) {
        Write-Host 'Checking for Rust updates...'
        rustup update
    } else {
        Write-Host 'Installing Rustup...'
        Install-WinGetPackage -Id 'Rustlang.Rustup' -Name 'Rustup' | Out-Null
        Update-SessionPath
        if (Test-Command rustup) {
            rustup default stable
        }
    }

    Update-SessionPath
}

function Install-CliAgents {
    param([bool]$ForceInstall = $false)

    Update-SessionPath

    if (Test-Command claude) {
        Write-Host 'Claude Code is already installed.'
    } else {
        Write-Host 'Installing Claude Code...'
        try {
            Invoke-RestMethod https://claude.ai/install.ps1 | Invoke-Expression
            Update-SessionPath
        } catch {
            Write-Warning "Failed to install Claude Code: $($_.Exception.Message)"
        }
    }

    if (Test-Command opencode) {
        Write-Host 'OpenCode is already installed.'
    } elseif (Test-Command bun) {
        Write-Host 'Installing OpenCode via Bun...'
        bun add -g opencode-ai
    } elseif (Test-Command npm) {
        Write-Host 'Installing OpenCode via npm...'
        npm i -g opencode-ai
    } else {
        Write-Warning 'Neither bun nor npm found; skipping OpenCode installation.'
    }

    if (Test-Command copilot) {
        Write-Host 'GitHub Copilot CLI is already installed.'
    } else {
        Write-Host 'Installing GitHub Copilot CLI...'
        Install-WinGetPackage -Id 'GitHub.Copilot' -Name 'GitHub Copilot CLI' | Out-Null
    }

    if (Test-Command bun) {
        if (-not (Test-Command pi)) {
            Write-Host 'Installing Pi coding agent via Bun...'
            bun add -g @earendil-works/pi-coding-agent
        } else {
            Write-Host 'Updating Pi coding agent via Bun...'
            bun update -g @earendil-works/pi-coding-agent
        }
    } elseif (Test-Command npm) {
        if (-not (Test-Command pi)) {
            Write-Host 'Installing Pi coding agent via npm...'
            npm i -g --ignore-scripts @earendil-works/pi-coding-agent
        } else {
            Write-Host 'Updating Pi coding agent via npm...'
            npm update -g @earendil-works/pi-coding-agent
        }
    } else {
        Write-Warning 'Neither bun nor npm found. Skipping Pi coding agent.'
    }

    $grokBin = $null
    if (Test-Command grok) {
        $grokBin = (Get-Command grok -ErrorAction SilentlyContinue).Source
    } elseif (Test-Path (Join-Path $HOME '.grok\bin\grok.exe')) {
        $grokBin = Join-Path $HOME '.grok\bin\grok.exe'
    } elseif (Test-Path (Join-Path $HOME '.local\bin\grok.exe')) {
        $grokBin = Join-Path $HOME '.local\bin\grok.exe'
    }

    if ($grokBin) {
        Write-Host 'Grok is already installed.'
        try { & $grokBin update 2>$null } catch {}
    } else {
        Write-Host 'Installing Grok...'
        try {
            Invoke-RestMethod https://x.ai/cli/install.ps1 | Invoke-Expression
            Update-SessionPath
        } catch {
            Write-Warning "Failed to install Grok: $($_.Exception.Message)"
        }
    }

    # maga's own installer fetches the prebuilt release; if already installed it runs `maga --update`.
    Write-Host 'Installing/updating maga...'
    try {
        $magaInstaller = [scriptblock]::Create((Invoke-RestMethod 'https://raw.githubusercontent.com/akrista/maga/master/install.ps1'))
        if ($ForceInstall) { & $magaInstaller --force } else { & $magaInstaller }
        Update-SessionPath
    } catch {
        Write-Warning "Failed to install maga: $($_.Exception.Message)"
    }
}

if (-not (Test-InternetConnection)) {
    return
}

# Run from a checkout, the profile is symlinked to it. Without symlink rights that would silently
# become a copy that drifts from the repository, so stop before installing anything.
$runningFromCheckout = $PSScriptRoot -and (Test-Path -LiteralPath (Join-Path $PSScriptRoot 'Microsoft.PowerShell_profile.ps1') -PathType Leaf)
if ($runningFromCheckout -and -not $AllowCopy -and -not (Test-SymlinkSupport)) {
    Write-Error @'
Symlinks cannot be created on this machine, and this setup links your profile to its repository checkout.
Enable Developer Mode (Settings > System > For developers) or run PowerShell as Administrator, then run it again.
To continue anyway and accept a copy of the profile, pass --allow-copy. The one-line install from GitHub needs no symlinks.
'@ -ErrorAction Continue
    return
}

Update-SessionPath

$profilePath = $PROFILE.CurrentUserCurrentHost
Install-Profile -SourceUri $profileSourceUri -ProfilePath $profilePath
Install-CustomProfile -ProfilePath $profilePath
if (-not (Test-Command oh-my-posh)) {
    Install-WinGetPackage -Id 'JanDeDobbeleer.OhMyPosh' -Name 'Oh My Posh' | Out-Null
}
Install-OhMyPoshTheme | Out-Null
Install-TerminalIconsModule | Out-Null

if (Install-Scoop) {
    Update-SessionPath
    scoop bucket add extras 2>$null | Out-Null
    Install-ScoopPackage -Name 'zoxide' | Out-Null
    Install-ScoopPackage -Name 'bat' | Out-Null
    Install-ScoopPackage -Name 'gsudo' | Out-Null
    Install-ScoopPackage -Name 'ripgrep' | Out-Null
    Install-ScoopPackage -Name 'fd' | Out-Null
    Install-ScoopPackage -Name 'gitui' | Out-Null
} else {
    Write-Warning 'Scoop install failed. Skipping Scoop-based tools (zoxide, bat, gsudo, ripgrep, fd, gitui).'
}

Install-DeveloperRuntimes
Install-CliAgents -ForceInstall $Force

Set-TelemetryOptOut
Install-NerdFont | Out-Null

Write-Host 'Setup completed. Restart PowerShell to load the profile.'

# Standalone run: pwsh-pf works on its own. The author's dotfiles (.akrista: symlinked configs,
# guidelines, agent skills) are a separate, optional step and are never applied from here.
if (-not (Test-Path -LiteralPath (Join-Path $HOME '.akrista\.git'))) {
    Write-Host 'Note: the .akrista dotfiles were not applied. This is optional; to apply them run:'
    Write-Host '  irm https://raw.githubusercontent.com/akrista/.akrista/master/install.ps1 | iex'
}
