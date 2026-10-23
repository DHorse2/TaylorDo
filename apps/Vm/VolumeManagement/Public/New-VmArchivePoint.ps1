function New-VmArchivePoint {
    [CmdletBinding(SupportsShouldProcess)]
    param(
        [Parameter(Mandatory)]
        [string] $ConfigurationPath,

        [string] $Name,

        [string] $Reason,

        [datetime] $Date = (Get-Date),

        [switch] $Force,

        [switch] $Resume
    )

    $configuration = Read-VmConfiguration -Path $ConfigurationPath
    if (-not $Resume -and [string]::IsNullOrWhiteSpace($Name)) {
        throw 'Archive runs require -Name unless -Resume is used.'
    }
    $target = if ($Resume) {
        if ([string]::IsNullOrWhiteSpace($Name)) {
            'most recent resumable Archive run'
        } else {
            "most recent resumable Archive run named $Name"
        }
    } else {
        Get-VmRunPath -Configuration $configuration -RunType Archive -Date $Date -Name $Name
    }

    if ($PSCmdlet.ShouldProcess($target, 'Create permanent archive point')) {
        return Invoke-VmRunCore `
            -Configuration $configuration `
            -RunType Archive `
            -Name $Name `
            -Reason $Reason `
            -Date $Date `
            -Force:$Force `
            -Resume:$Resume
    }
}
