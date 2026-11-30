[CmdletBinding()]
param(
    [string] $InstallRoot = (Join-Path $env:LOCALAPPDATA 'TaylorDo\Vm\VolumeManagementCommands'),

    [string] $CommandDirectory = (Join-Path $env:LOCALAPPDATA 'TaylorDo\bin')
)

& (Join-Path $PSScriptRoot 'VolumeManagement\Install-VolumeManagementCommands.ps1') @PSBoundParameters
