[CmdletBinding()]
param(
    [string] $VolumeManagementRoot = $PSScriptRoot,
    [ValidateSet('Daily', 'Weekly', 'Monthly', 'Yearly')]
    [string] $RunType = 'Daily',
    [switch] $Force,
    [switch] $Resume
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$launcherPath = Join-Path $VolumeManagementRoot 'Start-Backup.ps1'
$arguments = @('D:', 'F:', '--run-type', $RunType)
if ($Force) {
    $arguments += '--force'
}
if ($Resume) {
    $arguments += '--resume'
}

& $launcherPath @arguments
