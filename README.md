> [!IMPORTANT]
> **Moved.** This repository is archived. The PowerShell profile and setup now live in [akrista/.akrista](https://github.com/akrista/.akrista/tree/master/config/pwsh).

# Pretty PowerShell

A clean PowerShell 7 profile for Windows Terminal with better colors, keybinds, Git shortcuts, file helpers, Terminal-Icons, oh-my-posh, and zoxide.

## Install

Run PowerShell as Administrator inside Windows Terminal:

```powershell
irm "https://github.com/akrista/pwsh-pf/raw/master/setup.ps1" | iex
```

The installer:

- Backs up an existing profile with a timestamped `oldprofile-*.ps1` file.
- Installs this repository's `Microsoft.PowerShell_profile.ps1`.
- Installs Oh My Posh, zoxide, Terminal-Icons, and the CaskaydiaCove Nerd Font.
- Downloads the `lambdageneration.omp.json` theme into your PowerShell profile directory.
- Installs extra CLI tools (bat, gsudo, ripgrep, fd, gitui) via Scoop.

The profile itself does not install packages, download themes, or upgrade PowerShell during shell startup. Missing optional tools are skipped with a warning.

After installing, restart Windows Terminal and set your PowerShell font to `CaskaydiaCove NF`.

## What's Included

- PSReadLine colors, list-view suggestions, and shell-friendly keybinds.
- Optional `Terminal-Icons`, `oh-my-posh`, and `zoxide` startup.
- Git shortcuts: `gs`, `ga`, `gcom`, `gp`, `gpull`, `gcl`, `lazyg`.
- File helpers: `touch`, `mkcd`, `trash`, `ff`, `head`, `sed`, `which`.
- Process/system helpers: `pgrep`, `pkill`, `k9`, `uptime`, `windev`, `winutil`, `winutildev`.
- Navigation/listing helpers: `g`, `docs`, `la`, `ll`.

Run `Show-Help` in PowerShell to see the full command list.

## Theme

By default, the profile uses:

```powershell
$Home\lambdageneration.omp.json
```

Set `POSH_THEME` to use a different oh-my-posh theme path.

## Customize

Do not edit `Microsoft.PowerShell_profile.ps1` directly; it is updated from this repository.

When `setup.ps1` runs from a checkout of this repository, it links your profile to the checkout's `Microsoft.PowerShell_profile.ps1` (a symlink needs Developer Mode or an elevated shell; otherwise it copies the file). Before installing anything it checks that symlinks can be created and stops with instructions if not; `--allow-copy` accepts a copy instead. A linked profile is updated by `git pull` in that checkout, and `uak` does that. A profile installed with the one-line command is a plain copy that refreshes itself from GitHub.

Put personal customizations in your all-hosts profile:

```powershell
Edit-Profile
```

You can also place `custom.ps1` beside `Microsoft.PowerShell_profile.ps1`. It is loaded before this profile reads override variables and functions.

## Supported Overrides

Variables:

```powershell
$EDITOR_Override
$debug_Override
$repo_root_Override
$show_help_Override
$timeFilePath_Override
$updateInterval_Override
```

Functions:

```powershell
Debug-Message_Override
Update-Profile_Override
Update-PowerShell_Override
Clear-Cache_Override
Get-Theme_Override
WinUtilDev_Override
Set-PredictionSource_Override
```

Avoid calling the original function from its override, otherwise the override will recurse.
