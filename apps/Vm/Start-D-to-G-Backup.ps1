[CmdletBinding()]
param(
    [string] $VolumeManagementRoot = $PSScriptRoot,
    [ValidateSet('Daily', 'Weekly', 'Monthly', 'Yearly')]
    [string] $RunType = 'Daily',
    [switch] $Force
)

& (Join-Path $PSScriptRoot 'VolumeManagement\Start-D-to-G-Backup.ps1') @PSBoundParameters
