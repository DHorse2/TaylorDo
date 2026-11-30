[CmdletBinding()]
param(
    [switch]$Force,
    [switch]$PassThru
)

& (Join-Path $PSScriptRoot 'VolumeManagement\vm-import.ps1') @PSBoundParameters
