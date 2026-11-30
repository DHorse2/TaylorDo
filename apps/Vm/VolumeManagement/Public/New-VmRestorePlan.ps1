function New-VmRestorePlan {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $RunPath,

        [Parameter(Mandatory)]
        [string] $DestinationPath,

        [switch] $Overwrite
    )

    $resolvedRun = (Resolve-Path -LiteralPath $RunPath).ProviderPath
    $mappings = @(Get-VmRestoreMappings -RunPath $resolvedRun -DestinationPath $DestinationPath)

    [pscustomobject]@{
        PSTypeName      = 'VolumeManagement.RestorePlan'
        RunPath         = $resolvedRun
        SourceDataPath  = Join-Path $resolvedRun 'Data'
        DestinationPath = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($DestinationPath)
        Overwrite       = [bool]$Overwrite
        Payloads        = $mappings
        Created         = Get-Date
        Command         = 'Restore-VmStorageRun'
    }
}
