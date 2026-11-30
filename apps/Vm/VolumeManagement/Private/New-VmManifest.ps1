function New-VmManifest {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $DataPath,

        [Parameter(Mandatory)]
        [string] $ManifestPath,

        [string] $RelativePrefix,

        [string] $ExcludeRootFile,

        [switch] $Append,

        [ValidateSet('None', 'SHA256')]
        [string] $HashAlgorithm = 'None'
    )

    $parent = Split-Path -Parent $ManifestPath
    $null = New-Item -ItemType Directory -Path $parent -Force

    $fullDataPath = [IO.Path]::GetFullPath($DataPath)
    $enumerationPath = if ($fullDataPath.StartsWith('\\?\')) {
        $fullDataPath
    } elseif ($fullDataPath.StartsWith('\\')) {
        '\\?\UNC\' + $fullDataPath.Substring(2)
    } else {
        '\\?\' + $fullDataPath
    }
    $enumerationPrefixLength = $enumerationPath.TrimEnd('\').Length

    $writer = [IO.StreamWriter]::new(
        $ManifestPath,
        $Append,
        [Text.UTF8Encoding]::new($false)
    )

    try {
        Get-ChildItem -LiteralPath $enumerationPath -File -Recurse -Force -ErrorAction Stop |
            ForEach-Object {
                $relative = $_.FullName.Substring($enumerationPrefixLength).TrimStart('\')
                if ($ExcludeRootFile -and $relative -eq $ExcludeRootFile) { return }
                if (-not [string]::IsNullOrWhiteSpace($RelativePrefix)) {
                    $relative = Join-Path $RelativePrefix $relative
                }
                $hash = $null
                if ($HashAlgorithm -eq 'SHA256') {
                    $hash = (Get-FileHash -LiteralPath $_.FullName -Algorithm SHA256).Hash
                }

                $entry = [ordered]@{
                    pathUtc      = $relative
                    length       = $_.Length
                    lastWriteUtc = $_.LastWriteTimeUtc.ToString('o')
                    sha256       = $hash
                }

                $writer.WriteLine(($entry | ConvertTo-Json -Compress))
            }
    }
    finally {
        $writer.Dispose()
    }

    return Get-Item -LiteralPath $ManifestPath
}
