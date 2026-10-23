function Get-VmRunIdentity {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable] $Configuration)

    $sourceIdentity = @($Configuration.Sources | ForEach-Object {
        [IO.Path]::GetFullPath([string]$_.Path).TrimEnd('\')
    }) -join '|'
    $destinationRoot = if ($Configuration.PayloadRoot) {
        [string]$Configuration.PayloadRoot
    } else {
        [string]$Configuration.StoreRoot
    }
    return [pscustomobject]@{
        Source      = $sourceIdentity
        Destination = [IO.Path]::GetFullPath($destinationRoot).TrimEnd('\')
    }
}

function Get-VmResumableStateRoot {
    [CmdletBinding()]
    param([Parameter(Mandatory)][hashtable] $Configuration)

    $machine = if ($Configuration.MachineName) {
        [string]$Configuration.MachineName
    } else {
        $env:COMPUTERNAME
    }
    return Join-Path `
        (Join-Path `
            (Join-Path ([string]$Configuration.StoreRoot) (ConvertTo-VmSafeName -Name $machine)) `
            'State') `
        'Resumable'
}

function Set-VmLastRunState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable] $Configuration,
        [Parameter(Mandatory)][ValidateSet('Daily', 'Weekly', 'Monthly', 'Yearly', 'Archive')][string] $RunType,
        [Parameter(Mandatory)][datetime] $Date,
        [string] $Name,
        [Parameter(Mandatory)][string] $RunPath,
        [Parameter(Mandatory)][string] $RunId,
        [Parameter(Mandatory)][object[]] $Sources
    )

    $identity = Get-VmRunIdentity -Configuration $Configuration
    $state = [ordered]@{
        schemaVersion       = 2
        runId               = $RunId
        runType             = $RunType
        date                = $Date.ToString('o')
        name                = $Name
        sourceIdentity      = $identity.Source
        destinationIdentity = $identity.Destination
        runPath             = [IO.Path]::GetFullPath($RunPath)
        creatingPath        = [IO.Path]::GetFullPath("$RunPath.creating")
        payloads            = @($Sources | ForEach-Object { [string]$_.payload })
        status              = 'Resumable'
        updated             = (Get-Date).ToString('o')
    }
    $statePath = Join-Path (Get-VmResumableStateRoot -Configuration $Configuration) "$RunId.json"
    Write-VmJsonFile -InputObject $state -Path $statePath
    return $statePath
}

function Remove-VmLastRunState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable] $Configuration,
        [Parameter(Mandatory)][string] $RunId
    )

    $statePath = Join-Path (Get-VmResumableStateRoot -Configuration $Configuration) "$RunId.json"
    if (Test-Path -LiteralPath $statePath -PathType Leaf) {
        Remove-Item -LiteralPath $statePath -Force
    }
}

function Get-VmLastRunState {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)][hashtable] $Configuration,
        [Parameter(Mandatory)][ValidateSet('Daily', 'Weekly', 'Monthly', 'Yearly', 'Archive')][string] $RunType,
        [string] $Name
    )

    $stateRoot = Get-VmResumableStateRoot -Configuration $Configuration
    if (-not (Test-Path -LiteralPath $stateRoot -PathType Container)) {
        throw "No stored resumable $RunType run is available: $stateRoot"
    }

    $identity = Get-VmRunIdentity -Configuration $Configuration
    $candidates = @(Get-ChildItem -LiteralPath $stateRoot -Filter '*.json' -File | ForEach-Object {
        try {
            Get-Content -LiteralPath $_.FullName -Raw | ConvertFrom-Json
        } catch {
            $null
        }
    } | Where-Object {
        $null -ne $_ -and
        [string]$_.runType -eq $RunType -and
        [string]$_.sourceIdentity -eq $identity.Source -and
        [string]$_.destinationIdentity -eq $identity.Destination -and
        ($RunType -ne 'Archive' -or [string]::IsNullOrWhiteSpace($Name) -or [string]$_.name -eq $Name)
    } | Sort-Object { [datetime]$_.date } -Descending)

    foreach ($state in $candidates) {
        $storedDate = [datetime]::Parse(
            [string]$state.date,
            [Globalization.CultureInfo]::InvariantCulture,
            [Globalization.DateTimeStyles]::RoundtripKind
        )
        $storedName = [string]$state.name
        $expectedRunPath = Get-VmRunPath `
            -Configuration $Configuration `
            -RunType $RunType `
            -Date $storedDate `
            -Name $storedName
        $creatingPath = [IO.Path]::GetFullPath("$expectedRunPath.creating")
        if ([IO.Path]::GetFullPath([string]$state.creatingPath) -ne $creatingPath) { continue }
        if (-not (Test-Path -LiteralPath $creatingPath -PathType Container)) { continue }
        $runJsonPath = Join-Path $creatingPath 'Run.json'
        if (-not (Test-Path -LiteralPath $runJsonPath -PathType Leaf)) { continue }

        try {
            $runMetadata = Get-Content -LiteralPath $runJsonPath -Raw | ConvertFrom-Json
        } catch {
            continue
        }
        if ([string]$runMetadata.runId -ne [string]$state.runId) { continue }
        if ([string]$runMetadata.runType -ne $RunType) { continue }
        if ([string]$runMetadata.status -notin @('Copying', 'Failed', 'Verifying')) { continue }
        if (@($runMetadata.sources).Count -eq 0) { continue }

        $payloadRoot = if ($Configuration.PayloadRoot) {
            [string]$Configuration.PayloadRoot
        } else {
            [string]$Configuration.StoreRoot
        }
        $expectedPayloadParent = [IO.Path]::GetFullPath($payloadRoot).TrimEnd('\')
        $payloadsValid = $true
        foreach ($source in @($runMetadata.sources)) {
            $payloadPath = [IO.Path]::GetFullPath([string]$source.payload)
            if (
                [IO.Path]::GetDirectoryName($payloadPath).TrimEnd('\') -ne $expectedPayloadParent -or
                [IO.Path]::GetFileName($payloadPath) -notmatch '^\d+$' -or
                -not (Test-Path -LiteralPath $payloadPath -PathType Container)
            ) {
                $payloadsValid = $false
                break
            }
        }
        if (-not $payloadsValid) { continue }
        return $state
    }

    throw "No matching resumable $RunType run exists for source '$($identity.Source)' and destination '$($identity.Destination)'."
}
