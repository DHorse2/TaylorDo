function Get-VmOrchestrationLogPath {
    [CmdletBinding()]
    param([hashtable] $Configuration)

    if (
        $Configuration -and
        $Configuration.ContainsKey('OrchestrationLogPath') -and
        $Configuration.OrchestrationLogPath
    ) {
        return [IO.Path]::GetFullPath([string]$Configuration.OrchestrationLogPath)
    }
    $osDrive = if ($env:SystemDrive) { $env:SystemDrive } else { 'C:' }
    return Join-Path "$osDrive\log" 'VolumeManagement-Backup.log'
}

function Write-VmOrchestrationLog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string] $Path,
        [Parameter(Mandatory)][string] $Message,
        [ValidateSet('INFO', 'WARN', 'ERROR')][string] $Level = 'INFO',
        [string] $RunId = '-'
    )

    $parent = Split-Path -Parent $Path
    if (-not (Test-Path -LiteralPath $parent -PathType Container)) {
        $null = New-Item -ItemType Directory -Path $parent -Force
    }
    $line = '{0} [{1}] run={2} {3}{4}' -f `
        (Get-Date).ToString('o'), $Level, $RunId, $Message, [Environment]::NewLine
    [IO.File]::AppendAllText($Path, $line, [Text.UTF8Encoding]::new($false))
}

function Get-VmLegacyCompletedRootDetails {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][string] $Path,
        [Parameter(Mandatory)][string] $RunId,
        [Parameter(Mandatory)][string] $SourcePath
    )

    if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) {
        return @()
    }

    $details = [Collections.Generic.List[object]]::new()
    $seenNames = [Collections.Generic.HashSet[string]]::new(
        [StringComparer]::OrdinalIgnoreCase
    )
    $rootCompletedAt = $null
    $rootStartedAt = $null
    $directoryStarts = @{}
    foreach ($line in Get-Content -LiteralPath $Path) {
        if ($line -notmatch "^(?<Time>\S+) \[INFO\] run=$([regex]::Escape($RunId)) (?<Message>.*)$") {
            continue
        }
        $lineTime = [datetime]$Matches.Time
        $message = $Matches.Message
        if (-not $rootStartedAt -and $message -match '^Root-files job started ') {
            $rootStartedAt = $lineTime
            continue
        }
        if ($message -match "^Root-directory job \d+/\d+ started name='(?<Name>.*?)'$") {
            if (-not $seenNames.Contains($Matches.Name)) {
                $directoryStarts[$Matches.Name] = $lineTime
            }
            continue
        }
        if (
            -not $rootCompletedAt -and
            $message -match "^Robocopy exited .* source='(?<Source>.*)'$" -and
            $Matches.Source -eq $SourcePath
        ) {
            $rootCompletedAt = $lineTime
            continue
        }
        if (
            $message -notmatch
            "^Root-directory job \d+/\d+ completed name='(?<Name>.*?)' bytes=(?<Bytes>\d+) runningTotalBytes=(?<Running>\d+) volumeUsedBytes=(?<Volume>\d+) percent=(?<Percent>[\d.]+) exitCode="
        ) {
            continue
        }
        if ($seenNames.Add($Matches.Name)) {
            $activeSeconds = if ($directoryStarts.ContainsKey($Matches.Name)) {
                ($lineTime - $directoryStarts[$Matches.Name]).TotalSeconds
            } else {
                0
            }
            $details.Add([pscustomobject]@{
                name            = $Matches.Name
                completedAt     = $lineTime.ToString('o')
                bytes           = [int64]$Matches.Bytes
                completedBytes  = [int64]$Matches.Running
                volumeUsedBytes = [int64]$Matches.Volume
                percentComplete = [double]$Matches.Percent
                activeCopySeconds = $activeSeconds
            })
        }
    }

    if ($details.Count -gt 0 -and $rootCompletedAt) {
        $first = $details[0]
        [int64]$rootBytes = $first.completedBytes - $first.bytes
        $details.Insert(0, [pscustomobject]@{
            name            = '[root files]'
            completedAt     = $rootCompletedAt.ToString('o')
            bytes           = $rootBytes
            completedBytes  = $rootBytes
            volumeUsedBytes = $first.volumeUsedBytes
            percentComplete = if ($first.volumeUsedBytes -gt 0) {
                [Math]::Round(($rootBytes * 100.0) / $first.volumeUsedBytes, 2)
            } else {
                0
            }
            activeCopySeconds = if ($rootStartedAt) {
                ($rootCompletedAt - $rootStartedAt).TotalSeconds
            } else {
                0
            }
        })
    }
    [double]$cumulativeSeconds = 0
    foreach ($detail in $details) {
        $cumulativeSeconds += [double]$detail.activeCopySeconds
        $detail | Add-Member -NotePropertyName folderAverageBytesPerSecond -NotePropertyValue $(
            if ($detail.activeCopySeconds -gt 0) {
                [double]$detail.bytes / [double]$detail.activeCopySeconds
            } else {
                0
            }
        )
        $detail | Add-Member -NotePropertyName totalAverageBytesPerSecond -NotePropertyValue $(
            if ($cumulativeSeconds -gt 0) {
                [double]$detail.completedBytes / $cumulativeSeconds
            } else {
                0
            }
        )
    }
    return @($details)
}
