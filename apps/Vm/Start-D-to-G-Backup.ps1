[CmdletBinding()]
param(
    [string] $VolumeManagementRoot = $PSScriptRoot,
    [ValidateSet('Daily', 'Weekly', 'Monthly', 'Yearly')]
    [string] $RunType = 'Daily',
    [switch] $Force
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$launcherPath = Join-Path $VolumeManagementRoot 'Start-Backup.ps1'
$arguments = @('D:', 'G:', '--run-type', $RunType)
if ($Force) {
    $arguments += '--force'
}

& $launcherPath @arguments
