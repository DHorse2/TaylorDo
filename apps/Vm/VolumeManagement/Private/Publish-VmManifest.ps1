function Publish-VmManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $TempPath,

        [Parameter(Mandatory)]
        [string] $ManifestPath
    )

    $fullTempPath = [IO.Path]::GetFullPath($TempPath)
    $fullManifestPath = [IO.Path]::GetFullPath($ManifestPath)

    if (Test-Path -LiteralPath $fullManifestPath -PathType Leaf) {
        $backupPath = Join-Path (Split-Path -Parent $fullManifestPath) (
            '{0}.{1}.backup.tmp' -f `
                [IO.Path]::GetFileName($fullManifestPath), `
                [guid]::NewGuid().ToString('N')
        )
        [IO.File]::Replace($fullTempPath, $fullManifestPath, $backupPath, $true)
        Remove-Item -LiteralPath $backupPath -Force -ErrorAction SilentlyContinue
    } else {
        [IO.File]::Move($fullTempPath, $fullManifestPath)
    }

    return Get-Item -LiteralPath $fullManifestPath
}
