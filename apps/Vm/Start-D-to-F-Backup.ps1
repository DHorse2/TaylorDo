[CmdletBinding()]
param(
    [string] $VolumeManagementRoot = $PSScriptRoot,
    [ValidateSet('Daily', 'Weekly', 'Monthly', 'Yearly')]
    [string] $RunType = 'Daily',
    [switch] $Force,
    [switch] $Resume
)

& (Join-Path $PSScriptRoot 'VolumeManagement\Start-D-to-F-Backup.ps1') @PSBoundParameters
