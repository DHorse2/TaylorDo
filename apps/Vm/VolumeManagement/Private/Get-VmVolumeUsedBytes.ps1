function Get-VmVolumeUsedBytes {
    [CmdletBinding()]
    param([Parameter(Mandatory)][string] $Path)

    $root = [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Path))
    $drive = [IO.DriveInfo]::new($root)
    return [int64]($drive.TotalSize - $drive.AvailableFreeSpace)
}

function Get-VmSourceUsedBytes {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string] $Path,
        [string[]] $ExcludeDirectories = @(),
        [string[]] $ExcludeFiles = @(),
        [string] $ExcludeRootEntry,
        [switch] $RootOnly
    )

    $fullPath = [IO.Path]::GetFullPath($Path)
    $root = [IO.Path]::GetPathRoot($fullPath)
    if ($fullPath.TrimEnd('\') -eq $root.TrimEnd('\')) {
        return Get-VmVolumeUsedBytes -Path $fullPath
    }

    $excludedPaths = @($ExcludeDirectories | ForEach-Object {
        [IO.Path]::GetFullPath([string]$_).TrimEnd('\')
    })
    $excludedRootPath = if ($ExcludeRootEntry) { Join-Path $fullPath $ExcludeRootEntry }
    [int64]$totalBytes = 0
    $getChildItemArguments = @{
        LiteralPath = $fullPath
        File        = $true
        Force       = $true
        ErrorAction = 'SilentlyContinue'
    }
    if (-not $RootOnly) {
        $getChildItemArguments.Recurse = $true
    }
    $files = Get-ChildItem @getChildItemArguments
    foreach ($file in $files) {
        if ($file.Attributes -band [IO.FileAttributes]::ReparsePoint) {
            continue
        }
        $filePath = $file.FullName
        if ($excludedRootPath -and ($filePath -eq $excludedRootPath -or
            $filePath.StartsWith($excludedRootPath + '\', [StringComparison]::OrdinalIgnoreCase))) {
            continue
        }
        $isExcludedDirectory = $false
        foreach ($excludedPath in $excludedPaths) {
            if (
                $filePath.StartsWith(
                    "$excludedPath\",
                    [StringComparison]::OrdinalIgnoreCase
                )
            ) {
                $isExcludedDirectory = $true
                break
            }
        }
        if ($isExcludedDirectory) {
            continue
        }
        $isExcludedFile = $false
        foreach ($pattern in $ExcludeFiles) {
            if ($file.Name -like $pattern) {
                $isExcludedFile = $true
                break
            }
        }
        if (-not $isExcludedFile) {
            $totalBytes += [int64]$file.Length
        }
    }
    return $totalBytes
}

function ConvertTo-VmByteSize {
    [CmdletBinding()]
    param([Parameter(Mandatory)][int64] $Bytes)

    $units = @('B', 'KB', 'MB', 'GB', 'TB', 'PB')
    $value = [double]$Bytes
    $unitIndex = 0
    while ($value -ge 1024 -and $unitIndex -lt $units.Count - 1) {
        $value /= 1024
        $unitIndex++
    }
    if ($unitIndex -eq 0) {
        return '{0} {1}' -f $Bytes, $units[$unitIndex]
    }
    return '{0:N2} {1}' -f $value, $units[$unitIndex]
}

function ConvertTo-VmByteRate {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][int64] $Bytes,
        [Parameter(Mandatory)][double] $Seconds
    )

    if ($Seconds -le 0) {
        return '0 B/s'
    }
    return '{0}/s' -f (ConvertTo-VmByteSize ([int64]($Bytes / $Seconds)))
}

function Set-VmRunProgress {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][object] $Metadata,
        [Parameter(Mandatory)][int64] $VolumeUsedBytes,
        [Parameter(Mandatory)][int64] $CompletedBytes,
        [Parameter(Mandatory)][int] $CompletedRootJobs,
        [Parameter(Mandatory)][int] $TotalRootJobs,
        [string] $LastCompletedRoot,
        [string[]] $CompletedRoots = @(),
        [object[]] $CompletedRootDetails = @(),
        [int64] $CopiedBytes = 0,
        [double] $ActiveCopySeconds = 0,
        [Parameter(Mandatory)][string] $MetadataPath
    )

    $percentComplete = if ($VolumeUsedBytes -gt 0) {
        [Math]::Min(100.0, [Math]::Round(($CompletedBytes * 100.0) / $VolumeUsedBytes, 2))
    } else {
        0
    }
    $progress = [ordered]@{
        volumeUsedBytes  = $VolumeUsedBytes
        completedBytes   = $CompletedBytes
        percentComplete  = $percentComplete
        completedRootJobs = $CompletedRootJobs
        totalRootJobs    = $TotalRootJobs
        lastCompletedRoot = $LastCompletedRoot
        completedRoots    = @($CompletedRoots)
        completedRootDetails = @($CompletedRootDetails)
        copiedBytes      = $CopiedBytes
        activeCopySeconds = $ActiveCopySeconds
        updated          = (Get-Date).ToString('o')
    }
    if ($Metadata -is [Collections.IDictionary]) {
        $Metadata['progress'] = $progress
    } elseif ($Metadata.PSObject.Properties['progress']) {
        $Metadata.progress = [pscustomobject]$progress
    } else {
        $Metadata | Add-Member -NotePropertyName progress -NotePropertyValue ([pscustomobject]$progress)
    }
    Write-VmJsonFile -InputObject $Metadata -Path $MetadataPath
    return $percentComplete
}
