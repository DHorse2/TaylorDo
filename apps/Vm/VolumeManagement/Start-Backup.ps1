[CmdletBinding()]
param(
    [Parameter(ValueFromRemainingArguments)]
    [string[]] $Arguments = @()
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Show-Usage {
    @'
Usage:
  Start-Backup [source] [destination] [options]
  Start-Backup [destination] --source <path> [--source <path> ...] [options]

Defaults:
  source       D: (also accepts D:\ or an absolute path such as D:\Dev)
  destination  F:

Options:
  --source <path>                            Add a source path; repeat for multiple sources
  --cancel                                   Remove the incomplete run and its payloads, then exit
  --run-type <Daily|Weekly|Monthly|Yearly|Archive>
                                             Backup type (default: Daily)
  --name <name>                              Archive name (default: timestamped)
  --reason <text>                            Optional archive reason
  --force                                    Replace an existing run for today
  --resume                                   Resume the incomplete run without allocating a new number
  --threads <1-128>                          Robocopy thread count (default: 8)
  -MT<n>                                     Robocopy-compatible thread count, for example -MT16
  --what-if                                  Show the planned run without copying
  --help                                     Show this help

Examples:
  Start-Backup D: F:
  Start-Backup D:\Dev F:
  Start-Backup "D:\Project Files" F:
  Start-Backup G: --source D:\Dev --source D:\Mdm
  Start-Backup G: --run-type Daily --cancel
  Start-Backup D: F: --run-type Weekly
  Start-Backup D: F: --run-type Archive
  Start-Backup D: F: --force
  Start-Backup D: F: --resume
  Start-Backup D: F: -MT16

Payloads are stored in numbered folders such as F:\1. In the Vm run's Data
folder, D.lnk (drive root) or D-Dev.lnk (D:\Dev) opens the numbered payload.
Each numbered folder contains $Back.lnk to open the run's Data folder.
An existing $Back.lnk at the source root is skipped. Copies in subfolders
are backed up normally.
'@ | Write-Host
}

$sourceArgument = 'D:'
$destinationArgument = 'F:'
$runType = 'Daily'
$archiveName = $null
$archiveReason = $null
$force = $false
$resume = $false
$threadCount = 8
$whatIf = $false
$cancel = $false
$positionals = [Collections.Generic.List[string]]::new()
$sourceArguments = [Collections.Generic.List[string]]::new()

for ($index = 0; $index -lt $Arguments.Count; $index++) {
    $argument = $Arguments[$index]
    if ($argument -match '^-MT(?<ThreadCount>\d+)$') {
        $threadCount = [int]$Matches.ThreadCount
        continue
    }
    switch ($argument.ToLowerInvariant()) {
        '--help' {
            Show-Usage
            return
        }
        '--force' {
            $force = $true
        }
        '--resume' {
            $resume = $true
        }
        '--threads' {
            $index++
            if ($index -ge $Arguments.Count) {
                throw '--threads requires a value from 1 through 128.'
            }
            $threadCount = [int]$Arguments[$index]
        }
        '--what-if' {
            $whatIf = $true
        }
        '--cancel' {
            $cancel = $true
        }
        '--source' {
            $index++
            if ($index -ge $Arguments.Count) {
                throw '--source requires a drive letter or absolute directory path.'
            }
            $sourceArguments.Add($Arguments[$index])
        }
        '--run-type' {
            $index++
            if ($index -ge $Arguments.Count) {
                throw '--run-type requires Daily, Weekly, Monthly, Yearly, or Archive.'
            }
            $runType = $Arguments[$index]
        }
        '--name' {
            $index++
            if ($index -ge $Arguments.Count) {
                throw '--name requires an archive name.'
            }
            $archiveName = $Arguments[$index]
        }
        '--reason' {
            $index++
            if ($index -ge $Arguments.Count) {
                throw '--reason requires text.'
            }
            $reasonParts = [Collections.Generic.List[string]]::new()
            while ($index -lt $Arguments.Count -and -not $Arguments[$index].StartsWith('--')) {
                $reasonParts.Add($Arguments[$index])
                $index++
            }
            $index--
            $archiveReason = $reasonParts -join ' '
        }
        default {
            if ($argument.StartsWith('--')) {
                throw "Unknown option: $argument"
            }
            $positionals.Add($argument)
        }
    }
}

if ($cancel) {
    if ($sourceArguments.Count -gt 0) {
        throw '--cancel does not accept --source because it uses the incomplete run metadata.'
    }
    if ($positionals.Count -gt 1) {
        throw 'With --cancel, supply at most one positional destination volume.'
    }
    if ($positionals.Count -eq 1) {
        $destinationArgument = $positionals[0]
    }
}
elseif ($sourceArguments.Count -gt 0) {
    if ($positionals.Count -gt 1) {
        throw 'With --source, supply at most one positional destination volume.'
    }
    if ($positionals.Count -eq 1) {
        $destinationArgument = $positionals[0]
    }
}
else {
    if ($positionals.Count -gt 2) {
        throw 'Expected at most a source and destination volume.'
    }
    if ($positionals.Count -ge 1) {
        $sourceArgument = $positionals[0]
    }
    if ($positionals.Count -eq 2) {
        $destinationArgument = $positionals[1]
    }
    $sourceArguments.Add($sourceArgument)
}
if (@('Daily', 'Weekly', 'Monthly', 'Yearly', 'Archive') -notcontains $runType) {
    throw "Invalid run type: $runType"
}
if ($runType -eq 'Archive' -and [string]::IsNullOrWhiteSpace($archiveName) -and -not $resume -and -not $cancel) {
    $archiveName = 'archive-{0:yyyyMMdd-HHmmss}' -f (Get-Date)
}
if ($force -and $resume) {
    throw '--force and --resume cannot be used together.'
}
if ($cancel -and ($force -or $resume)) {
    throw '--cancel cannot be combined with --force or --resume.'
}
if ($cancel -and $runType -eq 'Archive' -and [string]::IsNullOrWhiteSpace($archiveName)) {
    throw '--cancel requires --name for an Archive run.'
}
if ($threadCount -lt 1 -or $threadCount -gt 128) {
    throw 'Thread count must be from 1 through 128.'
}

function ConvertTo-VolumeRoot {
    param(
        [Parameter(Mandatory)]
        [string] $Value,

        [Parameter(Mandatory)]
        [string] $Label
    )

    if ($Value -notmatch '^(?<Drive>[A-Za-z]):(?:\\)?$') {
        throw "$Label must be a drive letter such as D: or F:."
    }
    return "$($Matches.Drive.ToUpperInvariant()):\"
}

function ConvertTo-SourcePath {
    param(
        [Parameter(Mandatory)]
        [string] $Value
    )

    $candidate = $Value.Trim()
    if (
        $candidate.Length -ge 2 -and
        (($candidate[0] -eq '"' -and $candidate[$candidate.Length - 1] -eq '"') -or
         ($candidate[0] -eq "'" -and $candidate[$candidate.Length - 1] -eq "'"))
    ) {
        $candidate = $candidate.Substring(1, $candidate.Length - 2)
    }
    if ($candidate -match '^(?<Drive>[A-Za-z]):$') {
        return "$($Matches.Drive.ToUpperInvariant()):\"
    }
    if ($candidate -notmatch '^[A-Za-z]:\\') {
        throw 'Source must be a drive letter or an absolute drive path such as D:, D:\, or D:\Dev.'
    }

    $fullPath = [IO.Path]::GetFullPath($candidate)
    $pathRoot = [IO.Path]::GetPathRoot($fullPath)
    if ($fullPath -eq $pathRoot) {
        return $pathRoot.ToUpperInvariant()
    }
    return $fullPath.TrimEnd('\')
}

function ConvertTo-SourceName {
    param([Parameter(Mandatory)][string] $Path)

    $root = [IO.Path]::GetPathRoot($Path)
    $drive = $root.Substring(0, 1).ToUpperInvariant()
    $relativePath = $Path.Substring($root.Length).Trim('\')
    if ([string]::IsNullOrWhiteSpace($relativePath)) {
        return $drive
    }
    $safeRelativePath = $relativePath -replace '[<>:"/\\|?*\x00-\x1F]', '-'
    $safeRelativePath = ($safeRelativePath -replace '\s+', '-').Trim('.-')
    if ([string]::IsNullOrWhiteSpace($safeRelativePath)) {
        throw 'The source path does not contain a usable backup name.'
    }
    return "$drive-$safeRelativePath"
}

function ConvertTo-Psd1SingleQuotedLiteral {
    param([AllowEmptyString()][string] $Value)
    return "'$($Value -replace "'", "''")'"
}

$destinationRoot = ConvertTo-VolumeRoot -Value $destinationArgument -Label 'Destination'
$modulePath = Join-Path $PSScriptRoot 'VolumeManagement\VolumeManagement.psd1'
if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
    $modulePath = Join-Path $PSScriptRoot 'VolumeManagement.psd1'
}
if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
    throw "Volume Management module not found: $modulePath"
}
if ($cancel) {
    Import-Module $modulePath -Force
    $cancelArguments = @{
        DestinationRoot = $destinationRoot
        RunType         = $runType
        Name            = $archiveName
        WhatIf          = $whatIf
        Confirm         = $false
    }
    Remove-VmIncompleteRun @cancelArguments
    return
}

$sourcePaths = [Collections.Generic.List[string]]::new()
foreach ($argument in $sourceArguments) {
    $sourcePath = ConvertTo-SourcePath -Value $argument
    if ($sourcePaths -contains $sourcePath) {
        throw "Duplicate source path: $sourcePath"
    }
    if ([IO.Path]::GetPathRoot($sourcePath) -eq $destinationRoot) {
        throw "Source and destination volumes must be different: $sourcePath and $destinationRoot"
    }
    $sourcePaths.Add($sourcePath)
}

if (-not $whatIf) {
    foreach ($sourcePath in $sourcePaths) {
        if (-not (Test-Path -LiteralPath $sourcePath -PathType Container)) {
            throw "Source path is not available: $sourcePath"
        }
    }
    if (-not (Test-Path -LiteralPath $destinationRoot -PathType Container)) {
        throw "Destination volume is not available: $destinationRoot"
    }
}

$storeRoot = Join-Path $destinationRoot 'Vm'
$configurationPath = Join-Path ([IO.Path]::GetTempPath()) ("Vm-{0}-sources-to-{1}-{2}.psd1" -f $sourcePaths.Count, $destinationRoot.Substring(0, 1), [guid]::NewGuid())
$storeRootLiteral = ConvertTo-Psd1SingleQuotedLiteral -Value $storeRoot
$destinationRootLiteral = ConvertTo-Psd1SingleQuotedLiteral -Value $destinationRoot
$sourceNames = [Collections.Generic.List[string]]::new()
$sourceConfigurationEntries = foreach ($sourcePath in $sourcePaths) {
    $sourceName = ConvertTo-SourceName -Path $sourcePath
    if ($sourceNames -contains $sourceName) {
        throw "Source paths resolve to the same backup name '$sourceName'."
    }
    $sourceNames.Add($sourceName)
    $sourceNameLiteral = ConvertTo-Psd1SingleQuotedLiteral -Value $sourceName
    $sourcePathLiteral = ConvertTo-Psd1SingleQuotedLiteral -Value $sourcePath
    $recycleBinLiteral = ConvertTo-Psd1SingleQuotedLiteral -Value (Join-Path $sourcePath '$RECYCLE.BIN')
    $systemVolumeInformationLiteral = ConvertTo-Psd1SingleQuotedLiteral -Value (Join-Path $sourcePath 'System Volume Information')
@"
        @{
            Name        = $sourceNameLiteral
            Path        = $sourcePathLiteral
            Destination = $sourceNameLiteral
            ExcludeDirectories = @(
                $recycleBinLiteral
                $systemVolumeInformationLiteral
            )
            ExcludeFiles = @('*.tmp', '*.lock')
        }
"@
}
$configurationText = @"
@{
    SchemaVersion = 1
    MachineName   = ''
    StoreRoot     = $storeRootLiteral
    PayloadRoot   = $destinationRootLiteral
    Sources = @(
$($sourceConfigurationEntries -join [Environment]::NewLine)
    )
    Copy = @{
        RetryCount  = 1
        WaitSeconds = 1
        ThreadCount = $threadCount
    }
    Verification = @{ HashAlgorithm = 'None' }
    Retention = @{
        Daily = 14; Weekly = 8; Monthly = 24; Yearly = 0; Archive = 0
    }
}
"@

try {
    [IO.File]::WriteAllText($configurationPath, $configurationText, [Text.UTF8Encoding]::new($false))
    Import-Module $modulePath -Force

    $validation = Test-VmVolumeConfiguration -Path $configurationPath -PassThru
    if (-not $validation.IsValid) {
        throw "Generated configuration is invalid: $($validation.Errors -join '; ')"
    }

    if (-not $whatIf) {
        $null = Initialize-VmVolumeStore -ConfigurationPath $configurationPath
    }

    if ($runType -eq 'Archive') {
        New-VmArchivePoint `
            -ConfigurationPath $configurationPath `
            -Name $archiveName `
            -Reason $archiveReason `
            -Force:$force `
            -Resume:$resume `
            -WhatIf:$whatIf
    }
    else {
        New-VmBackupRun `
            -ConfigurationPath $configurationPath `
            -RunType $runType `
            -Force:$force `
            -Resume:$resume `
            -WhatIf:$whatIf
    }
}
finally {
    Remove-Item -LiteralPath $configurationPath -Force -ErrorAction SilentlyContinue
}
