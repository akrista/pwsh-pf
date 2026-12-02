# User additions live here; the managed profile dot-sources this file and repo updates never touch it.
# Kept in the repo so every Windows machine gets the same setup. Guarded per-machine: only defines
# commands whose binary exists on that PC.

if (Test-Path (Join-Path $HOME '.laravel\bin\laravel.exe')) {
    # New Laravel CLI as `laravel-cli`; leaves Herd's `laravel` installer untouched.
    Set-Alias -Name laravel-cli -Value (Join-Path $HOME '.laravel\bin\laravel.exe') -Force
}
