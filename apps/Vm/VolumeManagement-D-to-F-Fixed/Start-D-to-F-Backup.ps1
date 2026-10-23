[CmdletBinding()]
param(
    [string] $VolumeManagementRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '..')),
    [ValidateSet('Daily', 'Weekly', 'Monthly', 'Yearly')]
    [string] $RunType = 'Daily',
    [switch] $Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$moduleRoot = Join-Path $VolumeManagementRoot 'VolumeManagement'
$modulePath = Join-Path $moduleRoot 'VolumeManagement.psd1'
$configDirectory = Join-Path $moduleRoot 'Configuration'
$configPath = Join-Path $configDirectory 'Drive-D-to-F.psd1'

if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
    throw "Volume Management module not found: $modulePath"
}

if (-not (Test-Path -LiteralPath 'D:\' -PathType Container)) {
    throw 'Source volume D:\ is not available.'
}

if (-not (Test-Path -LiteralPath 'F:\' -PathType Container)) {
    throw 'Backup volume F:\ is not available.'
}

Get-ChildItem -LiteralPath $moduleRoot -Recurse -File | Unblock-File

$null = New-Item -ItemType Directory -Path $configDirectory -Force

$configurationText = @'
@{
    SchemaVersion = 1
    MachineName   = ''
    StoreRoot     = 'F:\VolumeManagement'

    Sources = @(
        @{
            Name        = 'Development'
            Path        = 'D:\'
            Destination = 'Drive-D'

            ExcludeDirectories = @(
                'D:\$RECYCLE.BIN'
                'D:\System Volume Information'
            )

            ExcludeFiles = @(
                '*.tmp'
                '*.lock'
            )
        }
    )

    Copy = @{
        RetryCount  = 3
        WaitSeconds = 5
        ThreadCount = 1
    }

    Verification = @{
        HashAlgorithm = 'None'
    }

    Retention = @{
        Daily   = 14
        Weekly  = 8
        Monthly = 24
        Yearly  = 0
        Archive = 0
    }
}
'@

[IO.File]::WriteAllText(
    $configPath,
    $configurationText,
    [Text.UTF8Encoding]::new($false)
)

Unblock-File -LiteralPath $configPath
Import-Module $modulePath -Force

$validation = Test-VmVolumeConfiguration -Path $configPath -PassThru
if (-not $validation.IsValid) {
    $validation.Errors | ForEach-Object { Write-Error $_ }
    throw 'Volume Management configuration validation failed.'
}

Initialize-VmVolumeStore -ConfigurationPath $configPath

New-VmBackupRun `
    -ConfigurationPath $configPath `
    -RunType $RunType `
    -Force:$Force
