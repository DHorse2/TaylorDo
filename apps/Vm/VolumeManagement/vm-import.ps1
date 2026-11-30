[CmdletBinding()]
param(
    [switch]$Force,
    [switch]$PassThru
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$modulePath = Join-Path $PSScriptRoot 'VolumeManagement\VolumeManagement.psd1'
if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
    $modulePath = Join-Path $PSScriptRoot 'VolumeManagement.psd1'
}
if (-not (Test-Path -LiteralPath $modulePath -PathType Leaf)) {
    throw "Volume Management module manifest was not found under '$PSScriptRoot'."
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
