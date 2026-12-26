# Puts the pieces from settings.ps1 and shells.ps1 together.

# Where everything lives for the current user. Tests pass their own places instead.
function Get-Places {
    $settings = @(
        "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"
        "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminalPreview_8wekyb3d8bbwe\LocalState\settings.json"
        "$env:LOCALAPPDATA\Microsoft\Windows Terminal\settings.json"
    ) | Where-Object { Test-Path -LiteralPath $_ }

    $documents = [Environment]::GetFolderPath('MyDocuments')
    $profiles = @("$documents\WindowsPowerShell\Microsoft.PowerShell_profile.ps1")
    $pwshProfile = "$documents\PowerShell\Microsoft.PowerShell_profile.ps1"
    if ((Get-Command pwsh.exe -ErrorAction SilentlyContinue) -or (Test-Path -LiteralPath $pwshProfile)) {
        $profiles += $pwshProfile
    }

    @{
        SettingsPaths = @($settings)
        ProfilePaths  = $profiles
        PromptKey     = 'HKCU:\Environment'
        StatePath     = "$env:LOCALAPPDATA\CopyLO\state.json"
    }
}

function Assert-TerminalVersion {
    $packages = @(Get-AppxPackage Microsoft.WindowsTerminal; Get-AppxPackage Microsoft.WindowsTerminalPreview)
    if ($packages -and -not ($packages | Where-Object { [version]$_.Version -ge [version]'1.21' })) {
        throw 'This needs Windows Terminal 1.21 or newer. Please update it from the Microsoft Store.'
    }
}

# True if the policy that applies to new windows would stop a local profile from loading.
function Test-PolicyBlocksProfile($List) {
    foreach ($scope in 'MachinePolicy', 'UserPolicy', 'CurrentUser', 'LocalMachine') {
        $policy = "$(($List | Where-Object { "$($_.Scope)" -eq $scope }).ExecutionPolicy)"
        if ($policy -and $policy -ne 'Undefined') { return $policy -in 'Restricted', 'AllSigned' }
    }
    $true
}

# Tells running programs that environment variables changed. Removing a variable
# that doesn't exist changes nothing but still sends the message.
function Update-Environment {
    [Environment]::SetEnvironmentVariable('CopyLO_Refresh', $null, 'User')
}

# The state file remembers what was there before, so uninstall can put it back.
function Read-State([string]$Path) {
    $state = @{ PromptWasMissing = $null; AutoMark = @{} }
    if (Test-Path -LiteralPath $Path) {
        $saved = Get-Content -LiteralPath $Path -Raw -Encoding UTF8 | ConvertFrom-Json
        $state.PromptWasMissing = $saved.PromptWasMissing
        foreach ($item in $saved.AutoMark.PSObject.Properties) { $state.AutoMark[$item.Name] = $item.Value }
    }
    $state
}

function Save-State([string]$Path, $State) {
    New-Item -ItemType Directory -Force (Split-Path $Path) | Out-Null
    $State | ConvertTo-Json | Set-Content -LiteralPath $Path -Encoding UTF8
}

function Install-CopyLO([string[]]$SettingsPaths, [string[]]$ProfilePaths, [string]$PromptKey, [string]$StatePath) {
    if (-not $SettingsPaths) {
        throw 'Could not find the Windows Terminal settings. Open Windows Terminal once, then try again.'
    }
    $state = Read-State $StatePath

    # Work out every file change first, so a file we can't handle stops us before anything is changed.
    $settings = foreach ($path in $SettingsPaths) {
        $file = Read-TextFile $path
        [pscustomobject]@{ Path = $path; File = $file; Result = Add-TerminalSettings $file.Text }
    }
    $profiles = foreach ($path in $ProfilePaths) {
        $file = if (Test-Path -LiteralPath $path) { Read-TextFile $path }
        else { [pscustomobject]@{ Text = ''; Encoding = [Text.Encoding]::ASCII } }
        [pscustomobject]@{ Path = $path; File = $file; Text = Add-ProfileBlock $file.Text }
    }

    foreach ($item in $settings) {
        foreach ($key in $item.Result.Skipped) {
            Write-Host "Skipped $key because it is already used in $($item.Path)" -ForegroundColor Yellow
        }
        if ($item.Result.Text -ceq $item.File.Text) {
            Write-Host "Already set up: $($item.Path)"
            continue
        }
        $backup = "$($item.Path).copylo-$(Get-Date -Format yyyyMMdd-HHmmssfff).bak"
        Copy-Item -LiteralPath $item.Path $backup
        if ($item.Result.AutoMark) {
            $state.AutoMark[$item.Path] = $item.Result.AutoMark
            Save-State $StatePath $state
        }
        Write-TextFile $item.Path $item.Result.Text $item.File.Encoding
        Write-Host "Updated: $($item.Path)"
        Write-Host "Backup:  $backup"
    }

    foreach ($item in $profiles) {
        if ($item.Text -ceq $item.File.Text) {
            Write-Host "Already set up: $($item.Path)"
            continue
        }
        New-Item -ItemType Directory -Force (Split-Path $item.Path) | Out-Null
        Write-TextFile $item.Path $item.Text $item.File.Encoding
        Write-Host "Updated: $($item.Path)"
    }

    $wasMissing = Add-CmdPrompt $PromptKey
    if ($null -eq $wasMissing) {
        Write-Host 'Already set up: PROMPT variable for cmd'
    } else {
        $state.PromptWasMissing = $wasMissing
        Save-State $StatePath $state
        Write-Host 'Updated: PROMPT variable for cmd'
    }
}

function Uninstall-CopyLO([string[]]$SettingsPaths, [string[]]$ProfilePaths, [string]$PromptKey, [string]$StatePath) {
    $state = Read-State $StatePath

    foreach ($path in $SettingsPaths) {
        $file = Read-TextFile $path
        $text = Remove-TerminalSettings $file.Text $state.AutoMark[$path]
        if ($text -cne $file.Text) {
            Write-TextFile $path $text $file.Encoding
            Write-Host "Cleaned: $path"
        }
    }

    foreach ($path in $ProfilePaths) {
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $file = Read-TextFile $path
        $text = Remove-ProfileBlock $file.Text
        if ($text -ceq $file.Text) { continue }
        if ($text) { Write-TextFile $path $text $file.Encoding } else { Remove-Item -LiteralPath $path }
        Write-Host "Cleaned: $path"
    }

    Remove-CmdPrompt $PromptKey ([bool]$state.PromptWasMissing)
    Write-Host 'Cleaned: PROMPT variable for cmd'

    if (Test-Path -LiteralPath $StatePath) {
        Remove-Item -LiteralPath $StatePath
        $folder = Split-Path $StatePath
        if (-not (Get-ChildItem -LiteralPath $folder -Force)) { Remove-Item -LiteralPath $folder }
    }
}
