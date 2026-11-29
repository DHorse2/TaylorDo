[CmdletBinding()]
param(
    [switch]$Force,
    [switch]$PassThru
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path $PSScriptRoot 'VolumeManagement.psd1'
if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
    throw "Volume Management module manifest was not found beside vm-import: $modulePath"
}

$importParameters = @{
    Name        = $modulePath
    Global      = $true
    ErrorAction = 'Stop'
}
if ($Force) {
    $importParameters.Force = $true
}
if ($PassThru) {
    $importParameters.PassThru = $true
}

Import-Module @importParameters
