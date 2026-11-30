[CmdletBinding()]
param(
    [Parameter(ValueFromRemainingArguments)]
    [string[]] $Arguments = @()
)

& (Join-Path $PSScriptRoot 'VolumeManagement\Start-Backup.ps1') -Arguments $Arguments
