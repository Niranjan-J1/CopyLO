# Makes PowerShell and cmd mark where each command's output starts and ends (OSC 133).
# Uses Read-TextFile, Write-TextFile and Get-NewLine from settings.ps1.

# --- PowerShell profile ---

$BlockStart = '# >>> CopyLO >>>'
$BlockEnd = '# <<< CopyLO <<<'
$BlockBody = @'
# Marks where output starts and ends, so Windows Terminal can copy the last output.
# Wraps the prompt defined above. Added by CopyLO; uninstall.cmd removes it.
if ($Host.Name -eq 'ConsoleHost' -and $env:TERM_PROGRAM -ne 'vscode' -and -not $global:CopyLOPrompt) {
    $global:CopyLOPrompt = $function:prompt
    function global:prompt {
        $ok = $?
        $exitCode = $global:LASTEXITCODE
        $esc = [char]27
        Write-Host "$esc]133;D$esc\$esc]133;A$esc\" -NoNewline
        # Let the original prompt see the $? of the last command.
        if ($ok) { $null = 0 } else { Write-Error 'x' -ErrorAction Ignore }
        $text = -join (& $global:CopyLOPrompt)
        $global:LASTEXITCODE = $exitCode
        if (-not $text) { $text = 'PS>' }
        "$text$esc]133;B$esc\"
    }
}
'@

function Remove-ProfileBlock([string]$Text) {
    $start = $Text.IndexOf($BlockStart)
    if ($start -lt 0) { return $Text }
    $end = $Text.IndexOf($BlockEnd, $start)
    if ($end -lt 0) { throw "The profile has '$BlockStart' but not '$BlockEnd'. Please fix it by hand." }
    $end += $BlockEnd.Length
    $end += [regex]::Match($Text.Substring($end), '^\r?\n').Length
    $Text.Remove($start, $end - $start)
}

function Add-ProfileBlock([string]$Text) {
    $newLine = Get-NewLine $Text
    $Text = Remove-ProfileBlock $Text
    if ($Text -and -not $Text.EndsWith("`n")) { $Text += $newLine }
    $body = $BlockBody -replace '\r?\n', $newLine
    "$Text$BlockStart$newLine$body$newLine$BlockEnd$newLine"
}

# --- cmd PROMPT variable (per user, in the registry) ---

$PromptPrefix = '$e]133;D$e\$e]133;A$e\'
$PromptSuffix = '$e]133;B$e\'

function Get-UserPrompt([string]$KeyPath) {
    $key = Get-Item -LiteralPath $KeyPath
    if ($key.GetValueNames() -contains 'PROMPT') {
        [pscustomobject]@{
            Value = $key.GetValue('PROMPT', '', 'DoNotExpandEnvironmentNames')
            Kind  = $key.GetValueKind('PROMPT')
        }
    }
}

# Returns $true if there was no PROMPT before, $false if there was,
# or $null if it was already wrapped.
function Add-CmdPrompt([string]$KeyPath, [string]$Default = '$P$G') {
    $current = Get-UserPrompt $KeyPath
    if ($current -and $current.Value.Contains($PromptPrefix)) { return $null }
    $value = if ($current) { $current.Value } else { $Default }
    $kind = if ($current) { $current.Kind } else { 'String' }
    Set-ItemProperty -LiteralPath $KeyPath -Name PROMPT -Value "$PromptPrefix$value$PromptSuffix" -Type $kind
    -not $current
}

function Remove-CmdPrompt([string]$KeyPath, [bool]$WasMissing) {
    $current = Get-UserPrompt $KeyPath
    if (-not $current -or -not $current.Value.Contains($PromptPrefix)) { return }
    if ($WasMissing) {
        Remove-ItemProperty -LiteralPath $KeyPath -Name PROMPT
    } else {
        $value = $current.Value.Replace($PromptPrefix, '').Replace($PromptSuffix, '')
        Set-ItemProperty -LiteralPath $KeyPath -Name PROMPT -Value $value -Type $current.Kind
    }
}
