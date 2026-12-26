# Installs or removes CopyLO for the current user. Run it through install.cmd or uninstall.cmd.
param([switch]$Uninstall)

$ErrorActionPreference = 'Stop'
. "$PSScriptRoot\settings.ps1"
. "$PSScriptRoot\shells.ps1"
. "$PSScriptRoot\setup.ps1"

try {
    $places = Get-Places
    if ($Uninstall) {
        Uninstall-CopyLO @places
        Update-Environment
        Write-Host "`nDone. Close all Windows Terminal windows and open it again."
        return
    }

    Assert-TerminalVersion
    Install-CopyLO @places
    Update-Environment

    if (Test-PolicyBlocksProfile (Get-ExecutionPolicy -List)) {
        Write-Host "`nWindows PowerShell is set to block all scripts, including your profile."
        Write-Host 'The shortcut needs the profile to load. RemoteSigned allows scripts made on this PC'
        Write-Host 'and still blocks unsigned downloaded ones. It would apply to your account only.'
        if ((Read-Host 'Change the execution policy to RemoteSigned? (y/n)') -match '^\s*y') {
            # Warns that this process has its own policy; the change is still saved.
            try { Set-ExecutionPolicy RemoteSigned -Scope CurrentUser -Force }
            catch [Security.SecurityException] { }
            if (Test-PolicyBlocksProfile (Get-ExecutionPolicy -List)) {
                Write-Host 'A policy set by your organization still blocks it, so only cmd will work.'
            } else {
                Write-Host 'Changed. To undo it later: Set-ExecutionPolicy Undefined -Scope CurrentUser'
            }
        } else {
            Write-Host 'Left as it was. The shortcut will work in cmd, but not in Windows PowerShell.'
        }
    }
    Write-Host "`nDone. Close all Windows Terminal windows and open it again."
    Write-Host 'Then run a command and press F9 or Alt+Z to copy its output.'
} catch {
    Write-Host "`nStopped: $($_.Exception.Message)" -ForegroundColor Red
    exit 1
}
