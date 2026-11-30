# Pester tests. Tests avoid performing a real Robocopy backup.

Describe 'VolumeManagement module' {
    BeforeAll {
        $modulePath = Join-Path $PSScriptRoot '..\VolumeManagement\VolumeManagement.psd1'
        Import-Module $modulePath -Force
    }

    It 'imports successfully' {
        if (-not (Get-Module VolumeManagement)) {
            throw 'VolumeManagement module was not imported.'
        }
    }

    It 'exports the expected public commands' {
        $expected = @(
            'Get-VmVolume',
            'Get-VmVolumeConfiguration',
            'Test-VmVolumeConfiguration',
            'Initialize-VmVolumeStore',
            'New-VmBackupRun',
            'New-VmArchivePoint',
            'Get-VmStorageRun',
            'Test-VmStorageRun',
            'Remove-VmExpiredStorageRun',
            'Remove-VmIncompleteRun',
            'New-VmRestorePlan',
            'Restore-VmStorageRun',
            'Get-VmStorageCapacity',
            'Export-VmMcpCapability',
            'Install-VolumeManagementCommands',
            'Start-Backup',
            'Start-DToFBackup',
            'Start-DToGBackup'
        )

        $manifestPath = Join-Path $PSScriptRoot '..\VolumeManagement\VolumeManagement.psd1'
        $manifest = Test-ModuleManifest -Path $manifestPath
        $module = Get-Module -Name VolumeManagement
        foreach ($exports in @($manifest.ExportedFunctions, $module.ExportedFunctions)) {
            $difference = Compare-Object $expected @($exports.Keys)
            if ($difference) {
                throw "Unexpected VolumeManagement exports: $($difference | Out-String)"
            }
        }
        $manifests = @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot '..') `
            -Filter 'VolumeManagement.psd1' -Recurse -File)
        if ($manifests.Count -ne 1 -or $manifests[0].FullName -ne $manifest.Path) {
            throw 'Expected one canonical VolumeManagement manifest.'
        }
        if ($manifest.Version -ne [version]'0.1.1' -or
            $manifest.Guid -ne [guid]'55432d0f-7c80-45bb-8358-b34ab4fd095f') {
            throw 'Unexpected VolumeManagement manifest identity.'
        }
    }

    It 'identifies Vm as a TaylorDo family utility' {
        $manifestPath = Join-Path $PSScriptRoot '..\VolumeManagement\VolumeManagement.psd1'
        $manifest = Test-ModuleManifest -Path $manifestPath
        if ($manifest.Author -ne 'TaylorDo Project') {
            throw "Unexpected module author: $($manifest.Author)"
        }
        if ($manifest.Tags -notcontains 'TaylorDo' -or $manifest.Tags -notcontains 'Vm') {
            throw 'Module tags should identify the TaylorDo Vm family utility.'
        }
    }

    It 'uses approved PowerShell verbs' {
        $commands = Get-Command -Module VolumeManagement
        $approved = (Get-Verb).Verb
        foreach ($command in $commands) {
            $verb = ($command.Name -split '-', 2)[0]
            if ($approved -notcontains $verb) {
                throw "Command '$($command.Name)' does not use an approved PowerShell verb."
            }
        }
    }

    It 'exports a dependency-free MCP capability description' {
        $path = Join-Path $TestDrive 'capability.json'
        if (-not (Export-VmMcpCapability -Path $path)) {
            throw 'Export-VmMcpCapability did not return a result.'
        }
        $capability = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
        if ($capability.mcpRequired -ne $false) {
            throw 'Expected exported MCP capability to be dependency-free.'
        }
        if ($capability.capabilityId -ne 'volume-management') {
            throw "Unexpected capabilityId: $($capability.capabilityId)"
        }
    }

    It 'loads the bundled D-to-F configuration as static PSD1 data' {
        $path = Join-Path $PSScriptRoot '..\VolumeManagement\Configuration\Drive-D-to-F.psd1'
        $configuration = Get-VmVolumeConfiguration -Path $path

        if ($configuration.SchemaVersion -ne 1) {
            throw "Unexpected SchemaVersion: $($configuration.SchemaVersion)"
        }
        if ($configuration.StoreRoot -ne 'F:\Vm') {
            throw "Unexpected StoreRoot: $($configuration.StoreRoot)"
        }
        if ($configuration.PayloadRoot -ne 'F:\') {
            throw "Unexpected PayloadRoot: $($configuration.PayloadRoot)"
        }
        if (@($configuration.Sources).Count -ne 1) {
            throw "Unexpected source count: $(@($configuration.Sources).Count)"
        }
    }

    It 'loads PSD1 configuration without Import-PowerShellDataFile' {
        $readerPath = Join-Path $PSScriptRoot '..\VolumeManagement\Private\Read-VmConfiguration.ps1'
        $reader = Get-Content -LiteralPath $readerPath -Raw
        if ($reader -match 'Import-PowerShellDataFile') {
            throw 'The configuration reader must not require Import-PowerShellDataFile.'
        }
        if ($reader -notmatch 'Import-LocalizedData') {
            throw 'The configuration reader should use the legacy-compatible restricted data-file loader.'
        }
    }

    It 'renders compact Robocopy progress as one reusable progress record' {
        $path = Join-Path $PSScriptRoot '..\VolumeManagement\Private\Invoke-VmRobocopy.ps1'
        $script = Get-Content -LiteralPath $path -Raw

        if ($script -match "['`"]/NP['`"]") {
            throw 'Invoke-VmRobocopy should not pass /NP because that suppresses progress output.'
        }
        if ($script -notmatch "['`"]/TEE['`"]") {
            throw 'Invoke-VmRobocopy should pass /TEE so Robocopy output is visible while logging.'
        }
        if ($script -notmatch 'RedirectStandardOutput\s*=\s*\$true') {
            throw 'Invoke-VmRobocopy should redirect standard output so it can normalize Robocopy progress.'
        }
        if ($script -notmatch 'StandardOutput\.Read\(\)') {
            throw 'Invoke-VmRobocopy should consume output character-by-character to preserve carriage-return progress updates.'
        }
        if ($script -notmatch 'Write-Progress') {
            throw 'Invoke-VmRobocopy should render progress through a reusable PowerShell progress record.'
        }
        if ($script -match '/FP') {
            throw 'Invoke-VmRobocopy should not request verbose full-path output.'
        }
        if ($script -match '-CurrentOperation') {
            throw 'Invoke-VmRobocopy should not display every current-item path.'
        }
        if ($script -notmatch '\[int64\]\s+\$ExpectedBytes') {
            throw 'Invoke-VmRobocopy should accept a whole-directory byte denominator.'
        }
        if ($script -notmatch '\$completedProgressBytes\s*\+\s*\$currentFileProgressBytes') {
            throw 'Per-file progress should be converted to cumulative directory bytes.'
        }
        if ($script -notmatch '\$displayBytes\s*\*\s*100\.0.*\$ExpectedBytes') {
            throw 'The blue progress bar should use whole-directory percentage.'
        }
        if ($script -notmatch '\[Math\]::Max\(\[int64\]0,\s*\$ExpectedBytes\)') {
            throw 'Directory byte totals above 2 GB must remain Int64 during progress initialization.'
        }
    }

    It 'copies immediate volume-root directories as separate progress jobs' {
        $runCorePath = Join-Path $PSScriptRoot '..\VolumeManagement\Private\Invoke-VmRunCore.ps1'
        $runCore = Get-Content -LiteralPath $runCorePath -Raw
        $robocopyPath = Join-Path $PSScriptRoot '..\VolumeManagement\Private\Invoke-VmRobocopy.ps1'
        $robocopy = Get-Content -LiteralPath $robocopyPath -Raw

        if ($runCore -notmatch 'Get-ChildItem\s+-LiteralPath\s+\$sourcePath\s+-Directory') {
            throw 'Invoke-VmRunCore should enumerate only immediate source-root directories.'
        }
        if ($runCore -notmatch '\$rootDirectories\[\$directoryIndex\]') {
            throw 'Invoke-VmRunCore should process root directories sequentially.'
        }
        if (-not $runCore.Contains('Write-Host ("[{0}/{1}] {2}"')) {
            throw 'Invoke-VmRunCore should list each root directory down the page.'
        }
        if ($runCore -notmatch '-RootOnly') {
            throw 'Invoke-VmRunCore should preserve volume-root files in a separate pass.'
        }
        if ($runCore -notmatch '-ExpectedBytes\s+\$directoryExpectedBytes') {
            throw 'Each directory job should pass its full size to the progress renderer.'
        }
        if ($runCore -notmatch '-InitialCompletedBytes\s+\$directoryExistingBytes') {
            throw 'Resumed directory progress should include bytes already in the payload.'
        }
        if ($robocopy -notmatch "'/LEV:1'") {
            throw 'Invoke-VmRobocopy should limit the root-file pass to the source root.'
        }
    }

    It 'uses progress-friendly single-threaded Robocopy by default' {
        $configPath = Join-Path $PSScriptRoot '..\VolumeManagement\Configuration\Drive-D-to-F.psd1'
        $configuration = Get-VmVolumeConfiguration -Path $configPath

        if ([int]$configuration.Copy.ThreadCount -ne 1) {
            throw 'Drive-D-to-F.psd1 should default ThreadCount to 1 for visible Robocopy progress.'
        }

        $robocopyPath = Join-Path $PSScriptRoot '..\VolumeManagement\Private\Invoke-VmRobocopy.ps1'
        $script = Get-Content -LiteralPath $robocopyPath -Raw

        if ($script -notmatch 'ThreadCount\s+-gt\s+1') {
            throw 'Invoke-VmRobocopy should only pass /MT when ThreadCount is greater than 1.'
        }
        if ($script -match '/MT:8') {
            throw 'Invoke-VmRobocopy should not force multithreading when ThreadCount is 1.'
        }
    }

    It 'measures directory sources by file content instead of whole-drive usage' {
        InModuleScope VolumeManagement {
            $sourcePath = Join-Path $TestDrive 'SizedSource'
            $excludedPath = Join-Path $sourcePath 'Excluded'
            $null = New-Item -ItemType Directory -Path $excludedPath -Force
            [IO.File]::WriteAllBytes((Join-Path $sourcePath 'included.bin'), ([byte[]]::new(100)))
            [IO.File]::WriteAllBytes((Join-Path $sourcePath 'ignored.tmp'), ([byte[]]::new(25)))
            [IO.File]::WriteAllBytes((Join-Path $excludedPath 'excluded.bin'), ([byte[]]::new(50)))

            $sourceSizeArguments = @{
                Path               = $sourcePath
                ExcludeDirectories = @($excludedPath)
                ExcludeFiles       = @('*.tmp')
            }
            $bytes = Get-VmSourceUsedBytes @sourceSizeArguments
            if ($bytes -ne 100) {
                throw "Unexpected directory source size: $bytes"
            }
        }
    }

    It 'quotes native process arguments without changing plain switches' {
        . (Join-Path $PSScriptRoot '..\VolumeManagement\Private\ConvertTo-VmNativeArgument.ps1')

        if ((ConvertTo-VmNativeArgument -Argument '/TEE') -ne '/TEE') {
            throw 'Plain Robocopy switches should not be quoted.'
        }
        if ((ConvertTo-VmNativeArgument -Argument 'D:\System Volume Information') -ne '"D:\System Volume Information"') {
            throw 'Arguments containing spaces should be quoted.'
        }
    }

    It 'does not treat a negative Robocopy exit code as success' {
        InModuleScope VolumeManagement {
            $result = Get-VmRobocopyExitMeaning -ExitCode -1
            if ($result.Succeeded) {
                throw 'Negative Robocopy exit codes must fail the run.'
            }
        }
    }

    It 'builds manifests from payload data with a logical prefix' {
        . (Join-Path $PSScriptRoot '..\VolumeManagement\Private\New-VmManifest.ps1')
        $payload = Join-Path $TestDrive 'Payload'
        $null = New-Item -ItemType Directory -Path $payload
        Set-Content -LiteralPath (Join-Path $payload 'example.txt') -Value 'test'
        $manifest = Join-Path $TestDrive 'Manifest.jsonl'

        $null = New-VmManifest `
            -DataPath $payload `
            -ManifestPath $manifest `
            -RelativePrefix 'D'

        $entry = Get-Content -LiteralPath $manifest | ConvertFrom-Json
        if ($entry.pathUtc -ne 'D\example.txt') {
            throw "Unexpected manifest path: $($entry.pathUtc)"
        }
    }

    It 'builds manifests when a payload path exceeds MAX_PATH' {
        . (Join-Path $PSScriptRoot '..\VolumeManagement\Private\New-VmManifest.ps1')
        $payload = Join-Path $TestDrive 'LongPayload'
        $leaf = $payload
        while (($leaf.Length + '\example.txt'.Length) -le 270) {
            $leaf = Join-Path $leaf 'segment-0123456789'
        }

        $extendedLeaf = if ($leaf.StartsWith('\\')) {
            '\\?\UNC\' + $leaf.Substring(2)
        } else {
            '\\?\' + $leaf
        }
        $extendedPayload = if ($payload.StartsWith('\\')) {
            '\\?\UNC\' + $payload.Substring(2)
        } else {
            '\\?\' + $payload
        }
        $longFile = $extendedLeaf.TrimEnd('\') + '\example.txt'
        $manifest = Join-Path $TestDrive 'LongManifest.jsonl'

        try {
            $null = [IO.Directory]::CreateDirectory($extendedLeaf)
            [IO.File]::WriteAllText($longFile, 'test')

            $null = New-VmManifest `
                -DataPath $payload `
                -ManifestPath $manifest `
                -RelativePrefix 'D'

            $entry = Get-Content -LiteralPath $manifest | ConvertFrom-Json
            $relativeLeaf = $leaf.Substring($payload.Length).TrimStart('\')
            $expectedPath = Join-Path 'D' (Join-Path $relativeLeaf 'example.txt')
            if ($entry.pathUtc -ne $expectedPath) {
                throw "Unexpected long-path manifest entry: $($entry.pathUtc)"
            }
        }
        finally {
            if ([IO.Directory]::Exists($extendedPayload)) {
                [IO.Directory]::Delete($extendedPayload, $true)
            }
        }
    }

    It 'streams manifest entries without globally sorting the payload' {
        $manifestScript = Get-Content -LiteralPath (
            Join-Path $PSScriptRoot '..\VolumeManagement\Private\New-VmManifest.ps1'
        ) -Raw
        if ($manifestScript -match 'Sort-Object\s+FullName') {
            throw 'Manifest creation should not retain the complete payload for sorting.'
        }
    }

    It 'atomically replaces an existing manifest in Windows PowerShell' {
        . (Join-Path $PSScriptRoot '..\VolumeManagement\Private\Publish-VmManifest.ps1')
        $manifest = Join-Path $TestDrive 'PublishedManifest.jsonl'
        $tempManifest = Join-Path $TestDrive 'PublishedManifest.tmp'
        Set-Content -LiteralPath $manifest -Value 'old manifest'
        Set-Content -LiteralPath $tempManifest -Value 'new manifest'

        $null = Publish-VmManifest `
            -TempPath $tempManifest `
            -ManifestPath $manifest

        if ((Get-Content -LiteralPath $manifest -Raw).Trim() -ne 'new manifest') {
            throw 'The new manifest was not published.'
        }
        if (Test-Path -LiteralPath $tempManifest) {
            throw 'The published temporary manifest still exists.'
        }
        $backupFiles = @(Get-ChildItem -LiteralPath $TestDrive -Filter '*.backup.tmp')
        if ($backupFiles.Count -ne 0) {
            throw 'The successful manifest publication retained a backup file.'
        }
    }

    It 'atomically renames a completed run without traversing its data junction' {
        . (Join-Path $PSScriptRoot '..\VolumeManagement\Private\Complete-VmRunDirectory.ps1')
        $payload = Join-Path $TestDrive 'RenamePayload'
        $creatingPath = Join-Path $TestDrive 'RenameRun.creating'
        $finalPath = Join-Path $TestDrive 'RenameRun'
        $dataPath = Join-Path $creatingPath 'Data'
        $linkPath = Join-Path $dataPath 'D'
        $null = New-Item -ItemType Directory -Path $payload
        $null = New-Item -ItemType Directory -Path $dataPath
        Set-Content -LiteralPath (Join-Path $payload 'sentinel.txt') -Value 'payload'
        $null = New-Item -ItemType Junction -Path $linkPath -Target $payload

        $null = Complete-VmRunDirectory `
            -CreatingPath $creatingPath `
            -FinalPath $finalPath

        if (Test-Path -LiteralPath $creatingPath) {
            throw 'The creating path still exists after completion.'
        }
        $finalLink = Get-Item -LiteralPath (Join-Path $finalPath 'Data\D') -Force
        if (-not ($finalLink.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
            throw 'The completed data entry is no longer a junction.'
        }
        if (-not (Test-Path -LiteralPath (Join-Path $payload 'sentinel.txt') -PathType Leaf)) {
            throw 'Completing the run changed the junction target.'
        }
    }

    It 'exposes Force on the D-to-F launcher for clean restarts' {
        $path = Join-Path $PSScriptRoot '..\VolumeManagement\Start-D-to-F-Backup.ps1'
        $script = Get-Content -LiteralPath $path -Raw

        if ($script -notmatch '\[switch\]\s+\$Force') {
            throw 'Start-D-to-F-Backup.ps1 should expose a -Force switch.'
        }
        if (-not $script.Contains('$arguments += ''--force''')) {
            throw 'Start-D-to-F-Backup.ps1 should pass --force through to Start-Backup.'
        }
    }

    It 'exposes Resume without advancing the numbered payload' {
        $launcherPath = Join-Path $PSScriptRoot '..\VolumeManagement\Start-Backup.ps1'
        $launcher = Get-Content -LiteralPath $launcherPath -Raw
        $wrapperPath = Join-Path $PSScriptRoot '..\VolumeManagement\Start-D-to-F-Backup.ps1'
        $wrapper = Get-Content -LiteralPath $wrapperPath -Raw
        $runCorePath = Join-Path $PSScriptRoot '..\VolumeManagement\Private\Invoke-VmRunCore.ps1'
        $runCore = Get-Content -LiteralPath $runCorePath -Raw

        if ($launcher -notmatch "'--resume'") {
            throw 'Start-Backup should expose --resume.'
        }
        if ($wrapper -notmatch '\[switch\]\s+\$Resume') {
            throw 'Start-D-to-F-Backup.ps1 should expose -Resume.'
        }
        if ($runCore -notmatch 'Reusing numbered payload') {
            throw 'Resume should reuse the payload recorded in the incomplete run.'
        }
        if ($runCore -notmatch 'Force and Resume cannot be used together') {
            throw 'Force and Resume should be mutually exclusive.'
        }
    }

    It 'resolves a cross-date resume from stored last-run state' {
        InModuleScope VolumeManagement {
            $storeRoot = Join-Path $TestDrive 'Store'
            $configuration = @{
                MachineName = 'TEST-MACHINE'
                StoreRoot = $storeRoot
                PayloadRoot = (Join-Path $TestDrive 'Payloads')
                Sources = @(@{ Name = 'D'; Path = (Join-Path $TestDrive 'DailySource') })
            }
            $null = New-Item -ItemType Directory -Path $configuration.Sources[0].Path -Force
            $priorDate = [datetime]'2026-07-23T23:30:00'
            $runId = [guid]::NewGuid().ToString()
            $payload = Join-Path $configuration.PayloadRoot '1'
            $null = New-Item -ItemType Directory -Path $payload -Force
            $runPath = Get-VmRunPath `
                -Configuration $configuration `
                -RunType Daily `
                -Date $priorDate
            $creatingPath = "$runPath.creating"
            $null = New-Item -ItemType Directory -Path $creatingPath -Force
            $sources = @([pscustomobject]@{ name = 'D'; payload = $payload })
            Write-VmJsonFile -InputObject @{
                runId = $runId; runType = 'Daily'; status = 'Failed'; sources = $sources
            } -Path (Join-Path $creatingPath 'Run.json')
            Set-VmLastRunState `
                -Configuration $configuration `
                -RunType Daily `
                -Date $priorDate `
                -RunPath $runPath `
                -RunId $runId `
                -Sources $sources

            $state = Get-VmLastRunState -Configuration $configuration -RunType Daily
            if ([datetime]$state.date -ne $priorDate) {
                throw "Resume changed the stored run date: $($state.date)"
            }
            if ([string]$state.creatingPath -ne [IO.Path]::GetFullPath($creatingPath)) {
                throw "Resume selected the wrong incomplete run: $($state.creatingPath)"
            }
        }
    }

    It 'resolves Archive resume globally or by stored name' {
        InModuleScope VolumeManagement {
            $configuration = @{
                MachineName = 'TEST-MACHINE'
                StoreRoot = (Join-Path $TestDrive 'ArchiveStore')
                PayloadRoot = (Join-Path $TestDrive 'ArchivePayloads')
                Sources = @(@{ Name = 'D'; Path = (Join-Path $TestDrive 'ArchiveSource') })
            }
            $null = New-Item -ItemType Directory -Path $configuration.Sources[0].Path -Force
            $archiveDate = [datetime]'2026-07-22T20:15:00'
            $runId = [guid]::NewGuid().ToString()
            $payload = Join-Path $configuration.PayloadRoot '1'
            $null = New-Item -ItemType Directory -Path $payload -Force
            $runPath = Get-VmRunPath `
                -Configuration $configuration `
                -RunType Archive `
                -Date $archiveDate `
                -Name 'Test1'
            $creatingPath = "$runPath.creating"
            $null = New-Item -ItemType Directory -Path $creatingPath -Force
            $sources = @([pscustomobject]@{ name = 'D'; payload = $payload })
            Write-VmJsonFile -InputObject @{
                runId = $runId; runType = 'Archive'; status = 'Failed'; sources = $sources
            } -Path (Join-Path $creatingPath 'Run.json')
            Set-VmLastRunState `
                -Configuration $configuration `
                -RunType Archive `
                -Date $archiveDate `
                -Name 'Test1' `
                -RunPath $runPath `
                -RunId $runId `
                -Sources $sources

            $globalState = Get-VmLastRunState -Configuration $configuration -RunType Archive
            $namedState = Get-VmLastRunState -Configuration $configuration -RunType Archive -Name 'Test1'
            if ($globalState.name -ne 'Test1' -or $namedState.name -ne 'Test1') {
                throw 'Archive resume did not preserve the stored archive name.'
            }
        }
    }

    It 'does not create a current-date run when resume state is absent' {
        InModuleScope VolumeManagement {
            $storeRoot = Join-Path $TestDrive 'EmptyStore'
            $configuration = @{
                MachineName = 'TEST-MACHINE'
                StoreRoot = $storeRoot
            }
            $message = $null
            try {
                $null = Get-VmLastRunState -Configuration $configuration -RunType Daily
            }
            catch {
                $message = $_.Exception.Message
            }
            if ($message -notmatch 'No stored resumable Daily run') {
                throw "Unexpected missing-state result: $message"
            }
            if (Test-Path -LiteralPath $storeRoot) {
                throw 'Resume must not create a new run or state directory when its pointer is absent.'
            }
        }
    }

    It 'previews and safely removes an incomplete run and its numbered payload' {
        $destinationRoot = Join-Path $TestDrive 'CancelDestination'
        $payloadPath = Join-Path $destinationRoot '1'
        $date = [datetime]'2026-07-24'
        $runId = [guid]::NewGuid().ToString()
        $machine = $env:COMPUTERNAME
        $creatingPath = Join-Path $destinationRoot (
            'Vm\{0}\Daily\2026\07\24.creating' -f $machine
        )
        $null = New-Item -ItemType Directory -Path $payloadPath -Force
        $null = New-Item -ItemType Directory -Path $creatingPath -Force
        @{
            schemaVersion = 1
            runId = $runId
            runType = 'Daily'
            status = 'Failed'
            sources = @(@{ name = 'D-Dev'; payload = $payloadPath })
        } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $creatingPath 'Run.json')

        $statePath = Join-Path $destinationRoot (
            'Vm\{0}\State\Resumable\{1}.json' -f $machine, $runId
        )
        $null = New-Item -ItemType Directory -Path (Split-Path -Parent $statePath) -Force
        '{}' | Set-Content -LiteralPath $statePath

        $cancelArguments = @{
            DestinationRoot = $destinationRoot
            RunType         = 'Daily'
            Confirm         = $false
        }
        Remove-VmIncompleteRun @cancelArguments -WhatIf
        if (-not (Test-Path -LiteralPath $creatingPath -PathType Container)) {
            throw 'Cancel preview removed the incomplete run.'
        }
        if (-not (Test-Path -LiteralPath $payloadPath -PathType Container)) {
            throw 'Cancel preview removed the numbered payload.'
        }

        $result = Remove-VmIncompleteRun @cancelArguments
        if ($result.Status -ne 'Cancelled' -or $result.PayloadsRemoved -ne 1) {
            throw 'Cancel did not return the expected result.'
        }
        if (
            (Test-Path -LiteralPath $creatingPath) -or
            (Test-Path -LiteralPath $payloadPath) -or
            (Test-Path -LiteralPath $statePath)
        ) {
            throw 'Cancel did not remove the run, payload, and resumable state.'
        }
    }

    It 'keeps an older interrupted run reachable after a newer completed run' {
        InModuleScope VolumeManagement {
            $configuration = @{
                MachineName = 'TEST-MACHINE'
                StoreRoot = (Join-Path $TestDrive 'HistoryStore')
                PayloadRoot = (Join-Path $TestDrive 'HistoryPayloads')
                Sources = @(@{ Name = 'D'; Path = (Join-Path $TestDrive 'Source') })
            }
            $null = New-Item -ItemType Directory -Path $configuration.Sources[0].Path -Force
            $olderDate = [datetime]'2026-07-20'
            $olderId = [guid]::NewGuid().ToString()
            $olderPayload = Join-Path $configuration.PayloadRoot '1'
            $null = New-Item -ItemType Directory -Path $olderPayload -Force
            $olderPath = Get-VmRunPath -Configuration $configuration -RunType Daily -Date $olderDate
            $null = New-Item -ItemType Directory -Path "$olderPath.creating" -Force
            $olderSources = @([pscustomobject]@{ name = 'D'; payload = $olderPayload })
            Write-VmJsonFile -InputObject @{
                runId = $olderId; runType = 'Daily'; status = 'Failed'; sources = $olderSources
            } -Path (Join-Path "$olderPath.creating" 'Run.json')
            Set-VmLastRunState -Configuration $configuration -RunType Daily -Date $olderDate `
                -RunPath $olderPath -RunId $olderId -Sources $olderSources

            $newerDate = [datetime]'2026-07-21'
            $newerId = [guid]::NewGuid().ToString()
            $newerPayload = Join-Path $configuration.PayloadRoot '2'
            $null = New-Item -ItemType Directory -Path $newerPayload -Force
            $newerPath = Get-VmRunPath -Configuration $configuration -RunType Daily -Date $newerDate
            $null = New-Item -ItemType Directory -Path "$newerPath.creating" -Force
            $newerSources = @([pscustomobject]@{ name = 'D'; payload = $newerPayload })
            Write-VmJsonFile -InputObject @{
                runId = $newerId; runType = 'Daily'; status = 'Complete'; sources = $newerSources
            } -Path (Join-Path "$newerPath.creating" 'Run.json')
            Set-VmLastRunState -Configuration $configuration -RunType Daily -Date $newerDate `
                -RunPath $newerPath -RunId $newerId -Sources $newerSources

            $resolved = Get-VmLastRunState -Configuration $configuration -RunType Daily
            if ($resolved.runId -ne $olderId) {
                throw "Expected older resumable run $olderId, resolved $($resolved.runId)."
            }
        }
    }

    It 'logs orchestration status in the configured OS-wide log shape' {
        InModuleScope VolumeManagement {
            $logPath = Join-Path $TestDrive 'log\VolumeManagement-Backup.log'
            Write-VmOrchestrationLog -Path $logPath -RunId 'run-test' -Message 'Root-directory job 1/2 started'
            $line = Get-Content -LiteralPath $logPath -Raw
            if ($line -notmatch 'run=run-test' -or $line -notmatch 'Root-directory job 1/2 started') {
                throw "Unexpected orchestration log: $line"
            }
            $defaultPath = Get-VmOrchestrationLogPath
            if ($defaultPath -notmatch '^[A-Za-z]:\\log\\VolumeManagement-Backup\.log$') {
                throw "Unexpected default orchestration log path: $defaultPath"
            }
            $configuredDefaultPath = Get-VmOrchestrationLogPath -Configuration @{ StoreRoot = 'G:\Vm' }
            if ($configuredDefaultPath -ne $defaultPath) {
                throw "A configuration without OrchestrationLogPath should use the default: $configuredDefaultPath"
            }
        }
    }

    It 'preserves the Robocopy log on resume' {
        $runCorePath = Join-Path $PSScriptRoot '..\VolumeManagement\Private\Invoke-VmRunCore.ps1'
        $runCore = Get-Content -LiteralPath $runCorePath -Raw
        if ($runCore -notmatch '-AppendLog:\$Resume') {
            throw 'The root-files pass must append rather than overwrite its Robocopy log on resume.'
        }
        if ($runCore -notmatch 'Get-Item -LiteralPath \$payloadPath -Force') {
            throw 'Resume must retrieve hidden or system payload directories with Force.'
        }
    }

    It 'parses raw Robocopy byte totals for root-job progress' {
        $robocopyPath = Join-Path $PSScriptRoot '..\VolumeManagement\Private\Invoke-VmRobocopy.ps1'
        $robocopy = Get-Content -LiteralPath $robocopyPath -Raw
        if ($robocopy -notmatch "'/BYTES'") {
            throw 'Robocopy should emit raw byte counts for reliable summary parsing.'
        }
        if ($robocopy -notmatch "Bytes\\s\*:\\s\*") {
            throw 'Invoke-VmRobocopy should parse the final Bytes summary row.'
        }
        if ($robocopy -notmatch 'NotePropertyName TotalBytes') {
            throw 'Invoke-VmRobocopy should return the parsed total byte count.'
        }
        if ($robocopy -notmatch 'NotePropertyName CopiedBytes') {
            throw 'Invoke-VmRobocopy should return the actual copied byte count.'
        }
    }

    It 'persists cumulative root-job progress in Run.json' {
        InModuleScope VolumeManagement {
            $metadataPath = Join-Path $TestDrive 'Run.json'
            $metadata = [ordered]@{ runId = 'progress-test'; status = 'Copying' }
            $percent = Set-VmRunProgress `
                -Metadata $metadata `
                -VolumeUsedBytes 1000 `
                -CompletedBytes 425 `
                -CompletedRootJobs 2 `
                -TotalRootJobs 5 `
                -LastCompletedRoot 'MdmMcp' `
                -CompletedRoots @('[root files]', 'MdmMcp') `
                -CompletedRootDetails @([pscustomobject]@{
                    name = 'MdmMcp'
                    completedAt = '2026-07-24T19:30:00-07:00'
                    bytes = 100
                    completedBytes = 425
                    volumeUsedBytes = 1000
                    percentComplete = 42.5
                    folderAverageBytesPerSecond = 10
                    totalAverageBytesPerSecond = 8
                }) `
                -CopiedBytes 300 `
                -ActiveCopySeconds 10 `
                -MetadataPath $metadataPath
            $saved = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json
            if ($percent -ne 42.5 -or $saved.progress.percentComplete -ne 42.5) {
                throw "Unexpected saved percentage: $($saved.progress.percentComplete)"
            }
            if ($saved.progress.completedBytes -ne 425 -or $saved.progress.lastCompletedRoot -ne 'MdmMcp') {
                throw 'Run.json did not preserve the cumulative byte total and last root directory.'
            }
            if ($saved.progress.copiedBytes -ne 300 -or $saved.progress.activeCopySeconds -ne 10) {
                throw 'Run.json did not preserve copied bytes and active copy time.'
            }
            if (@($saved.progress.completedRoots).Count -ne 2 -or $saved.progress.completedRoots[1] -ne 'MdmMcp') {
                throw 'Run.json did not preserve completed root names.'
            }
            if ($saved.progress.completedRootDetails[0].folderAverageBytesPerSecond -ne 10) {
                throw 'Run.json did not preserve per-folder completion details and speed.'
            }
        }
    }

    It 'recovers legacy retained-folder details and average speeds from the orchestration log' {
        InModuleScope VolumeManagement {
            $path = Join-Path $TestDrive 'orchestration.log'
            @(
                "2026-07-24T17:10:05-07:00 [INFO] run=legacy Root-files job started source='D:\' payload='G:\1'"
                "2026-07-24T17:10:15-07:00 [INFO] run=legacy Robocopy exited pid=1 exitCode=0 source='D:\'"
                "2026-07-24T17:10:16-07:00 [INFO] run=legacy Root-directory job 1/2 started name='AI'"
                "2026-07-24T17:11:56-07:00 [INFO] run=legacy Root-directory job 1/2 completed name='AI' bytes=1000 runningTotalBytes=1100 volumeUsedBytes=10000 percent=11.00 exitCode=0"
            ) | Set-Content -LiteralPath $path
            $details = @(Get-VmLegacyCompletedRootDetails -Path $path -RunId legacy -SourcePath 'D:\')
            if ($details.Count -ne 2 -or $details[1].name -ne 'AI') {
                throw 'Legacy completion details were not recovered.'
            }
            if ($details[1].folderAverageBytesPerSecond -ne 10) {
                throw "Unexpected recovered folder average: $($details[1].folderAverageBytesPerSecond)"
            }
        }
    }

    It 'formats copied root-directory sizes for console output' {
        InModuleScope VolumeManagement {
            if ((ConvertTo-VmByteSize 1536) -ne '1.50 KB') {
                throw "Unexpected byte-size display: $(ConvertTo-VmByteSize 1536)"
            }
            if ((ConvertTo-VmByteRate -Bytes 1048576 -Seconds 2) -ne '512.00 KB/s') {
                throw 'Unexpected average byte-rate display.'
            }
        }
        $runCorePath = Join-Path $PSScriptRoot '..\VolumeManagement\Private\Invoke-VmRunCore.ps1'
        $runCore = Get-Content -LiteralPath $runCorePath -Raw
        $completionTimestamps = [regex]::Matches(
            $runCore,
            "\(Get-Date\)\.ToString\('HH:mm'\)"
        )
        if ($completionTimestamps.Count -ne 4) {
            throw "Expected completion and retained lines to include HH:mm timestamps; found $($completionTimestamps.Count)."
        }
        if ($runCore -notmatch 'avg folder.*avg total') {
            throw 'Completion lines should include folder and total average speeds.'
        }
        if ($runCore -match 'total \{[23]\} / \{[34]\}') {
            throw 'Per-folder lines should not repeat the source-volume denominator.'
        }
        if ($runCore -notmatch 'completedRoots -contains \$rootDirectory\.Name') {
            throw 'Resume should retain completed root directories without rescanning or overwriting them.'
        }
        if ($runCore -notmatch '\[root files\] Source: \{0\}') {
            throw 'Root-file progress should identify its source path.'
        }
        if ($runCore -notmatch '\$rootFilesKey') {
            throw 'Root-file resume state should be scoped to its source.'
        }
        if ($runCore -notmatch 'Mode: \{0\}.*Volume used: \{4\}') {
            throw 'Run startup should display mode, endpoints, and source volume used.'
        }
        if ($runCore -notmatch '\[string\[\]\]\$completedRoots = @\(\)') {
            throw 'Legacy resume metadata should initialize completed roots as an empty array.'
        }
    }

    It 'uses the compact daily run path layout' {
        InModuleScope VolumeManagement {
            $configuration = @{
                MachineName = 'MDM-TJ9DTHV'
                StoreRoot = 'F:\Vm'
            }
            $path = Get-VmRunPath `
                -Configuration $configuration `
                -RunType Daily `
                -Date ([datetime]'2026-07-22')

            if ($path -ne 'F:\Vm\MDM-TJ9DTHV\Daily\2026\07\22') {
                throw "Unexpected compact run path: $path"
            }
        }
    }

    It 'uses only the supplied name for an archive run path' {
        InModuleScope VolumeManagement {
            $configuration = @{
                MachineName = 'MDM-TJ9DTHV'
                StoreRoot = 'F:\Vm'
            }
            $path = Get-VmRunPath `
                -Configuration $configuration `
                -RunType Archive `
                -Date ([datetime]'2026-07-22') `
                -Name 'MdmBu1'

            if ($path -ne 'F:\Vm\MDM-TJ9DTHV\Archive\MdmBu1') {
                throw "Unexpected archive run path: $path"
            }
        }
    }

    It 'allocates numbered payload folders at the payload root' {
        . (Join-Path $PSScriptRoot '..\VolumeManagement\Private\New-VmPayloadDirectory.ps1')
        $configuration = @{
            StoreRoot = (Join-Path $TestDrive 'Vm')
            PayloadRoot = $TestDrive
        }
        $first = New-VmPayloadDirectory -Configuration $configuration
        $second = New-VmPayloadDirectory -Configuration $configuration

        if ($first.Name -ne '1' -or $second.Name -ne '2') {
            throw "Unexpected payload sequence: $($first.Name), $($second.Name)"
        }
    }

    It 'allocates below an existing filesystem drive root' {
        . (Join-Path $PSScriptRoot '..\VolumeManagement\Private\New-VmPayloadDirectory.ps1')
        $driveRoot = Join-Path $TestDrive 'DriveRoot'
        $null = New-Item -ItemType Directory -Path $driveRoot
        $null = New-PSDrive -Name VmPayload -PSProvider FileSystem -Root $driveRoot
        try {
            $payload = New-VmPayloadDirectory -Configuration @{
                StoreRoot = 'VmPayload:\Vm'
                PayloadRoot = 'VmPayload:\'
            }
            if ($payload.Name -ne '1') {
                throw "Unexpected drive-root payload: $($payload.FullName)"
            }
        }
        finally {
            Remove-PSDrive -Name VmPayload -Force
        }
    }

    It 'provides a default-driven Start-Backup command surface' {
        $scriptPath = Join-Path $PSScriptRoot '..\VolumeManagement\Start-Backup.ps1'
        $launcherPath = Join-Path $PSScriptRoot '..\Start-Backup.cmd'
        $script = Get-Content -LiteralPath $scriptPath -Raw

        if (-not (Test-Path -LiteralPath $launcherPath -PathType Leaf)) {
            throw 'Start-Backup.cmd is missing.'
        }
        if (-not $script.Contains('$sourceArgument = ''D:''')) {
            throw 'Start-Backup should default the source to D:.'
        }
        if (-not $script.Contains('$destinationArgument = ''F:''')) {
            throw 'Start-Backup should default the destination to F:.'
        }
        if ($script -notmatch 'PayloadRoot') {
            throw 'Start-Backup should build its own numbered payload root.'
        }
        if ($script -notmatch '\$null = Initialize-VmVolumeStore') {
            throw 'Start-Backup should suppress the storage-root directory object.'
        }
        if ($script -notmatch "'Archive'") {
            throw 'Start-Backup should support Archive runs.'
        }
        if (-not $script.Contains('$archiveReason = $reasonParts -join '' ''')) {
            throw 'Start-Backup should preserve multi-word reasons passed through the CMD shim.'
        }
        if ($script -notmatch 'function ConvertTo-SourcePath') {
            throw 'Start-Backup should normalize drive-root and absolute directory sources.'
        }
        if ($script -notmatch "candidate -match '\^\(\?<Drive>\[A-Za-z\]\):\$'") {
            throw 'Start-Backup should preserve D: as shorthand for D:\.'
        }
        if ($script -notmatch "candidate -notmatch '\^\[A-Za-z\]:") {
            throw 'Start-Backup should reject relative and non-drive source paths.'
        }
        if (-not $script.Contains("ConvertTo-VolumeRoot -Value `$destinationArgument -Label 'Destination'")) {
            throw 'Start-Backup should continue restricting the destination to a volume root.'
        }
        if ($script -notmatch 'function ConvertTo-Psd1SingleQuotedLiteral') {
            throw 'Start-Backup should safely quote generated PSD1 path literals.'
        }
        if (-not $script.Contains('$sourceArguments.Add($Arguments[$index])')) {
            throw 'Start-Backup should accept repeatable --source arguments.'
        }
        if (-not $script.Contains('$sourceConfigurationEntries = foreach ($sourcePath in $sourcePaths)')) {
            throw 'Start-Backup should generate one source configuration per supplied path.'
        }
        if (-not $script.Contains('Duplicate source path:')) {
            throw 'Start-Backup should reject duplicate normalized source paths.'
        }
        if (-not $script.Contains("'--cancel'")) {
            throw 'Start-Backup should expose incomplete-run cancellation.'
        }
        if (-not $script.Contains('Remove-VmIncompleteRun @cancelArguments')) {
            throw 'Start-Backup should delegate cancellation to the module.'
        }
    }

    It 'supports explicit Robocopy thread counts including MT16 syntax' {
        $scriptPath = Join-Path $PSScriptRoot '..\VolumeManagement\Start-Backup.ps1'
        $script = Get-Content -LiteralPath $scriptPath -Raw
        if ($script -notmatch "\^-MT\(\?<ThreadCount>") {
            throw 'Start-Backup should recognize compact -MT16 syntax.'
        }
        if ($script -notmatch "'--threads'") {
            throw 'Start-Backup should recognize --threads 16 syntax.'
        }
        if ($script -notmatch 'ThreadCount = \$threadCount') {
            throw 'The generated configuration should use the requested thread count.'
        }
        if ($script -notmatch 'threadCount -gt 128') {
            throw 'Start-Backup should enforce Robocopy thread-count limits.'
        }
    }

    It 'provides a user-level command installer' {
        $installerPath = Join-Path $PSScriptRoot '..\VolumeManagement\Install-VolumeManagementCommands.ps1'
        $installer = Get-Content -LiteralPath $installerPath -Raw
        $appImporterPath = Join-Path $PSScriptRoot '..\VolumeManagement\vm-import.ps1'
        $appImporter = Get-Content -LiteralPath $appImporterPath -Raw

        if ($installer -notmatch "SetEnvironmentVariable\('Path'.*'User'\)") {
            throw 'Installer should add the command directory to the user PATH.'
        }
        if ($installer -notmatch "'Start-Backup.cmd'") {
            throw 'Installer should create a Start-Backup command shim.'
        }
        if ($installer -notmatch "'vm-import.ps1'") {
            throw 'Installer should create a vm-import command shim.'
        }
        if ($installer -notmatch 'installedImportPath') {
            throw 'vm-import shim should delegate to the installed app importer.'
        }
        if (-not $appImporter.Contains("Join-Path `$PSScriptRoot 'VolumeManagement\VolumeManagement.psd1'")) {
            throw 'The installed importer should resolve the canonical VolumeManagement module.'
        }
        if ($appImporter -notmatch 'Import-Module @importParameters') {
            throw 'The app importer should load the VolumeManagement module.'
        }
        if ($installer -notmatch "TaylorDo\\Vm\\VolumeManagementCommands") {
            throw 'Installer should use the TaylorDo Vm current-user installation root.'
        }
        if ($installer -notmatch "TaylorDo\\bin") {
            throw 'Installer should use the TaylorDo current-user command directory.'
        }
        if ($installer -match "MdmMcp\\VolumeManagementCommands") {
            throw 'Installer should not retain the former MdmMcp installation root.'
        }
    }

    It 'installs and uninstalls in isolated custom directories' {
        $installRoot = Join-Path $TestDrive 'installed'
        $commandDirectory = Join-Path $TestDrive 'bin'
        $installerPath = Join-Path $PSScriptRoot '..\Install-VolumeManagementCommands.ps1'
        $uninstallerPath = Join-Path $PSScriptRoot '..\Uninstall-VolumeManagementCommands.ps1'
        $originalPath = $env:Path

        try {
            $env:Path = "$commandDirectory;$env:Path"
            $installed = & $installerPath `
                -InstallRoot $installRoot `
                -CommandDirectory $commandDirectory

            if ($installed.UserPathSet) {
                throw 'Isolated installation should not change the user PATH.'
            }
            $shimPath = Join-Path $commandDirectory 'Start-Backup.cmd'
            $importShimPath = Join-Path $commandDirectory 'vm-import.ps1'
            $installedLauncher = Join-Path $installRoot 'Start-Backup.ps1'
            $installedImportScript = Join-Path $installRoot 'vm-import.ps1'
            $installedModuleManifest = Join-Path $installRoot 'VolumeManagement\VolumeManagement.psd1'
            if (-not (Test-Path -LiteralPath $installedLauncher -PathType Leaf)) {
                throw 'Installed Start-Backup launcher is missing.'
            }
            if ((Get-Content -LiteralPath $shimPath -Raw) -notmatch
                [regex]::Escape($installedLauncher)) {
                throw 'Command shim does not target the requested installation root.'
            }
            if (-not (Test-Path -LiteralPath $importShimPath -PathType Leaf)) {
                throw 'Installed vm-import shim is missing.'
            }
            if (-not (Test-Path -LiteralPath $installedImportScript -PathType Leaf)) {
                throw 'Canonical vm-import app script was not installed.'
            }
            if ((Get-Content -LiteralPath $importShimPath -Raw) -notmatch
                [regex]::Escape($installedImportScript)) {
                throw 'vm-import shim does not target the installed app importer.'
            }

            $importedModule = & $importShimPath -Force -PassThru
            $expectedVocabulary = @(
                (Test-ModuleManifest -Path $installedModuleManifest).ExportedFunctions.Keys |
                    Sort-Object
            )
            $actualVocabulary = @($importedModule.ExportedFunctions.Keys | Sort-Object)
            if (Compare-Object $expectedVocabulary $actualVocabulary) {
                throw 'vm-import did not expose the full VolumeManagement vocabulary.'
            }
            $installedModulePath = Join-Path $installRoot 'VolumeManagement\VolumeManagement.psm1'
            if (Test-Path -LiteralPath (Join-Path $installRoot 'VolumeManagement.psd1')) {
                throw 'Installation introduced a duplicate VolumeManagement manifest.'
            }
            if (-not (Get-Module -Name VolumeManagement -All | Where-Object {
                        $_.Path -ieq $installedModulePath
                    })) {
                throw 'vm-import did not retain VolumeManagement in the caller session.'
            }
            Remove-Module -Name VolumeManagement -Force

            $removed = & $uninstallerPath `
                -InstallRoot $installRoot `
                -CommandDirectory $commandDirectory `
                -Confirm:$false
            if (-not $removed.RemovedShim -or -not $removed.RemovedImportShim -or
                -not $removed.RemovedInstallRoot) {
                throw 'Uninstaller did not remove the isolated Vm installation.'
            }
            if ((Test-Path -LiteralPath $installRoot) -or
                (Test-Path -LiteralPath $commandDirectory)) {
                throw 'Isolated Vm installation paths remain after uninstall.'
            }
        }
        finally {
            $env:Path = $originalPath
        }
    }

    It 'is an optional TaylorDo installer component with uninstall cleanup' {
        $taylorDoInstallerPath = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot `
            '..\..\..\TaylorDoVs0_5\src\Commands\Install\TaylorDoSetupFull.nsi'))
        if (-not (Test-Path -LiteralPath $taylorDoInstallerPath -PathType Leaf)) {
            throw "TaylorDo installer was not found: $taylorDoInstallerPath"
        }

        $taylorDoInstaller = Get-Content -LiteralPath $taylorDoInstallerPath -Raw
        foreach ($requiredText in @(
                'Section /o "Volume Management (Vm)" TaylorDoVm',
                '..\..\..\..\apps\Vm\*.*',
                '$INSTDIR\apps\Vm\Install-VolumeManagementCommands.ps1',
                '$LOCALAPPDATA\TaylorDo\Vm\VolumeManagementCommands',
                '$LOCALAPPDATA\TaylorDo\bin',
                '$INSTDIR\apps\Vm\Uninstall-VolumeManagementCommands.ps1',
                'DeleteRegValue HKLM "Software\${PRODUCT_NAME}\Components" "Vm"',
                'MUI_DESCRIPTION_TEXT ${TaylorDoVm}'
            )) {
            if (-not $taylorDoInstaller.Contains($requiredText)) {
                throw "TaylorDo installer is missing Vm integration: $requiredText"
            }
        }
    }
}
