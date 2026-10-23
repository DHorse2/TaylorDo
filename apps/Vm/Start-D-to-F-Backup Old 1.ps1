[CmdletBinding()]
param(
    [string] $VolumeManagementRoot = $PSScriptRoot
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path $VolumeManagementRoot 'VolumeManagement\VolumeManagement.psd1'
$configDestination = Join-Path $VolumeManagementRoot 'VolumeManagement\Configuration\Drive-D-to-F.psd1'
$configSource = Join-Path $PSScriptRoot 'Drive-D-to-F.psd1'

if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
    throw "Volume Management module not found: $modulePath"
}

Get-ChildItem -LiteralPath (Split-Path -Parent $modulePath) -Recurse -File |
    Unblock-File

Copy-Item -LiteralPath $configSource -Destination $configDestination -Force
Unblock-File -LiteralPath $configDestination

Import-Module $modulePath -Force

$validation = Test-VmVolumeConfiguration -Path $configDestination -PassThru
if (-not $validation.IsValid) {
    $validation.Errors | ForEach-Object { Write-Error $_ }
    throw 'Volume Management configuration validation failed.'
}

Initialize-VmVolumeStore -ConfigurationPath $configDestination

New-VmBackupRun `
    -ConfigurationPath $configDestination `
    -RunType Daily
