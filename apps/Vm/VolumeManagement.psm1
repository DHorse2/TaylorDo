Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$script:VolumeManagementModuleRoot = $PSScriptRoot
$coreModuleRoot = Join-Path $script:VolumeManagementModuleRoot 'VolumeManagement'

Get-ChildItem -LiteralPath (Join-Path $coreModuleRoot 'Private') -Filter '*.ps1' -File |
    Sort-Object Name |
    ForEach-Object { . $_.FullName }

Get-ChildItem -LiteralPath (Join-Path $coreModuleRoot 'Public') -Filter '*.ps1' -File |
    Sort-Object Name |
    ForEach-Object { . $_.FullName }

function Invoke-VolumeManagementScriptProcess {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$ScriptName,

        [string[]]$ArgumentList = @()
    )

    $scriptPath = Join-Path $script:VolumeManagementModuleRoot $ScriptName
    if (-not (Test-Path -LiteralPath $scriptPath -PathType Leaf)) {
        throw "Volume Management command script was not found: $scriptPath"
    }

    $powershell = Get-Command -Name 'powershell.exe' -CommandType Application -ErrorAction Stop |
        Select-Object -First 1
    & $powershell.Source -NoLogo -NoProfile -NonInteractive -ExecutionPolicy Bypass `
        -File $scriptPath @ArgumentList
    $exitCode = $LASTEXITCODE
    $global:LASTEXITCODE = $exitCode
    if ($exitCode -ne 0) {
        throw "Volume Management command '$ScriptName' failed with exit code $exitCode."
    }
}

function Install-VolumeManagementCommands {
    [CmdletBinding()]
    param(
        [string]$InstallRoot = (Join-Path $env:LOCALAPPDATA 'TaylorDo\Vm\VolumeManagementCommands'),

        [string]$CommandDirectory = (Join-Path $env:LOCALAPPDATA 'TaylorDo\bin')
    )

    & (Join-Path $script:VolumeManagementModuleRoot 'Install-VolumeManagementCommands.ps1') `
        @PSBoundParameters
}

function Start-Backup {
    [CmdletBinding()]
    param(
        [Parameter(Position = 0, ValueFromRemainingArguments)]
        [string[]]$Arguments = @()
    )

    Invoke-VolumeManagementScriptProcess -ScriptName 'Start-Backup.ps1' -ArgumentList $Arguments
}

function Start-DToFBackup {
    [CmdletBinding()]
    param(
        [string]$VolumeManagementRoot = $script:VolumeManagementModuleRoot,

        [ValidateSet('Daily', 'Weekly', 'Monthly', 'Yearly')]
        [string]$RunType = 'Daily',

        [switch]$Force,

        [switch]$Resume
    )

    $argumentList = @('-VolumeManagementRoot', $VolumeManagementRoot, '-RunType', $RunType)
    if ($Force) {
        $argumentList += '-Force'
    }
    if ($Resume) {
        $argumentList += '-Resume'
    }

    Invoke-VolumeManagementScriptProcess -ScriptName 'Start-D-to-F-Backup.ps1' `
        -ArgumentList $argumentList
}

function Start-DToGBackup {
    [CmdletBinding()]
    param(
        [string]$VolumeManagementRoot = $script:VolumeManagementModuleRoot,

        [ValidateSet('Daily', 'Weekly', 'Monthly', 'Yearly')]
        [string]$RunType = 'Daily',

        [switch]$Force
    )

    $argumentList = @('-VolumeManagementRoot', $VolumeManagementRoot, '-RunType', $RunType)
    if ($Force) {
        $argumentList += '-Force'
    }

    Invoke-VolumeManagementScriptProcess -ScriptName 'Start-D-to-G-Backup.ps1' `
        -ArgumentList $argumentList
}

Export-ModuleMember -Function @(
    'Get-VmVolume'
    'Get-VmVolumeConfiguration'
    'Test-VmVolumeConfiguration'
    'Initialize-VmVolumeStore'
    'New-VmBackupRun'
    'New-VmArchivePoint'
    'Get-VmStorageRun'
    'Test-VmStorageRun'
    'Remove-VmExpiredStorageRun'
    'Remove-VmIncompleteRun'
    'New-VmRestorePlan'
    'Restore-VmStorageRun'
    'Get-VmStorageCapacity'
    'Export-VmMcpCapability'
    'Install-VolumeManagementCommands'
    'Start-Backup'
    'Start-DToFBackup'
    'Start-DToGBackup'
)
