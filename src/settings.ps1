# Edits Windows Terminal's settings.json as text, so comments and formatting survive.

$ActionId = 'User.copyLastOutput'
$ShortcutKeys = 'f9', 'alt+z'

# Files without a byte order mark are read as Latin-1. That maps every byte to one
# character and back, so text we don't touch is written back byte for byte.
function Read-TextFile([string]$Path) {
    $bytes = [IO.File]::ReadAllBytes($Path)
    $encoding = [Text.Encoding]::GetEncoding(28591)
    if ($bytes.Length -ge 3 -and $bytes[0] -eq 0xEF -and $bytes[1] -eq 0xBB -and $bytes[2] -eq 0xBF) {
        $encoding = New-Object Text.UTF8Encoding $true
    } elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
        $encoding = [Text.Encoding]::Unicode
    } elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF) {
        $encoding = [Text.Encoding]::BigEndianUnicode
    }
    $skip = $encoding.GetPreamble().Length
    [pscustomobject]@{
        Text     = $encoding.GetString($bytes, $skip, $bytes.Length - $skip)
        Encoding = $encoding
    }
}

function Write-TextFile([string]$Path, [string]$Text, [Text.Encoding]$Encoding) {
    [IO.File]::WriteAllText($Path, $Text, $Encoding)
}

function Get-NewLine([string]$Text) {
    if ($Text.Contains("`n") -and -not $Text.Contains("`r`n")) { "`n" } else { "`r`n" }
}

# --- A small JSON reader that allows comments and remembers where each value is ---

function ConvertFrom-JsonText([string]$Text) {
    $pattern = '\G(?:(?<skip>[ \t\r\n]+|//[^\r\n]*|/\*[\s\S]*?\*/)|(?<token>"(?:[^"\\]|\\[\s\S])*"|[{}\[\]:,]|[^ \t\r\n{}\[\]:,"/]+))'
    $regex = New-Object Text.RegularExpressions.Regex $pattern
    $tokens = New-Object Collections.ArrayList
    $position = 0
    while ($position -lt $Text.Length) {
        $match = $regex.Match($Text, $position)
        if (-not $match.Success) { throw "settings.json is not valid JSON near character $position." }
        if ($match.Groups['token'].Success) { [void]$tokens.Add($match) }
        $position += $match.Length
    }
    $reader = @{ Tokens = $tokens; Next = 0 }
    $root = Read-JsonValue $reader
    if ($reader.Next -ne $tokens.Count) { throw 'settings.json has extra text after the end.' }
    $root
}

function Read-JsonToken($Reader, [string]$Expected) {
    if ($Reader.Next -ge $Reader.Tokens.Count) { throw 'settings.json ends too early.' }
    $token = $Reader.Tokens[$Reader.Next]
    if ($Expected -and $token.Value -ne $Expected) {
        throw "settings.json is not valid JSON near character $($token.Index): expected '$Expected'."
    }
    $Reader.Next++
    $token
}

function Read-JsonValue($Reader) {
    $token = Read-JsonToken $Reader
    $node = [pscustomobject]@{
        Kind = 'value'; Start = $token.Index; End = $token.Index + $token.Length
        Value = $null; Children = @(); Name = $null; Comma = -1; EntryStart = $token.Index
    }
    $close = @{ '{' = '}'; '[' = ']' }[$token.Value]
    if (-not $close) {
        if ($token.Value -match '^[}\]:,]$') {
            throw "settings.json is not valid JSON near character $($token.Index)."
        }
        $node.Value = $token.Value | ConvertFrom-Json
        return $node
    }

    $node.Kind = if ($close -eq '}') { 'object' } else { 'array' }
    $children = New-Object Collections.ArrayList
    while ($true) {
        if ($Reader.Next -ge $Reader.Tokens.Count) { throw 'settings.json ends too early.' }
        if ($Reader.Tokens[$Reader.Next].Value -eq $close) { break }
        if ($children.Count -and $children[$children.Count - 1].Comma -lt 0) {
            throw "settings.json is missing a comma near character $($Reader.Tokens[$Reader.Next].Index)."
        }
        $name = $null
        if ($node.Kind -eq 'object') {
            $nameToken = Read-JsonToken $Reader
            if ($nameToken.Value[0] -ne '"') {
                throw "settings.json is not valid JSON near character $($nameToken.Index)."
            }
            $name = $nameToken.Value | ConvertFrom-Json
            [void](Read-JsonToken $Reader ':')
        }
        $child = Read-JsonValue $Reader
        if ($node.Kind -eq 'object') {
            $child.Name = $name
            $child.EntryStart = $nameToken.Index
        }
        if ($Reader.Next -lt $Reader.Tokens.Count -and $Reader.Tokens[$Reader.Next].Value -eq ',') {
            $child.Comma = (Read-JsonToken $Reader).Index
        }
        [void]$children.Add($child)
    }
    $end = Read-JsonToken $Reader $close
    $node.End = $end.Index + 1
    $node.Children = $children.ToArray()
    $node
}

function Get-JsonMember($Node, [string]$Name) {
    if ($Node -and $Node.Kind -eq 'object') {
        $Node.Children | Where-Object { $_.Name -ceq $Name } | Select-Object -Last 1
    }
}

# --- Text edits ---

function Add-JsonEntry([string]$Text, $Container, [string]$Entry) {
    $newLine = Get-NewLine $Text
    $lineStart = $Text.LastIndexOf("`n", $Container.Start) + 1
    $outer = [regex]::Match($Text.Substring($lineStart), '^[ \t]*').Value
    if ($Container.Children.Count -eq 0) {
        $after = if ($Text[$Container.Start + 1] -match '[}\]]') { "$newLine$outer" } else { '' }
        return $Text.Insert($Container.Start + 1, "$newLine$outer    $Entry$after")
    }

    $last = $Container.Children[-1]
    $lastLine = $Text.LastIndexOf("`n", $last.EntryStart) + 1
    $before = $Text.Substring($lastLine, $last.EntryStart - $lastLine)
    $indent = if ($before -match '^[ \t]*$') { $before } else { "$outer    " }
    if ($last.Comma -ge 0) {
        $at = $last.Comma + 1
    } else {
        $Text = $Text.Insert($last.End, ',')
        $at = $last.End + 1
    }
    # Keep a comment on the same line next to the entry it describes.
    $at += [regex]::Match($Text.Substring($at), '^[ \t]*(//[^\r\n]*|/\*[^\r\n]*?\*/(?=[ \t]*\r?\n))').Length
    $Text.Insert($at, "$newLine$indent$Entry")
}

function Remove-JsonEntry([string]$Text, $Container, $Child) {
    $start = $Child.EntryStart
    $end = $Child.End
    if ($Child.Comma -ge 0) {
        $Text = $Text.Remove($Child.Comma, 1)
    }
    # Take the whole line(s) if nothing else is on them.
    $lineStart = $Text.LastIndexOf("`n", $start) + 1
    $tail = [regex]::Match($Text.Substring($end), '^[ \t]*\r?\n')
    if ($tail.Success -and $Text.Substring($lineStart, $start - $lineStart) -match '^[ \t]*$') {
        $start = $lineStart
        $end += $tail.Length
    }
    $Text = $Text.Remove($start, $end - $start)
    if ($Child.Comma -lt 0) {
        $index = [array]::IndexOf($Container.Children, $Child)
        if ($index -gt 0) { $Text = $Text.Remove($Container.Children[$index - 1].Comma, 1) }
    }
    $Text
}

# --- The settings this project needs ---

function Get-KeyName([string]$Keys) {
    (($Keys.ToLowerInvariant() -replace '\s', '') -split '\+' | Sort-Object) -join '+'
}

function Get-BoundEntries($Root) {
    foreach ($section in 'keybindings', 'actions') {
        $list = Get-JsonMember $Root $section
        if (-not $list) { continue }
        foreach ($entry in $list.Children) {
            $keys = Get-JsonMember $entry 'keys'
            if (-not $keys) { continue }
            $values = if ($keys.Kind -eq 'array') { $keys.Children } else { $keys }
            foreach ($value in $values) {
                if ($value.Value) {
                    [pscustomobject]@{
                        Key = Get-KeyName $value.Value
                        Id  = (Get-JsonMember $entry 'id').Value
                    }
                }
            }
        }
    }
}

function Add-JsonSection([string]$Text, [string]$Name, [string]$Kind) {
    $root = ConvertFrom-JsonText $Text
    if ($root.Kind -ne 'object') { throw 'settings.json does not contain an object.' }
    $section = Get-JsonMember $root $Name
    if (-not $section) {
        $empty = if ($Kind -eq 'array') { '[]' } else { '{}' }
        return Add-JsonEntry $Text $root "`"$Name`": $empty"
    }
    if ($section.Kind -ne $Kind) { throw "`"$Name`" in settings.json is not in a format this installer knows." }
    $Text
}

# Returns the new text, any keys that were skipped, and what autoMarkPrompts was before
# ('missing', 'false', or $null if it did not need changing).
function Add-TerminalSettings([string]$Text) {
    $skipped = @()

    $Text = Add-JsonSection $Text 'actions' 'array'
    $actions = Get-JsonMember (ConvertFrom-JsonText $Text) 'actions'
    if (-not ($actions.Children | Where-Object { (Get-JsonMember $_ 'id').Value -eq $ActionId })) {
        $Text = Add-JsonEntry $Text $actions ('{ "command": { "action": "multipleActions", "actions": [ ' +
            '{ "action": "selectOutput", "direction": "prev" }, { "action": "copy", "singleLine": false } ] }, ' +
            "`"id`": `"$ActionId`", `"name`": `"Copy last output`" }")
    }

    foreach ($key in $ShortcutKeys) {
        $bound = @(Get-BoundEntries (ConvertFrom-JsonText $Text) | Where-Object { $_.Key -eq (Get-KeyName $key) })
        if ($bound | Where-Object { $_.Id -eq $ActionId }) { continue }
        if ($bound) { $skipped += $key; continue }
        $Text = Add-JsonSection $Text 'keybindings' 'array'
        $bindings = Get-JsonMember (ConvertFrom-JsonText $Text) 'keybindings'
        $Text = Add-JsonEntry $Text $bindings "{ `"id`": `"$ActionId`", `"keys`": `"$key`" }"
    }

    $autoMark = $null
    $Text = Add-JsonSection $Text 'profiles' 'object'
    $profiles = Get-JsonMember (ConvertFrom-JsonText $Text) 'profiles'
    if (-not (Get-JsonMember $profiles 'defaults')) {
        $Text = Add-JsonEntry $Text $profiles '"defaults": {}'
    }
    $defaults = Get-JsonMember (Get-JsonMember (ConvertFrom-JsonText $Text) 'profiles') 'defaults'
    if ($defaults.Kind -ne 'object') { throw '"profiles.defaults" in settings.json is not in a format this installer knows.' }
    $setting = Get-JsonMember $defaults 'autoMarkPrompts'
    if (-not $setting) {
        $autoMark = 'missing'
        $Text = Add-JsonEntry $Text $defaults '"autoMarkPrompts": true'
    } elseif ($setting.Value -ne $true) {
        $autoMark = 'false'
        $Text = $Text.Remove($setting.Start, $setting.End - $setting.Start).Insert($setting.Start, 'true')
    }

    [void](ConvertFrom-JsonText $Text)
    [pscustomobject]@{ Text = $Text; Skipped = $skipped; AutoMark = $autoMark }
}

function Remove-TerminalSettings([string]$Text, [string]$AutoMark) {
    foreach ($section in 'keybindings', 'actions') {
        while ($true) {
            $list = Get-JsonMember (ConvertFrom-JsonText $Text) $section
            if (-not $list) { break }
            $ours = $list.Children | Where-Object { (Get-JsonMember $_ 'id').Value -eq $ActionId } | Select-Object -First 1
            if (-not $ours) { break }
            $Text = Remove-JsonEntry $Text $list $ours
        }
    }

    $defaults = Get-JsonMember (Get-JsonMember (ConvertFrom-JsonText $Text) 'profiles') 'defaults'
    $setting = Get-JsonMember $defaults 'autoMarkPrompts'
    if ($setting -and $setting.Value -eq $true) {
        if ($AutoMark -eq 'missing') {
            $Text = Remove-JsonEntry $Text $defaults $setting
        } elseif ($AutoMark -eq 'false') {
            $Text = $Text.Remove($setting.Start, $setting.End - $setting.Start).Insert($setting.Start, 'false')
        }
    }

    [void](ConvertFrom-JsonText $Text)
    $Text
}
