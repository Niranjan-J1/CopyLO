BeforeAll {
    . "$PSScriptRoot\..\src\settings.ps1"
    . "$PSScriptRoot\..\src\shells.ps1"
    . "$PSScriptRoot\..\src\setup.ps1"
}

Describe 'Install-CopyLO and Uninstall-CopyLO' {
    BeforeEach {
        $folder = Join-Path $TestDrive ([guid]::NewGuid())
        New-Item -ItemType Directory $folder | Out-Null
        $key = "HKCU:\Software\CopyLO-Tests-$([guid]::NewGuid())"
        New-Item $key | Out-Null
        $settings = "$folder\settings.json"
        $userProfile = "$folder\ps5\profile.ps1"
        $newProfile = "$folder\ps7\profile.ps1"
        New-Item -ItemType Directory "$folder\ps5" | Out-Null
        $settingsText = "{`r`n    // caf$([char]0xE9)`r`n    `"actions`": [],`r`n    `"keybindings`": [],`r`n    `"profiles`": {`r`n        `"defaults`": {},`r`n        `"list`": []`r`n    }`r`n}`r`n"
        [IO.File]::WriteAllText($settings, $settingsText)
        [IO.File]::WriteAllText($userProfile, "# caf$([char]0xE9)`r`n")
        $places = @{
            SettingsPaths = @($settings)
            ProfilePaths  = @($userProfile, $newProfile)
            PromptKey     = $key
            StatePath     = "$folder\state\state.json"
        }
    }
    AfterEach { Remove-Item -LiteralPath $key }

    It 'backs up the settings and sets everything up' {
        Install-CopyLO @places 6>$null
        $backup = @(Get-ChildItem $folder -Filter '*.bak')
        $backup.Count | Should -Be 1
        [IO.File]::ReadAllText($backup[0].FullName) | Should -BeExactly $settingsText
        [IO.File]::ReadAllText($settings) | Should -Match 'copyLastOutput'
        [IO.File]::ReadAllText($settings) | Should -Match "caf$([char]0xE9)"
        [IO.File]::ReadAllText($userProfile) | Should -Match "caf$([char]0xE9)"
        [IO.File]::ReadAllText($newProfile) | Should -Match 'CopyLO'
        (Get-UserPrompt $key).Value | Should -Match '133;A'
    }

    It 'changes nothing on a second run' {
        Install-CopyLO @places 6>$null
        $before = Get-ChildItem $folder -Recurse -File | Get-FileHash
        Install-CopyLO @places 6>$null
        $after = Get-ChildItem $folder -Recurse -File | Get-FileHash
        "$($after.Path)" | Should -Be "$($before.Path)"
        "$($after.Hash)" | Should -Be "$($before.Hash)"
    }

    It 'uninstalls cleanly, also after two installs' {
        Install-CopyLO @places 6>$null
        Install-CopyLO @places 6>$null
        Uninstall-CopyLO @places 6>$null
        ([IO.File]::ReadAllText($settings) -replace '\s') | Should -BeExactly ($settingsText -replace '\s')
        [IO.File]::ReadAllText($userProfile) | Should -BeExactly "# caf$([char]0xE9)`r`n"
        Test-Path $newProfile | Should -BeFalse
        Get-UserPrompt $key | Should -BeNullOrEmpty
        Test-Path "$folder\state" | Should -BeFalse
    }

    It 'can uninstall when nothing is installed' {
        Uninstall-CopyLO @places 6>$null
        [IO.File]::ReadAllText($settings) | Should -BeExactly $settingsText
    }

    It 'changes nothing if a file cannot be handled' {
        [IO.File]::WriteAllText($userProfile, '# >>> CopyLO >>>')
        { Install-CopyLO @places 6>$null } | Should -Throw
        [IO.File]::ReadAllText($settings) | Should -BeExactly $settingsText
        Get-UserPrompt $key | Should -BeNullOrEmpty
    }

    It 'says so when there are no Terminal settings' {
        $places.SettingsPaths = @()
        { Install-CopyLO @places } | Should -Throw '*Open Windows Terminal once*'
    }
}

Describe 'Test-PolicyBlocksProfile' {
    It 'gives <Blocked> for <User> / <Machine>' -ForEach @(
        @{ User = 'Undefined'; Machine = 'Undefined'; Blocked = $true }
        @{ User = 'Undefined'; Machine = 'Restricted'; Blocked = $true }
        @{ User = 'Undefined'; Machine = 'RemoteSigned'; Blocked = $false }
        @{ User = 'RemoteSigned'; Machine = 'Restricted'; Blocked = $false }
        @{ User = 'AllSigned'; Machine = 'Bypass'; Blocked = $true }
    ) {
        $list = @(
            [pscustomobject]@{ Scope = 'Process'; ExecutionPolicy = 'Bypass' }
            [pscustomobject]@{ Scope = 'CurrentUser'; ExecutionPolicy = $User }
            [pscustomobject]@{ Scope = 'LocalMachine'; ExecutionPolicy = $Machine }
        )
        Test-PolicyBlocksProfile $list | Should -Be $Blocked
    }
}
