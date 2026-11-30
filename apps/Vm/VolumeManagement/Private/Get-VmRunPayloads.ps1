function Get-VmRunPayloads {
    param([Parameter(Mandatory)][string] $RunPath)

    $metadataPath = Join-Path $RunPath 'Run.json'
    if (-not (Test-Path -LiteralPath $metadataPath -PathType Leaf)) {
        throw "Run metadata not found: $metadataPath"
    }

    $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json
    if ($metadata.schemaVersion -notin @(1, 2) -or $metadata.status -ne 'Complete') {
        throw "Expected a completed Volume Management run: $metadataPath"
    }
    if (-not $metadata.sources) {
        throw "No numbered payloads are recorded in $metadataPath"
    }

    $usesShortcuts = $metadata.schemaVersion -eq 2
    $payloadRoot = if ($usesShortcuts) {
        if ([string]$metadata.payloadRoot -notmatch '^(?:[a-z]:[\\/]|\\\\[^\\]+\\[^\\]+)') {
            throw "Invalid payload root in $metadataPath"
        }
        [IO.Path]::GetFullPath([string]$metadata.payloadRoot).TrimEnd('\')
    }
    $names = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $paths = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)

    foreach ($source in $metadata.sources) {
        $name = [string]$source.destination
        if ([string]::IsNullOrWhiteSpace($name) -or (ConvertTo-VmSafeName $name) -cne $name -or
            $name -match '^(?:CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(?:\.|$)') {
            throw "Invalid destination name '$name' in $metadataPath"
        }
        if (-not $names.Add($name)) {
            throw "Duplicate restore destination '$name' in $metadataPath"
        }

        if ([string]$source.payload -notmatch '^(?:[a-z]:[\\/]|\\\\[^\\]+\\[^\\]+)') {
            throw "Invalid payload path for '$name' in $metadataPath"
        }
        $path = [IO.Path]::GetFullPath([string]$source.payload).TrimEnd('\')
        if ([IO.Path]::GetFileName($path) -notmatch '^[0-9]+$') {
            throw "Expected a numbered payload for '$name': $path"
        }
        $parent = [IO.Path]::GetDirectoryName($path).TrimEnd('\')
        if (-not $payloadRoot) { $payloadRoot = $parent }
        if ($parent -ne $payloadRoot -or -not $paths.Add($path)) {
            throw "Unexpected numbered payload for '$name': $path"
        }
        $directory = Get-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
        if (-not $directory -or -not $directory.PSIsContainer -or
            ($directory.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw "Numbered payload for '$name' is missing or is not a physical directory: $path"
        }

        [pscustomobject]@{
            Name         = $name
            Path         = $path
            BacklinkPath = if ($usesShortcuts) { Join-Path $path '$Back.lnk' }
        }
    }
}

function Get-VmRestoreMappings {
    param(
        [Parameter(Mandatory)][string] $RunPath,
        [Parameter(Mandatory)][string] $DestinationPath
    )

    $payloads = @(Get-VmRunPayloads -RunPath $RunPath)
    $destinationRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($DestinationPath)
    $rootItem = Get-Item -LiteralPath $destinationRoot -Force -ErrorAction SilentlyContinue
    if ($rootItem -and -not $rootItem.PSIsContainer) {
        throw "Restore destination is not a directory: $destinationRoot"
    }
    foreach ($payload in $payloads) {
        $target = Join-Path $destinationRoot $payload.Name
        foreach ($source in $payloads) {
            if ($target -eq $source.Path -or $target.StartsWith($source.Path + '\', [StringComparison]::OrdinalIgnoreCase)) {
                throw "Restore destination overlaps a numbered payload: $target"
            }
        }
        $targetItem = Get-Item -LiteralPath $target -Force -ErrorAction SilentlyContinue
        if ($targetItem -and (-not $targetItem.PSIsContainer -or
            ($targetItem.Attributes -band [IO.FileAttributes]::ReparsePoint))) {
            throw "Restore destination is not a physical directory: $target"
        }
        [pscustomobject]@{
            Name            = $payload.Name
            SourcePath      = $payload.Path
            DestinationPath = $target
            BacklinkPath    = $payload.BacklinkPath
        }
    }
}
