function Set-VmFolderShortcut {
    param(
        [Parameter(Mandatory)][string] $Path,
        [Parameter(Mandatory)][string] $TargetPath
    )

    $shell = New-Object -ComObject WScript.Shell
    $existing = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if ($existing) {
        if (-not $existing.PSIsContainer -and -not ($existing.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            $shortcut = $shell.CreateShortcut($Path)
            if ($shortcut.TargetPath -eq $TargetPath -and -not $shortcut.Arguments) { return }
        }
        throw "Refusing to replace an unexpected shortcut entry: $Path"
    }

    $temporaryPath = Join-Path (Split-Path -Parent $Path) ('.{0}.lnk' -f [guid]::NewGuid().ToString('N'))
    try {
        $shortcut = $shell.CreateShortcut($temporaryPath)
        $shortcut.TargetPath = $TargetPath
        $shortcut.Save()
        if ($shell.CreateShortcut($temporaryPath).TargetPath -ne $TargetPath) {
            throw "Could not save shortcut '$Path' with target '$TargetPath'."
        }
        [IO.File]::Move($temporaryPath, $Path)
    }
    finally {
        [IO.File]::Delete($temporaryPath)
    }
}

function Remove-VmLegacyPayloadJunction {
    param(
        [Parameter(Mandatory)][string] $Path,
        [Parameter(Mandatory)][string] $PayloadPath
    )

    $entry = Get-Item -LiteralPath $Path -Force -ErrorAction SilentlyContinue
    if (-not $entry) { return }
    if ($entry.LinkType -ne 'Junction' -or @($entry.Target).Count -ne 1 -or
        [IO.Path]::GetFullPath([string](@($entry.Target)[0])).TrimEnd('\') -ne $PayloadPath) {
        throw "Refusing to unlink an unexpected legacy data entry: $Path"
    }
    [IO.Directory]::Delete($Path, $false)
}
