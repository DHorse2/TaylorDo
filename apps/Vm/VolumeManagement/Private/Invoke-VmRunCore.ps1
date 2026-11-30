function Invoke-VmRunCore {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Configuration,

        [Parameter(Mandatory)]
        [ValidateSet('Daily', 'Weekly', 'Monthly', 'Yearly', 'Archive')]
        [string] $RunType,

        [string] $Name,

        [string] $Reason,

        [datetime] $Date = (Get-Date),

        [switch] $Force,

        [switch] $Resume
    )

    if ($Force -and $Resume) {
        throw 'Force and Resume cannot be used together.'
    }

    $configuredPayloadRoot = if ($Configuration.PayloadRoot) { $Configuration.PayloadRoot } else { $Configuration.StoreRoot }
    $payloadRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath([string]$configuredPayloadRoot)
    $sourceNames = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    $destinationNames = [Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($source in $Configuration.Sources) {
        $sourceName = ConvertTo-VmSafeName -Name ([string]$source.Name)
        $destinationName = if ($source.Destination) { ConvertTo-VmSafeName -Name ([string]$source.Destination) } else { $sourceName }
        if (-not $sourceNames.Add($sourceName) -or -not $destinationNames.Add($destinationName)) {
            throw "Duplicate backup source or destination name: '$sourceName' -> '$destinationName'"
        }
    }

    $orchestrationLogPath = Get-VmOrchestrationLogPath -Configuration $Configuration
    $runIdentity = Get-VmRunIdentity -Configuration $Configuration
    Write-VmOrchestrationLog `
        -Path $orchestrationLogPath `
        -Message "Command source='$($runIdentity.Source)' destination='$($runIdentity.Destination)' runType=$RunType resume=$([bool]$Resume) force=$([bool]$Force) name='$Name'"

    if ($Resume) {
        try {
            $lastRunState = Get-VmLastRunState `
                -Configuration $Configuration `
                -RunType $RunType `
                -Name $Name
        }
        catch {
            Write-VmOrchestrationLog `
                -Path $orchestrationLogPath `
                -Level ERROR `
                -Message "Resume resolution failed: $($_.Exception.Message)"
            throw
        }
        $Date = [datetime]::Parse(
            [string]$lastRunState.date,
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::RoundtripKind
        )
        if ($RunType -eq 'Archive') {
            $Name = [string]$lastRunState.name
        }
        Write-VmOrchestrationLog `
            -Path $orchestrationLogPath `
            -RunId ([string]$lastRunState.runId) `
            -Message "Resume resolved originalDate='$($lastRunState.date)' creatingPath='$($lastRunState.creatingPath)'"
    }

    $finalPath = Get-VmRunPath -Configuration $Configuration -RunType $RunType -Date $Date -Name $Name
    $creatingPath = "$finalPath.creating"

    if ($Resume -and (Test-Path -LiteralPath $finalPath)) {
        throw "The run is already complete and cannot be resumed: $finalPath"
    }

    if ($Resume -and -not (Test-Path -LiteralPath $creatingPath -PathType Container)) {
        throw "No incomplete run is available to resume: $creatingPath"
    }

    if ((Test-Path -LiteralPath $finalPath) -and -not $Force) {
        throw "A completed run already exists: $finalPath"
    }

    if ((Test-Path -LiteralPath $creatingPath) -and -not $Resume) {
        if (-not $Force) {
            throw "An incomplete run already exists: $creatingPath"
        }
        Remove-VmRunPayload -RunPath $creatingPath -Configuration $Configuration
        Remove-Item -LiteralPath $creatingPath -Recurse -Force
    }

    if ((Test-Path -LiteralPath $finalPath) -and $Force) {
        Remove-VmRunPayload -RunPath $finalPath -Configuration $Configuration
        Remove-Item -LiteralPath $finalPath -Recurse -Force
    }

    $dataRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath((Join-Path $creatingPath 'Data'))
    $finalDataRoot = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath((Join-Path $finalPath 'Data'))
    $logRoot = Join-Path $creatingPath 'Logs'
    $backlinkName = '$Back.lnk'
    $legacyResume = $false

    if ($Resume) {
        $metadataPath = Join-Path $creatingPath 'Run.json'
        if (-not (Test-Path -LiteralPath $metadataPath -PathType Leaf)) {
            throw "The incomplete run has no restart metadata: $metadataPath"
        }
        $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json
        $legacyResume = $metadata.schemaVersion -eq 1
        $metadata.status = 'Copying'
        $metadata.completed = $null
        if ($metadata.PSObject.Properties['processId']) {
            $metadata.processId = $PID
        }
        else {
            $metadata | Add-Member -NotePropertyName processId -NotePropertyValue $PID
        }
        $metadata.errors = @()
        Write-Host "Resuming incomplete run without allocating a new payload: $creatingPath"
    }
    else {
        $null = New-Item -ItemType Directory -Path $creatingPath -Force
        $metadata = [ordered]@{
            schemaVersion = 2
            payloadRoot   = $payloadRoot
            runId         = [guid]::NewGuid().ToString()
            processId     = $PID
            runType       = $RunType
            name          = $Name
            reason        = $Reason
            machine       = if ($Configuration.MachineName) { $Configuration.MachineName } else { $env:COMPUTERNAME }
            started       = (Get-Date).ToString('o')
            completed     = $null
            status        = 'Copying'
            sources       = @()
            errors        = @()
        }
    }

    $null = New-Item -ItemType Directory -Path $dataRoot -Force
    $null = New-Item -ItemType Directory -Path $logRoot -Force

    $metadataPath = Join-Path $creatingPath 'Run.json'
    Write-VmJsonFile -InputObject $metadata -Path $metadataPath
    Write-VmOrchestrationLog `
        -Path $orchestrationLogPath `
        -RunId ([string]$metadata.runId) `
        -Message "Run selected type=$RunType originalDate='$($Date.ToString('o'))' creatingPath='$creatingPath'"

    try {
        if ($legacyResume) {
            foreach ($sourceMetadata in $metadata.sources) {
                $legacyBacklinkPath = Join-Path ([string]$sourceMetadata.payload) $backlinkName
                if (Get-Item -LiteralPath $legacyBacklinkPath -Force -ErrorAction SilentlyContinue) {
                    throw "Legacy payload already contains the reserved shortcut name: $legacyBacklinkPath"
                }
            }
        }

        [int64]$volumeUsedBytes = 0
        foreach ($configuredSource in $Configuration.Sources) {
            $sourceSizeArguments = @{
                Path               = [string]$configuredSource.Path
                ExcludeDirectories = @($configuredSource.ExcludeDirectories)
                ExcludeFiles       = @($configuredSource.ExcludeFiles)
                ExcludeRootEntry   = $backlinkName
            }
            $volumeUsedBytes += Get-VmSourceUsedBytes @sourceSizeArguments
        }
        Write-Host ("Mode: {0} | Name: {1} | Source: {2} | Destination: {3} | Volume used: {4}" -f `
            $RunType, `
            $(if ([string]::IsNullOrWhiteSpace($Name)) { '-' } else { $Name }), `
            $runIdentity.Source, `
            $runIdentity.Destination, `
            (ConvertTo-VmByteSize $volumeUsedBytes))
        $savedProgress = if ($metadata -is [Collections.IDictionary]) {
            $metadata['progress']
        } elseif ($metadata.PSObject.Properties['progress']) {
            $metadata.progress
        }
        [int64]$completedBytes = if ($savedProgress) { $savedProgress.completedBytes } else { 0 }
        [int]$completedRootJobs = if ($savedProgress) { $savedProgress.completedRootJobs } else { 0 }
        [int64]$copiedBytes = if ($savedProgress -and $savedProgress.PSObject.Properties['copiedBytes']) {
            $savedProgress.copiedBytes
        } else {
            0
        }
        [double]$activeCopySeconds = if (
            $savedProgress -and
            $savedProgress.PSObject.Properties['activeCopySeconds']
        ) {
            $savedProgress.activeCopySeconds
        } else {
            0
        }
        [int]$resumeCompletedRootJobs = if ($Resume) { $completedRootJobs } else { 0 }
        [string[]]$completedRoots = @()
        if (
            $savedProgress -and
            $savedProgress.PSObject.Properties['completedRoots']
        ) {
            $completedRoots = @($savedProgress.completedRoots)
        }
        [object[]]$completedRootDetails = @()
        if (
            $savedProgress -and
            $savedProgress.PSObject.Properties['completedRootDetails']
        ) {
            $completedRootDetails = @($savedProgress.completedRootDetails)
        }

        foreach ($source in $Configuration.Sources) {
            $sourceName = ConvertTo-VmSafeName -Name ([string]$source.Name)
            $sourcePath = [string]$source.Path
            $rootFilesKey = '[root files] {0}' -f $sourceName
            $rootFilesLabel = '[root files] Source: {0}' -f $sourcePath
            $destinationName = if ($source.Destination) {
                ConvertTo-VmSafeName -Name ([string]$source.Destination)
            } else {
                $sourceName
            }

            $sourceBacklinkPath = Join-Path $sourcePath $backlinkName
            $logPath = Join-Path $logRoot "$sourceName.robocopy.log"
            $sourceMetadata = @($metadata.sources | Where-Object { $_.name -eq $sourceName }) | Select-Object -First 1

            if ($sourceMetadata) {
                $payloadPath = [string]$sourceMetadata.payload
                if (-not (Test-Path -LiteralPath $payloadPath -PathType Container)) {
                    throw "The payload recorded for resume is missing: $payloadPath"
                }
                $expectedPayloadParent = $payloadRoot.TrimEnd('\')
                $actualPayloadPath = [IO.Path]::GetFullPath($payloadPath)
                if (
                    [IO.Path]::GetDirectoryName($actualPayloadPath).TrimEnd('\') -ne $expectedPayloadParent -or
                    [IO.Path]::GetFileName($actualPayloadPath) -notmatch '^\d+$'
                ) {
                    throw "Refusing to resume an unexpected payload path: $actualPayloadPath"
                }
                $payload = Get-Item -LiteralPath $payloadPath -Force
                if ($payload.Attributes -band [IO.FileAttributes]::ReparsePoint) {
                    throw "Refusing to resume through a reparse point: $payloadPath"
                }
                Write-Host "Reusing numbered payload $($payload.FullName)"
            }
            else {
                $payload = New-VmPayloadDirectory -Configuration $Configuration
                $sourceMetadata = [ordered]@{
                    name        = $sourceName
                    source      = [string]$source.Path
                    destination = $destinationName
                    payload     = $payload.FullName
                    exitCode    = $null
                    result      = 'Copying'
                }
                $metadata.sources += $sourceMetadata
            }

            $sourceMetadata.exitCode = $null
            $sourceMetadata.result = 'Copying'
            Write-VmJsonFile -InputObject $metadata -Path (Join-Path $creatingPath 'Run.json')
            $null = Set-VmLastRunState `
                -Configuration $Configuration `
                -RunType $RunType `
                -Date $Date `
                -Name $Name `
                -RunPath $finalPath `
                -RunId ([string]$metadata.runId) `
                -Sources @($metadata.sources)

            $excludedDirectoryPaths = @($source.ExcludeDirectories | ForEach-Object {
                [IO.Path]::GetFullPath([string]$_).TrimEnd('\')
            })
            $rootDirectories = @(Get-ChildItem -LiteralPath $sourcePath -Directory -Force | Where-Object {
                -not ($_.Attributes -band [IO.FileAttributes]::ReparsePoint) -and
                $_.Name -ne $backlinkName -and
                $excludedDirectoryPaths -notcontains $_.FullName.TrimEnd('\')
            } | Sort-Object Name)
            $totalRootJobs = $rootDirectories.Count + 1
            if ($Resume -and $completedRoots.Count -eq 0 -and $resumeCompletedRootJobs -gt 0) {
                $completedRoots = @($rootFilesKey)
                $completedRoots += @(
                    $rootDirectories |
                        Select-Object -First ([Math]::Max(0, $resumeCompletedRootJobs - 1)) |
                        ForEach-Object { $_.Name }
                )
            }
            if ($Resume -and $completedRootDetails.Count -eq 0) {
                $completedRootDetails = @(
                    Get-VmLegacyCompletedRootDetails `
                        -Path $orchestrationLogPath `
                        -RunId ([string]$metadata.runId) `
                        -SourcePath $sourcePath
                )
            }
            $copyResult = [pscustomobject]@{ ExitCode = 0; Meaning = 'No files copied' }
            $rootSizeArguments = @{
                Path               = $sourcePath
                ExcludeDirectories = @($source.ExcludeDirectories)
                ExcludeFiles       = @($source.ExcludeFiles)
                ExcludeRootEntry   = $backlinkName
                RootOnly           = $true
            }
            [int64]$rootExpectedBytes = Get-VmSourceUsedBytes @rootSizeArguments
            $rootExistingSizeArguments = @{
                Path         = $payload.FullName
                ExcludeFiles = @($source.ExcludeFiles)
                ExcludeRootEntry = $backlinkName
                RootOnly     = $true
            }
            [int64]$rootExistingBytes = Get-VmSourceUsedBytes @rootExistingSizeArguments

            Write-Host $rootFilesLabel
            if ($Resume -and $completedRoots -contains $rootFilesKey) {
                $rootDetail = @($completedRootDetails | Where-Object { $_.name -eq $rootFilesKey }) |
                    Select-Object -First 1
                if ($rootDetail) {
                    Write-Host ("{0} retained: {1} - {2} | total {3} ({4:N2}%) | avg folder {5} | avg total {6}" -f `
                        ([datetime]$rootDetail.completedAt).ToString('HH:mm'), `
                        $rootFilesLabel, `
                        (ConvertTo-VmByteSize $rootDetail.bytes), `
                        (ConvertTo-VmByteSize $rootDetail.completedBytes), `
                        $rootDetail.percentComplete, `
                        (ConvertTo-VmByteRate $rootDetail.folderAverageBytesPerSecond 1), `
                        (ConvertTo-VmByteRate $rootDetail.totalAverageBytesPerSecond 1))
                }
                else {
                    Write-Host ("{0} retained: {1} (completion details unavailable) | avg folder unavailable | avg total unavailable" -f `
                        (Get-Date).ToString('HH:mm'), $rootFilesLabel)
                }
                Write-VmOrchestrationLog `
                    -Path $orchestrationLogPath `
                    -RunId ([string]$metadata.runId) `
                    -Message 'Root-files job retained without rescan because it completed before interruption'
            }
            else {
                Write-VmOrchestrationLog `
                    -Path $orchestrationLogPath `
                    -RunId ([string]$metadata.runId) `
                    -Message "Root-files job started source='$sourcePath' payload='$($payload.FullName)'"
                $rootTimer = [Diagnostics.Stopwatch]::StartNew()
                $copyResult = Invoke-VmRobocopy `
                    -Source $sourcePath `
                    -Destination $payload.FullName `
                    -LogPath $logPath `
                    -ExcludeDirectories (@($source.ExcludeDirectories) + $sourceBacklinkPath) `
                    -ExcludeFiles (@($source.ExcludeFiles) + $sourceBacklinkPath) `
                    -RetryCount ([int]$Configuration.Copy.RetryCount) `
                    -WaitSeconds ([int]$Configuration.Copy.WaitSeconds) `
                    -ThreadCount ([int]$Configuration.Copy.ThreadCount) `
                    -RootOnly `
                    -AppendLog:$Resume `
                    -Activity 'Root-level files' `
                    -ExpectedBytes $rootExpectedBytes `
                    -InitialCompletedBytes $rootExistingBytes `
                    -OrchestrationLogPath $orchestrationLogPath `
                    -RunId ([string]$metadata.runId)
                $rootTimer.Stop()

                $completedBytes += [int64]$copyResult.TotalBytes
                $copiedBytes += [int64]$copyResult.CopiedBytes
                $activeCopySeconds += $rootTimer.Elapsed.TotalSeconds
                $completedRootJobs++
                $completedRoots += $rootFilesKey
                $rootPercent = if ($volumeUsedBytes -gt 0) {
                    [Math]::Min(100.0, [Math]::Round(($completedBytes * 100.0) / $volumeUsedBytes, 2))
                } else { 0 }
                $completedRootDetails += [pscustomobject]@{
                    name                       = $rootFilesKey
                    completedAt                = (Get-Date).ToString('o')
                    bytes                      = [int64]$copyResult.TotalBytes
                    completedBytes             = $completedBytes
                    volumeUsedBytes            = $volumeUsedBytes
                    percentComplete            = $rootPercent
                    activeCopySeconds          = $rootTimer.Elapsed.TotalSeconds
                    folderAverageBytesPerSecond = if ($rootTimer.Elapsed.TotalSeconds -gt 0) {
                        [double]$copyResult.CopiedBytes / $rootTimer.Elapsed.TotalSeconds
                    } else { 0 }
                    totalAverageBytesPerSecond = if ($activeCopySeconds -gt 0) {
                        [double]$copiedBytes / $activeCopySeconds
                    } else { 0 }
                }
                $rootPercent = Set-VmRunProgress `
                    -Metadata $metadata `
                    -VolumeUsedBytes $volumeUsedBytes `
                    -CompletedBytes $completedBytes `
                    -CompletedRootJobs $completedRootJobs `
                    -TotalRootJobs $totalRootJobs `
                    -LastCompletedRoot $rootFilesKey `
                    -CompletedRoots $completedRoots `
                    -CompletedRootDetails $completedRootDetails `
                    -CopiedBytes $copiedBytes `
                    -ActiveCopySeconds $activeCopySeconds `
                    -MetadataPath $metadataPath
                Write-Host ("{0} complete: {1} - {2} | total {3} ({4:N2}%) | avg folder {5} | avg total {6}" -f `
                    (Get-Date).ToString('HH:mm'), `
                    $rootFilesLabel, `
                    (ConvertTo-VmByteSize $copyResult.TotalBytes), `
                    (ConvertTo-VmByteSize $completedBytes), `
                    $rootPercent, `
                    (ConvertTo-VmByteRate $copyResult.CopiedBytes $rootTimer.Elapsed.TotalSeconds), `
                    (ConvertTo-VmByteRate $copiedBytes $activeCopySeconds))
            }

            for ($directoryIndex = 0; $directoryIndex -lt $rootDirectories.Count; $directoryIndex++) {
                $rootDirectory = $rootDirectories[$directoryIndex]
                $position = $directoryIndex + 1
                Write-Host ("[{0}/{1}] {2}" -f $position, $rootDirectories.Count, $rootDirectory.Name)
                if ($Resume -and $completedRoots -contains $rootDirectory.Name) {
                    $retainedDetail = @(
                        $completedRootDetails |
                            Where-Object { $_.name -eq $rootDirectory.Name }
                    ) | Select-Object -First 1
                    if ($retainedDetail) {
                        Write-Host ("{0} retained: {1} - {2} | total {3} ({4:N2}%) | avg folder {5} | avg total {6}" -f `
                            ([datetime]$retainedDetail.completedAt).ToString('HH:mm'), `
                            $rootDirectory.Name, `
                            (ConvertTo-VmByteSize $retainedDetail.bytes), `
                            (ConvertTo-VmByteSize $retainedDetail.completedBytes), `
                            $retainedDetail.percentComplete, `
                            (ConvertTo-VmByteRate $retainedDetail.folderAverageBytesPerSecond 1), `
                            (ConvertTo-VmByteRate $retainedDetail.totalAverageBytesPerSecond 1))
                    }
                    else {
                        Write-Host ("{0} retained: {1} (completion details unavailable) | avg folder unavailable | avg total unavailable" -f `
                            (Get-Date).ToString('HH:mm'), $rootDirectory.Name)
                    }
                    Write-VmOrchestrationLog `
                        -Path $orchestrationLogPath `
                        -RunId ([string]$metadata.runId) `
                        -Message ("Root-directory job {0}/{1} retained name='{2}' without rescan because it completed before interruption" -f `
                            $position, $rootDirectories.Count, $rootDirectory.Name)
                    continue
                }
                Write-VmOrchestrationLog `
                    -Path $orchestrationLogPath `
                    -RunId ([string]$metadata.runId) `
                    -Message ("Root-directory job {0}/{1} started name='{2}'" -f $position, $rootDirectories.Count, $rootDirectory.Name)
                $directoryDestination = Join-Path $payload.FullName $rootDirectory.Name
                $directorySizeArguments = @{
                    Path               = $rootDirectory.FullName
                    ExcludeDirectories = @($source.ExcludeDirectories)
                    ExcludeFiles       = @($source.ExcludeFiles)
                }
                [int64]$directoryExpectedBytes = Get-VmSourceUsedBytes @directorySizeArguments
                [int64]$directoryExistingBytes = 0
                if (Test-Path -LiteralPath $directoryDestination -PathType Container) {
                    $directoryExistingSizeArguments = @{
                        Path         = $directoryDestination
                        ExcludeFiles = @($source.ExcludeFiles)
                    }
                    $directoryExistingBytes = Get-VmSourceUsedBytes @directoryExistingSizeArguments
                }
                $directoryTimer = [Diagnostics.Stopwatch]::StartNew()
                $directoryResult = Invoke-VmRobocopy `
                    -Source $rootDirectory.FullName `
                    -Destination $directoryDestination `
                    -LogPath $logPath `
                    -ExcludeDirectories @($source.ExcludeDirectories) `
                    -ExcludeFiles @($source.ExcludeFiles) `
                    -RetryCount ([int]$Configuration.Copy.RetryCount) `
                    -WaitSeconds ([int]$Configuration.Copy.WaitSeconds) `
                    -ThreadCount ([int]$Configuration.Copy.ThreadCount) `
                    -AppendLog `
                    -Activity ("[{0}/{1}] {2}" -f $position, $rootDirectories.Count, $rootDirectory.Name) `
                    -ExpectedBytes $directoryExpectedBytes `
                    -InitialCompletedBytes $directoryExistingBytes `
                    -OrchestrationLogPath $orchestrationLogPath `
                    -RunId ([string]$metadata.runId)
                $directoryTimer.Stop()
                if ($directoryResult.ExitCode -gt $copyResult.ExitCode) {
                    $copyResult = $directoryResult
                }
                $completedBytes += [int64]$directoryResult.TotalBytes
                $copiedBytes += [int64]$directoryResult.CopiedBytes
                $activeCopySeconds += $directoryTimer.Elapsed.TotalSeconds
                $completedRootJobs++
                $completedRoots += $rootDirectory.Name
                $overallPercent = if ($volumeUsedBytes -gt 0) {
                    [Math]::Min(100.0, [Math]::Round(($completedBytes * 100.0) / $volumeUsedBytes, 2))
                } else { 0 }
                $completedRootDetails += [pscustomobject]@{
                    name                       = $rootDirectory.Name
                    completedAt                = (Get-Date).ToString('o')
                    bytes                      = [int64]$directoryResult.TotalBytes
                    completedBytes             = $completedBytes
                    volumeUsedBytes            = $volumeUsedBytes
                    percentComplete            = $overallPercent
                    activeCopySeconds          = $directoryTimer.Elapsed.TotalSeconds
                    folderAverageBytesPerSecond = if ($directoryTimer.Elapsed.TotalSeconds -gt 0) {
                        [double]$directoryResult.CopiedBytes / $directoryTimer.Elapsed.TotalSeconds
                    } else { 0 }
                    totalAverageBytesPerSecond = if ($activeCopySeconds -gt 0) {
                        [double]$copiedBytes / $activeCopySeconds
                    } else { 0 }
                }
                $overallPercent = Set-VmRunProgress `
                    -Metadata $metadata `
                    -VolumeUsedBytes $volumeUsedBytes `
                    -CompletedBytes $completedBytes `
                    -CompletedRootJobs $completedRootJobs `
                    -TotalRootJobs $totalRootJobs `
                    -LastCompletedRoot $rootDirectory.Name `
                    -CompletedRoots $completedRoots `
                    -CompletedRootDetails $completedRootDetails `
                    -CopiedBytes $copiedBytes `
                    -ActiveCopySeconds $activeCopySeconds `
                    -MetadataPath $metadataPath
                Write-Host ("{0} complete: {1} - {2} | total {3} ({4:N2}%) | avg folder {5} | avg total {6}" -f `
                    (Get-Date).ToString('HH:mm'), `
                    $rootDirectory.Name, `
                    (ConvertTo-VmByteSize $directoryResult.TotalBytes), `
                    (ConvertTo-VmByteSize $completedBytes), `
                    $overallPercent, `
                    (ConvertTo-VmByteRate $directoryResult.CopiedBytes $directoryTimer.Elapsed.TotalSeconds), `
                    (ConvertTo-VmByteRate $copiedBytes $activeCopySeconds))
                Write-VmOrchestrationLog `
                    -Path $orchestrationLogPath `
                    -RunId ([string]$metadata.runId) `
                    -Message ("Root-directory job {0}/{1} completed name='{2}' bytes={3} runningTotalBytes={4} volumeUsedBytes={5} percent={6:N2} exitCode={7}" -f `
                        $position, $rootDirectories.Count, $rootDirectory.Name, $directoryResult.TotalBytes, `
                        $completedBytes, $volumeUsedBytes, $overallPercent, $directoryResult.ExitCode)
            }

            $sourceMetadata.exitCode = $copyResult.ExitCode
            $sourceMetadata.result = $copyResult.Meaning
        }

        $metadata.status = 'Verifying'
        Write-VmJsonFile -InputObject $metadata -Path (Join-Path $creatingPath 'Run.json')
        Write-VmOrchestrationLog -Path $orchestrationLogPath -RunId ([string]$metadata.runId) -Message 'Verification started'

        $hashAlgorithm = if ($Configuration.Verification.HashAlgorithm) {
            [string]$Configuration.Verification.HashAlgorithm
        } else {
            'None'
        }

        $manifestPath = Join-Path $creatingPath 'Manifest.jsonl'
        $manifestTempPath = Join-Path $creatingPath (
            'Manifest.{0}.tmp' -f [guid]::NewGuid().ToString('N')
        )
        $appendManifest = $false
        try {
            foreach ($sourceMetadata in $metadata.sources) {
                $null = New-VmManifest `
                    -DataPath ([string]$sourceMetadata.payload) `
                    -ManifestPath $manifestTempPath `
                    -RelativePrefix ([string]$sourceMetadata.destination) `
                    -ExcludeRootFile $backlinkName `
                    -Append:$appendManifest `
                    -HashAlgorithm $hashAlgorithm
                $appendManifest = $true
            }

            $null = Publish-VmManifest `
                -TempPath $manifestTempPath `
                -ManifestPath $manifestPath
        }
        finally {
            if (Test-Path -LiteralPath $manifestTempPath -PathType Leaf) {
                Remove-Item -LiteralPath $manifestTempPath -Force
            }
        }
        Write-VmOrchestrationLog -Path $orchestrationLogPath -RunId ([string]$metadata.runId) -Message "Verification completed manifest='$manifestPath'"

        foreach ($sourceMetadata in $metadata.sources) {
            $payloadPath = [string]$sourceMetadata.payload
            $dataEntry = Join-Path $dataRoot ([string]$sourceMetadata.destination)
            Set-VmFolderShortcut -Path "$dataEntry.lnk" -TargetPath $payloadPath
            if ($legacyResume) {
                Remove-VmLegacyPayloadJunction -Path $dataEntry -PayloadPath $payloadPath
            }
        }
        if ($legacyResume) {
            $metadata.schemaVersion = 2
            $metadata | Add-Member -NotePropertyName payloadRoot -NotePropertyValue $payloadRoot -Force
            Write-VmJsonFile -InputObject $metadata -Path $metadataPath
        }
        foreach ($sourceMetadata in $metadata.sources) {
            $backlinkPath = Join-Path ([string]$sourceMetadata.payload) $backlinkName
            Set-VmFolderShortcut -Path $backlinkPath -TargetPath $finalDataRoot
        }

        $metadata.status = 'Complete'
        $metadata.completed = (Get-Date).ToString('o')
        Write-VmJsonFile -InputObject $metadata -Path (Join-Path $creatingPath 'Run.json')

        $parent = Split-Path -Parent $finalPath
        $null = New-Item -ItemType Directory -Path $parent -Force
        $null = Complete-VmRunDirectory `
            -CreatingPath $creatingPath `
            -FinalPath $finalPath
        Remove-VmLastRunState -Configuration $Configuration -RunId ([string]$metadata.runId)
        Write-VmOrchestrationLog `
            -Path $orchestrationLogPath `
            -RunId ([string]$metadata.runId) `
            -Message "Run completed and renamed finalPath='$finalPath'"

        return Get-Item -LiteralPath $finalPath
    }
    catch {
        $metadata.status = 'Failed'
        $metadata.errors += $_.Exception.Message
        $metadata.completed = (Get-Date).ToString('o')
        Write-VmJsonFile -InputObject $metadata -Path (Join-Path $creatingPath 'Run.json')
        Write-VmOrchestrationLog `
            -Path $orchestrationLogPath `
            -RunId ([string]$metadata.runId) `
            -Level ERROR `
            -Message "Run failed status=Resumable error='$($_.Exception.Message)'"
        throw
    }
}
