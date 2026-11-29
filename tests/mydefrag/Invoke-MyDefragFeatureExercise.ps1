# Parser-only feature exercise for the installed MyDefrag engine.

[CmdletBinding(SupportsShouldProcess = $true, ConfirmImpact = 'Low')]
param(
    [switch]$Execute,

    [string]$MyDefragPath,

    [ValidateRange(5, 120)]
    [int]$TimeoutSeconds = 20,

    [switch]$KeepArtifacts
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Get-MyDefragFeatureCatalog {
    return [ordered]@{
        ScriptLanguage = @(
            'block comment', 'slash comment', 'REM comment', 'hash comment',
            'dash comment', 'include preprocessing', 'command-line macro',
            'Description', 'MaxRunTime', 'ExcludeVolumes', 'ExcludeFiles',
            'VolumeSelect/VolumeActions/VolumeEnd',
            'FileSelect/FileActions/FileEnd', 'SetVariable', 'SetFileColor'
        )
        VolumePredicates = @(
            'All', 'Mounted', 'Writable', 'Removable', 'Fixed', 'Remote',
            'Cdrom', 'Ramdisk', 'Name', 'Label', 'Size', 'FragmentCount',
            'FragmentSize', 'CheckVolume', 'CommandlineVolumes',
            'NumberBetween', 'FileSystemType'
        )
        VolumeActions = @(
            'ReclaimNtfsReservedAreas', 'MakeGap', 'MakeGap DoNotVacate',
            'DismountVolume', 'DeleteJournal'
        )
        FilePredicates = @(
            'All', 'FileName', 'DirectoryName', 'DirectoryPath', 'FullPath',
            'Size', 'Fragmented', 'FragmentCount', 'AverageFragmentSize',
            'LargestFragmentSize', 'SmallestFragmentSize', 'LastAccess',
            'LastAccessEnabled', 'LastChange', 'CreationDate',
            'ImportListFromBootOptimize', 'ImportListFromFile',
            'ImportListFromProgramHints', 'Largest', 'Smallest', 'Archive',
            'Compressed', 'Directory', 'Encrypted', 'Hidden',
            'NotToBeIndexed', 'Offline', 'Readonly', 'Sparse', 'System',
            'Temporary', 'Virtual', 'Unmovable', 'SelectNtfsSystemFiles',
            'FileLocation BeginOfFile', 'FileLocation EndOfFile',
            'FileLocation EntireFile', 'FileLocation AnyPart',
            'FileLocation AnyCompleteFragment'
        )
        FileActions = @(
            'Defragment', 'Defragment Fast', 'Defragment ChunkSize',
            'FastFill', 'FastFill WithShuffling', 'MoveDownFill',
            'MoveToEndOfDisk', 'MoveUpToZone', 'ForcedFill', 'SortByName',
            'SortBySize', 'SortByLastAccess', 'SortByLastChange',
            'SortByCreationDate', 'SortByNewestDate',
            'SortByImportSequence', 'PlaceNtfsSystemFiles', 'AddGap',
            'AddGap DoNotVacate'
        )
        Settings = @(
            'Message', 'Language', 'Title', 'WindowSize', 'DiskmapFlip',
            'StatusBar', 'ZoomLevel', 'SetColor', 'Slowdown', 'Pause',
            'WhenFinished', 'OtherInstances', 'RunScript', 'RunProgram',
            'BatteryPower', 'SetScreenSaver', 'SetScreenPowerSaver',
            'FileMoveChunkSize', 'Debug', 'SetStatisticsWindowText',
            'WriteLogfile', 'AppendLogfile',
            'IgnoreWrapAroundFragmentation', 'ProcessPriority',
            'ExitIfTimeout', 'RememberUnmovables', 'SetVariable number',
            'SetVariable string'
        )
        ExpressionsAndEnums = @(
            'or', '|', '||', 'and', '&', '&&', 'not', 'yes/no',
            'RoundDown', 'RoundUp', 'Minimum', 'Maximum',
            'addition/subtraction', 'multiplication/division/modulo',
            'decimal exponent', 'binary and decimal size suffixes',
            'absolute slash date', 'absolute dash date', 'clock time ago',
            'relative date/time ago', 'now', 'NTFS/FAT family',
            'ascending/descending', 'SkipBlock', 'file color states'
        )
    }
}

function Get-MyDefragFeatureSummary {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Mode,

        [string]$ExecutablePath,

        [bool]$ExecuteRequested,

        [bool]$EngineLaunched = $false,

        [bool]$ParserReachedSentinel = $false
    )

    $catalog = Get-MyDefragFeatureCatalog
    $familySummary = @()
    $featureCount = 0
    foreach ($familyName in $catalog.Keys) {
        $features = @($catalog[$familyName])
        $featureCount += $features.Count
        $familySummary += [PSCustomObject]@{
            Name = $familyName
            Count = $features.Count
            Features = $features
        }
    }

    return [PSCustomObject]@{
        Mode = $Mode
        ExecuteRequested = $ExecuteRequested
        EngineLaunched = $EngineLaunched
        ParserReachedSentinel = $ParserReachedSentinel
        DiskActionsExecuted = $false
        ExecutablePath = $ExecutablePath
        FeatureCount = $featureCount
        FeatureFamilies = $familySummary
        SafetyBoundary = 'MyDefrag must report the intentional final syntax error during its whole-script pre-run check; no parsed action is allowed to execute.'
    }
}

function Resolve-MyDefragExecutable {
    param(
        [string]$ExplicitPath
    )

    $candidates = New-Object System.Collections.Generic.List[string]
    if (-not [string]::IsNullOrWhiteSpace($ExplicitPath)) {
        $candidates.Add($ExplicitPath)
    }

    $command = Get-Command MyDefrag.exe -ErrorAction SilentlyContinue
    if ($command) {
        $candidates.Add($command.Source)
    }

    foreach ($programFilesRoot in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if (-not [string]::IsNullOrWhiteSpace($programFilesRoot)) {
            $candidates.Add((Join-Path $programFilesRoot 'MyDefrag v4.3.1\MyDefrag.exe'))
        }
    }

    $association = Get-ItemProperty `
        -Path 'Registry::HKEY_CLASSES_ROOT\MyDefrag v4.3.1\shell\open\command' `
        -ErrorAction SilentlyContinue
    if ($association) {
        $openCommand = [string]$association.'(default)'
        if ($openCommand -match '^"([^"]+MyDefrag\.exe)"') {
            $candidates.Add($Matches[1])
        }
    }

    foreach ($candidate in ($candidates | Select-Object -Unique)) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return (Get-Item -LiteralPath $candidate).FullName
        }
    }

    return $null
}

function Write-AsciiFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    [System.IO.File]::WriteAllBytes(
        $Path,
        [System.Text.Encoding]::ASCII.GetBytes($Text))
}

function Read-AllTextShared {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $stream = New-Object System.IO.FileStream(
        $Path,
        [System.IO.FileMode]::Open,
        [System.IO.FileAccess]::Read,
        [System.IO.FileShare]::ReadWrite)
    try {
        $reader = New-Object System.IO.StreamReader($stream)
        try {
            return $reader.ReadToEnd()
        } finally {
            $reader.Dispose()
        }
    } finally {
        $stream.Dispose()
    }
}

function Get-MyDefragExerciseLines {
    $body = @'
/* Feature exercise block comment. */
// Feature exercise slash comment.
REM Feature exercise REM comment.
# Feature exercise hash comment.
-- Feature exercise dash comment.
!include "FeatureExercise.Include.MyDc"!
Description("!CoverageMacro!")
MaxRunTime(1 SECOND)
SetVariable(CoverageNumber, 8)
SetVariable(CoverageText, "parser-probe")
SetVariable(CoverageArithmetic, RoundDown((1 + 2 - 1) * 3 / 2 % 7, 1))
SetVariable(CoverageRoundUp, RoundUp(1.5e+2, 1))
SetVariable(CoverageMinMax, Minimum(1K, 2 Ki, 3 M) + Maximum(4 Mi, 5 G, 6 Gi))
ExcludeVolumes(Name("__MYDEFRAG_FEATURE_EXERCISE_NEVER_MATCH_A__") or Name("__MYDEFRAG_FEATURE_EXERCISE_NEVER_MATCH_B__") | Name("__MYDEFRAG_FEATURE_EXERCISE_NEVER_MATCH_C__") || Name("__MYDEFRAG_FEATURE_EXERCISE_NEVER_MATCH_D__"))
ExcludeFiles(FileName("__MYDEFRAG_FEATURE_EXERCISE_NEVER_MATCH_A__") and FileName("__MYDEFRAG_FEATURE_EXERCISE_NEVER_MATCH_B__") & FileName("__MYDEFRAG_FEATURE_EXERCISE_NEVER_MATCH_C__") && FileName("__MYDEFRAG_FEATURE_EXERCISE_NEVER_MATCH_D__"))
SetFileColor(Fragmented or Movable or Selected or Processed or All, 1, 2, 3)

VolumeSelect
  (All and not (All)) and
  (
    Mounted(yes) or Writable(no) or Removable(yes) or Fixed(no) or
    Remote(yes) or Cdrom(no) or Ramdisk(yes) or
    Name("__MYDEFRAG_FEATURE_EXERCISE_NEVER_MATCH__") or
    Label("__MYDEFRAG_FEATURE_EXERCISE_NEVER_MATCH__") or
    Size(0, 1 Mi) or FragmentCount(0, 1) or FragmentSize(0, 1 Mi) or
    CheckVolume or CommandlineVolumes() or NumberBetween(1, 0, 2) or
    FileSystemType(NTFS) or FileSystemType(FAT) or FileSystemType(FAT12) or
    FileSystemType(FAT16) or FileSystemType(FAT32)
  )
VolumeActions
  ReclaimNtfsReservedAreas(Slowdown(100))
  MakeGap(1 Mi)
  MakeGap(1 Mi, DoNotVacate)
  DismountVolume()
  DeleteJournal()
  SetFileColor(All, Fragmented or Movable or Selected or Processed or All, 4, 5, 6)

  FileSelect
    (All and not (All)) and
    (
      FileName("*.feature-exercise") or DirectoryName("feature-exercise") or
      DirectoryPath("*\\feature-exercise") or FullPath("*\\feature-exercise", "*") or
      Size(0, 1 Mi) or Fragmented(yes) or FragmentCount(0, 10) or
      AverageFragmentSize(0, 1 Mi) or LargestFragmentSize(0, 1 Mi) or
      SmallestFragmentSize(0, 1 Mi) or
      LastAccess(2000/1/1 0:0:0, now) or LastAccessEnabled(no) or
      LastChange(2000-1-1 0:0:0, 1 DAY AGO) or
      CreationDate(1:2:3 AGO, now) or
      ImportListFromBootOptimize() or
      ImportListFromFile("FeatureExercise.NeverRead.txt") or
      ImportListFromProgramHints("FeatureExercise.NeverRead.ini") or
      Largest(1) or Smallest(1) or Archive(yes) or Compressed(no) or
      Directory(yes) or Encrypted(no) or Hidden(yes) or
      NotToBeIndexed(no) or Offline(yes) or Readonly(no) or Sparse(yes) or
      System(no) or Temporary(yes) or Virtual(no) or Unmovable(yes) or
      SelectNtfsSystemFiles(no) or
      FileLocation(BeginOfFile, 0, 1 Mi) or
      FileLocation(EndOfFile, 0, 1 Mi) or
      FileLocation(EntireFile, 0, 1 Mi) or
      FileLocation(AnyPart, 0, 1 Mi) or
      FileLocation(AnyCompleteFragment, 0, 1 Mi)
    )
  FileActions
    Defragment()
    Defragment(Fast)
    Defragment(ChunkSize(1 Mi))
    FastFill()
    FastFill(WithShuffling)
    MoveDownFill()
    MoveToEndOfDisk()
    MoveUpToZone()
    ForcedFill()
    SortByName(Ascending)
    SortBySize(Descending SkipBlock(1 Mi, 2 Mi))
    SortByLastAccess(Ascending)
    SortByLastChange(Descending)
    SortByCreationDate(Ascending)
    SortByNewestDate(Descending)
    SortByImportSequence(Ascending)
    PlaceNtfsSystemFiles(Ascending SkipBlock(1 Mi, 2 Mi), 1 Mi)
    AddGap(1 Mi)
    AddGap(1 Mi, DoNotVacate)
  FileEnd
VolumeEnd

Message("Feature exercise", "This message must never be displayed")
Language("English")
Title("MyDefrag parser-only feature exercise")
WindowSize(fixed)
WindowSize(minimized)
WindowSize(maximized)
WindowSize(invisible)
WindowSize(restore)
DiskmapFlip(yes)
DiskmapFlip(no)
StatusBar(All)
StatusBar(Status Path MouseOver)
ZoomLevel(1)
SetColor(Empty, 1, 2, 3)
SetColor(Allocated, 4, 5, 6)
SetColor(BusyRead, 7, 8, 9)
SetColor(BusyWrite, 10, 11, 12)
SetColor(Text, 13, 14, 15)
Slowdown(100)
Pause(1 SECOND)
WhenFinished(Wait)
WhenFinished(Exit)
WhenFinished(Shutdown WarnUsers)
WhenFinished(Shutdown Reboot Forced)
WhenFinished(Hibernate Forced)
WhenFinished(Standby Forced)
OtherInstances(ask)
OtherInstances(allow)
OtherInstances(exit)
OtherInstances(kill)
RunScript("FeatureExercise.Child.MyD")
RunProgram("cmd.exe", "/c", "exit 0")
BatteryPower(ask)
BatteryPower(allow)
BatteryPower(exit)
SetScreenSaver(off)
SetScreenSaver(reset)
SetScreenPowerSaver(off)
SetScreenPowerSaver(reset)
FileMoveChunkSize(1 Mi)
Debug(3)
SetStatisticsWindowText("parser-only")
WriteLogfile("FeatureExercise.log", "parser-only")
AppendLogfile("FeatureExercise.log", "parser-only")
IgnoreWrapAroundFragmentation(yes)
IgnoreWrapAroundFragmentation(no)
ProcessPriority(Normal)
ProcessPriority(BelowNormal)
ProcessPriority(Low)
ProcessPriority(AboveNormal)
ProcessPriority(High)
ProcessPriority(Background)
ExitIfTimeout(1)
RememberUnmovables(yes)
RememberUnmovables(no)
'@

    return @($body -split "`r?`n")
}

function Assert-SafeTemporaryExercisePath {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $temporaryRoot = [System.IO.Path]::GetFullPath([System.IO.Path]::GetTempPath()).TrimEnd('\') + '\'
    $resolvedPath = [System.IO.Path]::GetFullPath($Path)
    $leafName = Split-Path -Leaf $resolvedPath
    if (-not $resolvedPath.StartsWith($temporaryRoot, [StringComparison]::OrdinalIgnoreCase) -or
        $leafName -notlike 'MyDefragFeatureExercise-*') {
        throw "Refusing to clean an unexpected feature-exercise path: $resolvedPath"
    }
}

function Invoke-MyDefragParserExercise {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExecutablePath,

        [Parameter(Mandatory = $true)]
        [int]$ProbeTimeoutSeconds,

        [switch]$RetainArtifacts
    )

    $existing = @(Get-Process -Name MyDefrag -ErrorAction SilentlyContinue)
    if ($existing.Count -gt 0) {
        throw "MyDefrag is already running (PID $($existing.Id -join ', ')). Close it before running the feature exercise."
    }

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'The MyDefrag parser exercise requires an elevated PowerShell session because MyDefrag.exe requests administrator privileges.'
    }

    $caseRoot = Join-Path ([System.IO.Path]::GetTempPath()) ("MyDefragFeatureExercise-{0}" -f [Guid]::NewGuid().ToString('N'))
    Assert-SafeTemporaryExercisePath -Path $caseRoot
    [void](New-Item -ItemType Directory -Path $caseRoot)

    $entryPath = Join-Path $caseRoot 'FeatureExercise.MyD'
    $includePath = Join-Path $caseRoot 'FeatureExercise.Include.MyDc'
    $childPath = Join-Path $caseRoot 'FeatureExercise.Child.MyD'
    $debugLogPath = Join-Path $caseRoot 'MyDefrag.debuglog'
    $sentinel = 'ThisIsTheIntentionalMyDefragFeatureExerciseStop()'
    $exerciseLines = @(Get-MyDefragExerciseLines)
    $sentinelLine = $exerciseLines.Count + 1
    $entryText = (@($exerciseLines) + $sentinel + '') -join "`r`n"

    Write-AsciiFile -Path $includePath -Text "SetVariable(IncludedCoverage, 1)`r`n"
    Write-AsciiFile -Path $childPath -Text "Description(`"Feature exercise child script`")`r`n"
    Write-AsciiFile -Path $entryPath -Text $entryText

    $process = $null
    $processId = $null
    $logText = ''
    $completed = $false
    $result = $null
    try {
        $startInfo = New-Object System.Diagnostics.ProcessStartInfo
        $startInfo.FileName = $ExecutablePath
        $startInfo.Arguments = '-d 3 -r "{0}" -m CoverageMacro=parser-probe' -f $entryPath
        $startInfo.WorkingDirectory = $caseRoot
        $startInfo.UseShellExecute = $false
        $process = [System.Diagnostics.Process]::Start($startInfo)
        $processId = $process.Id

        $deadline = [DateTime]::UtcNow.AddSeconds($ProbeTimeoutSeconds)
        do {
            Start-Sleep -Milliseconds 100
            if (Test-Path -LiteralPath $debugLogPath -PathType Leaf) {
                $logText = Read-AllTextShared -Path $debugLogPath
                if ($logText -match 'Syntax error in script') {
                    break
                }
            }
        } while ([DateTime]::UtcNow -lt $deadline -and -not $process.HasExited)

        if (Test-Path -LiteralPath $debugLogPath -PathType Leaf) {
            $logText = Read-AllTextShared -Path $debugLogPath
        }

        $entryNamePattern = [regex]::Escape((Split-Path -Leaf $entryPath))
        $sentinelPattern = "Syntax error in script '[^']*$entryNamePattern' at line $sentinelLine column [0-9]+\."
        if ($logText -notmatch $sentinelPattern) {
            $exitDetail = if ($process.HasExited) {
                " It exited with code $($process.ExitCode)."
            } else {
                ''
            }
            throw "MyDefrag did not reach the intentional syntax-error sentinel on expanded line $sentinelLine within $ProbeTimeoutSeconds seconds.$exitDetail Artifacts were retained at '$caseRoot'."
        }
        if ($logText -notmatch "(?m)^\s*$sentinelLine\.\s+$([regex]::Escape($sentinel))\r?$") {
            throw "MyDefrag reported the sentinel line but did not render the expected sentinel text. Artifacts were retained at '$caseRoot'."
        }

        $summary = Get-MyDefragFeatureSummary `
            -Mode 'ParserProbe' `
            -ExecutablePath $ExecutablePath `
            -ExecuteRequested $true `
            -EngineLaunched $true `
            -ParserReachedSentinel $true
        $summary | Add-Member -NotePropertyName SentinelLine -NotePropertyValue $sentinelLine
        $summary | Add-Member -NotePropertyName ArtifactsRetained -NotePropertyValue ([bool]$RetainArtifacts)
        $summary | Add-Member -NotePropertyName ArtifactRoot -NotePropertyValue $(if ($RetainArtifacts) { $caseRoot } else { $null })
        $summary | Add-Member -NotePropertyName DebugLogExcerpt -NotePropertyValue (($logText -split "`r?`n" | Select-Object -Last 12) -join [Environment]::NewLine)
        $result = $summary
        $completed = $true
    } finally {
        if ($process -and -not $process.HasExited -and $processId) {
            Stop-Process -Id $processId -Force -ErrorAction SilentlyContinue
            [void]$process.WaitForExit(5000)
        }
        if ($process) {
            $process.Dispose()
        }

        if ($completed -and -not $RetainArtifacts) {
            Assert-SafeTemporaryExercisePath -Path $caseRoot
            Remove-Item -LiteralPath $caseRoot -Recurse -Force
        }
    }

    return $result
}

$resolvedExecutable = Resolve-MyDefragExecutable -ExplicitPath $MyDefragPath
if (-not $Execute) {
    Get-MyDefragFeatureSummary `
        -Mode 'Inventory' `
        -ExecutablePath $resolvedExecutable `
        -ExecuteRequested $false
    return
}

$target = if ($resolvedExecutable) { $resolvedExecutable } else { 'installed MyDefrag.exe' }
$approved = $PSCmdlet.ShouldProcess(
    $target,
    'Launch the parser-only feature exercise; the intentional syntax error prevents all disk actions')
if (-not $approved) {
    $mode = if ($WhatIfPreference) { 'WhatIf' } else { 'NotExecuted' }
    Get-MyDefragFeatureSummary `
        -Mode $mode `
        -ExecutablePath $resolvedExecutable `
        -ExecuteRequested $true
    return
}

if (-not $resolvedExecutable) {
    throw 'An installed MyDefrag.exe was not found in PATH, the standard install folders, or the MyDefrag v4.3.1 file association.'
}

Invoke-MyDefragParserExercise `
    -ExecutablePath $resolvedExecutable `
    -ProbeTimeoutSeconds $TimeoutSeconds `
    -RetainArtifacts:$KeepArtifacts
