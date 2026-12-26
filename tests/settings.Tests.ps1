BeforeAll {
    . "$PSScriptRoot\..\src\settings.ps1"

    # Strips comments the simple way: these samples have no quotes in comments.
    function ConvertFrom-Sample([string]$Text) {
        ($Text -replace '(?m)(^|\s)//[^"]*?$', '') -replace ',(\s*[}\]])', '$1' | ConvertFrom-Json
    }

    $sample = @'
{
    // my settings
    "$schema": "https://aka.ms/terminal-profiles-schema",
    "actions":
    [
        { "command": "paste", "id": "User.paste" } // keep me
    ],
    "keybindings":
    [
        { "id": "User.paste", "keys": "ctrl+v" }
    ],
    "profiles":
    {
        "defaults": {
            "font": { "face": "Cascadia // Mono" }
        },
        "list": []
    }
}
'@
}

Describe 'Add-TerminalSettings' {
    It 'adds the action, both keys and autoMarkPrompts' {
        $json = ConvertFrom-Sample (Add-TerminalSettings $sample).Text
        $action = $json.actions | Where-Object id -eq 'User.copyLastOutput'
        $action.command.action | Should -Be 'multipleActions'
        $action.command.actions[0].action | Should -Be 'selectOutput'
        $action.command.actions[0].direction | Should -Be 'prev'
        $action.command.actions[1].action | Should -Be 'copy'
        ($json.keybindings | Where-Object id -eq 'User.copyLastOutput').keys | Should -Be 'f9', 'alt+z'
        $json.profiles.defaults.autoMarkPrompts | Should -BeTrue
    }

    It 'keeps comments and existing entries' {
        $text = (Add-TerminalSettings $sample).Text
        $text | Should -Match '// my settings'
        $text | Should -Match '"User.paste" }, // keep me'
        $text | Should -Match 'Cascadia // Mono'
    }

    It 'changes nothing the second time' {
        $once = Add-TerminalSettings $sample
        $twice = Add-TerminalSettings $once.Text
        $twice.Text | Should -BeExactly $once.Text
        $twice.AutoMark | Should -BeNullOrEmpty
    }

    It 'skips a key in use, wherever and however it is written' -ForEach @(
        @{ Section = 'keybindings'; Entry = '{ "id": "User.paste", "keys": "F9" }'; Key = 'f9' }
        @{ Section = 'keybindings'; Entry = '{ "id": "User.paste", "keys": ["ctrl+k", "Alt+Z"] }'; Key = 'alt+z' }
        @{ Section = 'keybindings'; Entry = '{ "id": null, "keys": "f9" }'; Key = 'f9' }
        @{ Section = 'actions'; Entry = '{ "command": "find", "keys": "alt+z" }'; Key = 'alt+z' }
    ) {
        $result = Add-TerminalSettings "{ `"$Section`": [ $Entry ] }"
        $result.Skipped | Should -Be $Key
        $keys = (ConvertFrom-Sample $result.Text).keybindings | Where-Object id -eq 'User.copyLastOutput'
        @($keys).Count | Should -Be 1
        $keys.keys | Should -Not -Be $Key
    }

    It 'works on <Name>' -ForEach @(
        @{ Name = 'an empty object'; Text = '{}' }
        @{ Name = 'one line'; Text = '{"actions":[],"profiles":{"list":[]}}' }
        @{ Name = 'trailing commas'; Text = "{`n  `"actions`": [ { `"command`": `"find`" }, ],`n}" }
        @{ Name = 'a comment in an empty list'; Text = "{ `"actions`": [ // none yet`n ] }" }
        @{ Name = 'a block comment'; Text = "{ /* a, `"b`" { */ `"actions`": [] }" }
    ) {
        $result = (Add-TerminalSettings $Text).Text
        $root = ConvertFrom-JsonText $result
        @((Get-JsonMember $root 'keybindings').Children).Count | Should -Be 2
        (Add-TerminalSettings $result).Text | Should -BeExactly $result
    }

    It 'refuses broken or unknown files' -ForEach @(
        @{ Text = '{ "actions": [ }' }, @{ Text = '{ "a": 1 "b": 2 }' }, @{ Text = '{ "a": 1' }
        @{ Text = '{ "profiles": [] }' }, @{ Text = '' }
    ) {
        { Add-TerminalSettings $Text } | Should -Throw
    }
}

Describe 'Remove-TerminalSettings' {
    It 'restores the original text exactly' {
        $added = Add-TerminalSettings $sample
        Remove-TerminalSettings $added.Text $added.AutoMark | Should -BeExactly $sample
    }

    It 'puts back autoMarkPrompts false' {
        $text = '{ "actions": [], "keybindings": [], "profiles": { "defaults": { "autoMarkPrompts": false } } }'
        $added = Add-TerminalSettings $text
        $added.AutoMark | Should -Be 'false'
        $json = ConvertFrom-Sample (Remove-TerminalSettings $added.Text $added.AutoMark)
        $json.profiles.defaults.autoMarkPrompts | Should -BeFalse
    }

    It 'leaves autoMarkPrompts alone if it was already on' {
        $text = '{ "profiles": { "defaults": { "autoMarkPrompts": true } } }'
        $added = Add-TerminalSettings $text
        (ConvertFrom-Sample (Remove-TerminalSettings $added.Text $added.AutoMark)).profiles.defaults.autoMarkPrompts |
            Should -BeTrue
    }

    It 'removes a shortcut whose key was changed, and keeps later edits' {
        $text = (Add-TerminalSettings $sample).Text -replace '"f9"', '"ctrl+f9"'
        $text = $text -replace '"list": \[\]', '"list": [ { "name": "New" } ]'
        $result = Remove-TerminalSettings $text 'missing'
        $result | Should -Not -Match 'copyLastOutput'
        (ConvertFrom-Sample $result).profiles.list[0].name | Should -Be 'New'
    }
}

Describe 'Reading and writing files' {
    It 'keeps every byte of <Name>' -ForEach @(
        @{ Name = 'UTF-8 without a BOM'; Encoding = (New-Object Text.UTF8Encoding $false) }
        @{ Name = 'UTF-8 with a BOM'; Encoding = (New-Object Text.UTF8Encoding $true) }
        @{ Name = 'UTF-16'; Encoding = [Text.Encoding]::Unicode }
    ) {
        $path = Join-Path $TestDrive 'file.txt'
        [IO.File]::WriteAllText($path, "caf$([char]0xE9) $([char]0x65E5)`r`n", $Encoding)
        $before = [IO.File]::ReadAllBytes($path)
        $file = Read-TextFile $path
        Write-TextFile $path $file.Text $file.Encoding
        [IO.File]::ReadAllBytes($path) | Should -Be $before
    }
}
