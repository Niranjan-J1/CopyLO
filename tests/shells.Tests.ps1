BeforeAll {
    . "$PSScriptRoot\..\src\settings.ps1"
    . "$PSScriptRoot\..\src\shells.ps1"
    $esc = [char]27
    $before = "$esc]133;D$esc\$esc]133;A$esc\"
    $after = "$esc]133;B$esc\"

    # Runs a profile in a new shell, then the given code, and returns what it printed.
    function Invoke-WithProfile([string]$UserProfile, [string]$Code) {
        $path = Join-Path $TestDrive 'run.ps1'
        [IO.File]::WriteAllText($path, (Add-ProfileBlock $UserProfile) + $Code)
        $env:TERM_PROGRAM = $null
        (& $shell -NoProfile -ExecutionPolicy Bypass -File $path) -join "`n"
    }
}

Describe 'The profile block in <_>' -ForEach @(
    'powershell.exe'
    if (Get-Command pwsh.exe -ErrorAction SilentlyContinue) { 'pwsh.exe' }
) {
    BeforeAll { $shell = $_ }

    It 'wraps the existing prompt with the marks' {
        Invoke-WithProfile 'function prompt { "mine> " }' 'prompt' | Should -BeExactly "${before}mine> $after"
    }

    It 'puts the marks around a prompt that uses Write-Host' {
        $out = Invoke-WithProfile 'function prompt { Write-Host "mine" -NoNewline; " " }' 'prompt'
        $out | Should -BeExactly "${before}mine $after"
    }

    It 'keeps $? and $LASTEXITCODE for the wrapped prompt' {
        $userProfile = 'function prompt { "$? $LASTEXITCODE" }'
        $code = 'cmd /c exit 7; prompt; cmd /c exit 0; prompt; Get-Item C:\no-such-file -ErrorAction SilentlyContinue; prompt'
        $out = Invoke-WithProfile $userProfile $code
        $out | Should -BeExactly (@('False 7', 'True 0', 'False 0' | ForEach-Object { "$before$_$after" }) -join "`n")
    }

    It 'adds nothing to $Error and does not let the prompt change $LASTEXITCODE' {
        $out = Invoke-WithProfile 'function prompt { cmd /c exit 3; "x" }' `
            'cmd /c exit 7; $null = prompt 6>$null; "$LASTEXITCODE $($Error.Count)"'
        $out | Should -BeExactly '7 0'
    }

    It 'wraps only once if the profile is loaded again' {
        $out = Invoke-WithProfile 'if (-not $again) { function prompt { "x" } }' `
            '; if (-not $again) { $again = $true; . $PSCommandPath; } else { prompt }'
        $out | Should -BeExactly "${before}x$after"
    }
}

Describe 'Add-ProfileBlock and Remove-ProfileBlock' {
    It 'adds the block once and removes it cleanly' -ForEach @(
        @{ Text = '' }, @{ Text = "Set-Alias g git`r`n" }, @{ Text = "Set-Alias g git`n" }
    ) {
        $added = Add-ProfileBlock $Text
        Add-ProfileBlock $added | Should -BeExactly $added
        Remove-ProfileBlock $added | Should -BeExactly $Text
    }

    It 'keeps text added after the block' {
        Remove-ProfileBlock ((Add-ProfileBlock "a`r`n") + "b`r`n") | Should -BeExactly "a`r`nb`r`n"
    }

    It 'refuses a block without an end' {
        { Add-ProfileBlock '# >>> CopyLO >>>' } | Should -Throw
    }
}

Describe 'The cmd PROMPT' {
    BeforeEach {
        $key = "HKCU:\Software\CopyLO-Tests-$([guid]::NewGuid())"
        New-Item $key | Out-Null
    }
    AfterEach { Remove-Item -LiteralPath $key }

    It 'wraps the default when PROMPT is not set, and removes it again' {
        Add-CmdPrompt $key | Should -BeTrue
        (Get-UserPrompt $key).Value | Should -BeExactly '$e]133;D$e\$e]133;A$e\$P$G$e]133;B$e\'
        Remove-CmdPrompt $key $true
        Get-UserPrompt $key | Should -BeNullOrEmpty
    }

    It 'wraps and restores a custom PROMPT, keeping its type' {
        Set-ItemProperty $key PROMPT '%USERNAME% $T$G' -Type ExpandString
        Add-CmdPrompt $key | Should -BeFalse
        (Get-UserPrompt $key).Value | Should -BeExactly '$e]133;D$e\$e]133;A$e\%USERNAME% $T$G$e]133;B$e\'
        Remove-CmdPrompt $key $false
        (Get-UserPrompt $key).Value | Should -BeExactly '%USERNAME% $T$G'
        (Get-UserPrompt $key).Kind | Should -Be 'ExpandString'
    }

    It 'does nothing the second time' {
        Add-CmdPrompt $key | Out-Null
        $once = (Get-UserPrompt $key).Value
        Add-CmdPrompt $key | Should -Be $null
        (Get-UserPrompt $key).Value | Should -BeExactly $once
    }

    It 'makes cmd print the marks' {
        Add-CmdPrompt $key | Out-Null
        $old = $env:PROMPT
        try {
            $env:PROMPT = (Get-UserPrompt $key).Value
            $out = ('exit' | cmd.exe /q /d /k 'echo on') -join "`n"
        } finally { $env:PROMPT = $old }
        $out | Should -Match ([regex]::Escape($before) + '.+>' + [regex]::Escape($after))
    }
}
