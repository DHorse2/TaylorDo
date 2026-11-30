# These tests run Windows Robocopy only against Pester's temporary filesystem.

Describe 'Volume Management shortcut layout and recovery' {
    BeforeAll {
        Import-Module (Join-Path $PSScriptRoot '..\VolumeManagement\VolumeManagement.psd1') -Force

        function New-VmRecoveryFixture {
            param([string] $Name, [string[]] $SourceNames = @('First', 'Second'))

            $root = Join-Path (Get-Item -LiteralPath $TestDrive).FullName $Name
            $payloadRoot = Join-Path $root 'Volume Root'
            $storeRoot = Join-Path $payloadRoot 'Vm'
            $logPath = Join-Path $root 'VolumeManagement-Backup.log'
            $sources = foreach ($sourceName in $SourceNames) {
                $path = Join-Path $root "Source $sourceName"
                $null = New-Item -ItemType Directory -Path $path -Force
                @{
                    Name = $sourceName
                    Path = $path
                    Destination = $sourceName
                    ExcludeDirectories = @()
                    ExcludeFiles = @()
                }
            }
            $configuration = @{
                MachineName = 'TestHost'
                StoreRoot = $storeRoot
                PayloadRoot = $payloadRoot
                OrchestrationLogPath = $logPath
                Sources = @($sources)
                Copy = @{ RetryCount = 0; WaitSeconds = 0; ThreadCount = 1 }
                Verification = @{ HashAlgorithm = 'SHA256' }
            }
            $configPath = Join-Path $root 'Configuration.psd1'
            $sourceLines = foreach ($source in $sources) {
                "@{ Name='$($source.Name)'; Path='$($source.Path)'; Destination='$($source.Destination)'; ExcludeDirectories=@(); ExcludeFiles=@() }"
            }
            @"
@{
    MachineName = 'TestHost'
    StoreRoot = '$storeRoot'
    PayloadRoot = '$payloadRoot'
    OrchestrationLogPath = '$logPath'
    Sources = @($($sourceLines -join ', '))
    Copy = @{ RetryCount = 0; WaitSeconds = 0; ThreadCount = 1 }
    Verification = @{ HashAlgorithm = 'SHA256' }
}
"@ | Set-Content -LiteralPath $configPath -Encoding UTF8
            [pscustomobject]@{ Root = $root; Configuration = $configuration; ConfigurationPath = $configPath }
        }

        function Assert-VmRecoveryHash {
            param([string] $Source, [string] $Restored)

            if (-not (Test-Path -LiteralPath $Restored -PathType Leaf) -or
                (Get-FileHash -LiteralPath $Source).Hash -ne (Get-FileHash -LiteralPath $Restored).Hash) {
                throw "Restored file is missing or differs: $Restored"
            }
        }

        function New-VmInterruptedRecoveryFixture {
            param([string] $Name)

            $fixture = New-VmRecoveryFixture $Name -SourceNames 'First'
            $date = [datetime]'2026-07-22'
            $sourceFile = Join-Path $fixture.Configuration.Sources[0].Path 'sentinel.txt'
            Set-Content -LiteralPath $sourceFile -Value 'resume me'
            $run = New-VmBackupRun -ConfigurationPath $fixture.ConfigurationPath -RunType Daily -Date $date
            $final = $run.FullName
            $creating = "$final.creating"
            $metadataPath = Join-Path $creating 'Run.json'
            [IO.Directory]::Move($final, $creating)
            $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json
            $metadata.status = 'Failed'
            $metadata | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $metadataPath
            & (Get-Module VolumeManagement) {
                param($config, $date, $final, $metadata)
                $null = Set-VmLastRunState -Configuration $config -RunType Daily -Date $date `
                    -RunPath $final -RunId $metadata.runId -Sources @($metadata.sources)
            } $fixture.Configuration $date $final $metadata
            [pscustomobject]@{
                Fixture = $fixture
                SourceFile = $sourceFile
                Final = $final
                Creating = $creating
                MetadataPath = $metadataPath
                Payload = $metadata.sources[0].payload
            }
        }
    }

    It 'backs up and restores both sources with real shortcuts and Robocopy' {
        $fixture = New-VmRecoveryFixture 'Round trip'
        $first, $second = $fixture.Configuration.Sources
        $firstFile = Join-Path $first.Path 'root.txt'
        $secondFile = Join-Path $second.Path 'second.txt'
        $nested = Join-Path $first.Path 'Nested'
        $backlinkName = '$Back.lnk'
        $null = New-Item -ItemType Directory -Path (Join-Path $nested 'Empty') -Force
        Set-Content -LiteralPath $firstFile -Value 'first payload'
        Set-Content -LiteralPath $secondFile -Value 'second payload'
        Set-Content -LiteralPath (Join-Path $first.Path $backlinkName) -Value 'ignored source file'
        $reservedDirectory = New-Item -ItemType Directory -Path (Join-Path $second.Path $backlinkName)
        Set-Content -LiteralPath (Join-Path $reservedDirectory.FullName 'ignored.txt') -Value 'ignored source directory'

        $shell = New-Object -ComObject WScript.Shell
        $nestedShortcutPath = Join-Path $nested $backlinkName
        $nestedShortcut = $shell.CreateShortcut($nestedShortcutPath)
        $nestedShortcut.TargetPath = $first.Path
        $nestedShortcut.Save()

        $run = New-VmBackupRun -ConfigurationPath $fixture.ConfigurationPath -RunType Daily
        $metadata = Get-Content -LiteralPath (Join-Path $run.FullName 'Run.json') -Raw | ConvertFrom-Json
        $dataRoot = Join-Path $run.FullName 'Data'
        $entries = @(Get-ChildItem -LiteralPath $dataRoot -Force)
        if ($entries.Count -ne 2 -or ($entries | Where-Object {
            $_.PSIsContainer -or $_.Extension -ne '.lnk' -or ($_.Attributes -band [IO.FileAttributes]::ReparsePoint)
        })) {
            throw 'The published Data folder must contain two ordinary .lnk files.'
        }
        foreach ($source in $metadata.sources) {
            $entry = Join-Path $dataRoot ($source.destination + '.lnk')
            $backlink = Join-Path $source.payload $backlinkName
            if (-not (Test-Path -LiteralPath $backlink -PathType Leaf) -or
                $shell.CreateShortcut($entry).TargetPath -ne $source.payload -or
                $shell.CreateShortcut($backlink).TargetPath -ne $dataRoot) {
                throw "Shortcut targets are incorrect for $($source.destination)."
            }
            [IO.File]::Delete($entry)
        }
        # Verification and restore work with a missing forward shortcut and an unreadable backlink.
        Set-Content -LiteralPath (Join-Path $metadata.sources[0].payload $backlinkName) -Value 'broken navigation'
        $verified = Test-VmStorageRun -Path $run.FullName -VerifyHashes
        if (-not $verified.IsValid -or $verified.FilesChecked -ne 3) {
            throw "Expected three verified files: $($verified.Errors -join ', ')"
        }

        $destination = Join-Path $fixture.Root 'Restore Folder'
        $plan = New-VmRestorePlan -RunPath $run.FullName -DestinationPath $destination
        if ($plan.Payloads.Count -ne 2 -or $plan.Payloads[1].DestinationPath -ne (Join-Path $destination 'Second')) {
            throw 'Restore plan does not expose both payload mappings.'
        }
        $plan | Restore-VmStorageRun -WhatIf
        if (Test-Path -LiteralPath $destination) { throw 'Restore preview wrote the destination.' }
        $result = @($plan | Restore-VmStorageRun -Confirm:$false -RetryCount 0 -WaitSeconds 0 -ThreadCount 1)[-1]
        if (-not $result.Succeeded) { throw 'Restore returned failure.' }
        Assert-VmRecoveryHash $firstFile (Join-Path $destination 'First\root.txt')
        Assert-VmRecoveryHash $secondFile (Join-Path $destination 'Second\second.txt')
        Assert-VmRecoveryHash $nestedShortcutPath (Join-Path $destination 'First\Nested\$Back.lnk')
        if (-not (Test-Path -LiteralPath (Join-Path $destination 'First\Nested\Empty') -PathType Container) -or
            (Test-Path -LiteralPath (Join-Path $destination 'First\$Back.lnk')) -or
            (Test-Path -LiteralPath (Join-Path $destination 'Second\$Back.lnk'))) {
            throw 'Restore lost the empty directory or copied a root navigation shortcut.'
        }

        $existing = Join-Path $destination 'First\root.txt'
        Set-Content -LiteralPath $existing -Value 'keep this by default'
        (Get-Item -LiteralPath $existing).LastWriteTimeUtc = [datetime]'2000-01-01Z'
        $plan | Restore-VmStorageRun -Confirm:$false -RetryCount 0 -WaitSeconds 0 -ThreadCount 1 | Out-Null
        if ((Get-Content -LiteralPath $existing -Raw).Trim() -ne 'keep this by default') {
            throw 'The default pipeline restore overwrote an existing file.'
        }
        New-VmRestorePlan -RunPath $run.FullName -DestinationPath $destination -Overwrite |
            Restore-VmStorageRun -Confirm:$false -RetryCount 0 -WaitSeconds 0 -ThreadCount 1 | Out-Null
        Assert-VmRecoveryHash $firstFile $existing

        $missing = $metadata.sources[1].payload
        [IO.Directory]::Move($missing, "$missing.unavailable")
        $destination = Join-Path $fixture.Root 'Must Stay Missing'
        { Restore-VmStorageRun -RunPath $run.FullName -DestinationPath $destination -Confirm:$false } |
            Should Throw 'is missing'
        if ((Test-Path -LiteralPath $destination) -or (Test-VmStorageRun -Path $run.FullName).IsValid) {
            throw 'Missing second payload was not rejected by restore and verification.'
        }
        Clear-Content -LiteralPath (Join-Path $run.FullName 'Manifest.jsonl')
        if ((Test-VmStorageRun -Path $run.FullName).IsValid) {
            throw 'An empty manifest concealed the missing numbered payload.'
        }
        $metadata.sources[1].destination = 'first'
        $metadata | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath (Join-Path $run.FullName 'Run.json')
        { Restore-VmStorageRun -RunPath $run.FullName -DestinationPath $destination -Confirm:$false } |
            Should Throw 'Duplicate restore destination'
        if (Test-Path -LiteralPath $destination) { throw 'Invalid plan wrote the restore destination.' }
    }

    It 'restores a completed legacy run and keeps its original root shortcut' {
        $fixture = New-VmRecoveryFixture 'Legacy complete' -SourceNames 'First'
        $payload = Join-Path $fixture.Configuration.PayloadRoot '1'
        $data = Join-Path $fixture.Configuration.StoreRoot 'Legacy\Data'
        $run = Split-Path -Parent $data
        $null = New-Item -ItemType Directory -Path $payload, $data -Force
        $file = Join-Path $payload '$Back.lnk'
        Set-Content -LiteralPath $file -Value 'original legacy data'
        $metadata = @{ schemaVersion = 1; status = 'Complete'; sources = @(@{ destination = 'First'; payload = $payload }) }
        $metadata | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $run 'Run.json')
        @{
            pathUtc = 'First\$Back.lnk'
            length = (Get-Item -LiteralPath $file).Length
            sha256 = (Get-FileHash -LiteralPath $file).Hash
        } | ConvertTo-Json -Compress | Set-Content -LiteralPath (Join-Path $run 'Manifest.jsonl')
        $junction = Join-Path $data 'First'
        $null = New-Item -ItemType Junction -Path $junction -Target $payload
        try {
            $verified = Test-VmStorageRun -Path $run -VerifyHashes
            if (-not $verified.IsValid -or $verified.FilesChecked -ne 1) {
                throw 'Verification skipped the legacy root file.'
            }
            $destination = Join-Path $fixture.Root 'Restored'
            Restore-VmStorageRun -RunPath $run -DestinationPath $destination -Confirm:$false `
                -RetryCount 0 -WaitSeconds 0 -ThreadCount 1 | Out-Null
            Assert-VmRecoveryHash $file (Join-Path $destination 'First\$Back.lnk')
        }
        finally {
            [IO.Directory]::Delete($junction, $false)
        }
    }

    It 'reuses an interrupted payload, refuses a legacy collision, and replaces its owned junction' {
        $interrupted = New-VmInterruptedRecoveryFixture 'Legacy resume'
        $fixture = $interrupted.Fixture
        $final = $interrupted.Final
        $creating = $interrupted.Creating
        $metadataPath = $interrupted.MetadataPath
        $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json
        $metadata.schemaVersion = 1
        $metadata.PSObject.Properties.Remove('payloadRoot')
        $payload = $interrupted.Payload
        $backlink = Join-Path $payload '$Back.lnk'
        $link = Join-Path $creating 'Data\First.lnk'
        $junction = Join-Path $creating 'Data\First'
        [IO.File]::Delete($link)
        $null = New-Item -ItemType Junction -Path $junction -Target $payload
        $metadata | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $metadataPath

        try {
            $hash = (Get-FileHash -LiteralPath $backlink).Hash
            { New-VmBackupRun -ConfigurationPath $fixture.ConfigurationPath -RunType Daily -Resume } |
                Should Throw 'Legacy payload already contains the reserved shortcut name'
            if ((Get-FileHash -LiteralPath $backlink).Hash -ne $hash -or (Test-Path -LiteralPath $final)) {
                throw 'Legacy resume changed the reserved entry or published an incomplete run.'
            }
            [IO.File]::Delete($backlink)
            $resumed = New-VmBackupRun -ConfigurationPath $fixture.ConfigurationPath -RunType Daily -Resume
            $resumedMetadata = Get-Content -LiteralPath (Join-Path $resumed.FullName 'Run.json') -Raw | ConvertFrom-Json
            if ($resumedMetadata.schemaVersion -ne 2 -or $resumedMetadata.sources[0].payload -ne $payload -or
                (Test-Path -LiteralPath (Join-Path $fixture.Configuration.PayloadRoot '2')) -or
                (Test-Path -LiteralPath (Join-Path $final 'Data\First')) -or
                -not (Test-Path -LiteralPath (Join-Path $final 'Data\First.lnk') -PathType Leaf)) {
                throw 'Resume failed to reuse the payload and convert the legacy navigation.'
            }
            Assert-VmRecoveryHash $interrupted.SourceFile (Join-Path $payload 'sentinel.txt')
        }
        finally {
            if (Test-Path -LiteralPath $junction) { [IO.Directory]::Delete($junction, $false) }
        }
    }

    It 'keeps a run resumable if shortcut publication fails, then repairs both directions' {
        $interrupted = New-VmInterruptedRecoveryFixture 'Shortcut retry'
        $config = $interrupted.Fixture.ConfigurationPath
        $forward = Join-Path $interrupted.Creating 'Data\First.lnk'
        $back = Join-Path $interrupted.Payload '$Back.lnk'
        [IO.File]::Delete($forward)
        [IO.File]::Delete($back)
        $null = New-Item -ItemType Directory -Path $back

        { New-VmBackupRun -ConfigurationPath $config -RunType Daily -Resume } |
            Should Throw 'Refusing to replace an unexpected shortcut entry'
        $failed = Get-Content -LiteralPath $interrupted.MetadataPath -Raw | ConvertFrom-Json
        if ($failed.status -ne 'Failed' -or (Test-Path -LiteralPath $interrupted.Final)) {
            throw 'Shortcut failure did not leave an unpublished, failed run.'
        }
        [IO.Directory]::Delete($back, $false)
        $resumed = New-VmBackupRun -ConfigurationPath $config -RunType Daily -Resume
        $data = Join-Path $resumed.FullName 'Data'
        $shell = New-Object -ComObject WScript.Shell
        if ($shell.CreateShortcut((Join-Path $data 'First.lnk')).TargetPath -ne $interrupted.Payload -or
            $shell.CreateShortcut($back).TargetPath -ne $data -or
            (Test-Path -LiteralPath (Join-Path $interrupted.Fixture.Configuration.PayloadRoot '2'))) {
            throw 'Retry did not repair both shortcut targets in the original payload.'
        }
    }
}
