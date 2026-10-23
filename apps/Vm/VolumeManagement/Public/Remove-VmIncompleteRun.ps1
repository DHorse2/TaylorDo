function Remove-VmIncompleteRun {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory)]
        [string] $DestinationRoot,

        [Parameter(Mandatory)]
        [ValidateSet('Daily', 'Weekly', 'Monthly', 'Yearly', 'Archive')]
        [string] $RunType,

        [string] $Name,

        [datetime] $Date = (Get-Date)
    )

    $destinationPath = [IO.Path]::GetFullPath($DestinationRoot)
    $configuration = @{
        MachineName = ''
        StoreRoot   = Join-Path $destinationPath 'Vm'
        PayloadRoot = $destinationPath
    }
    $runPathArguments = @{
        Configuration = $configuration
        RunType       = $RunType
        Date          = $Date
        Name          = $Name
    }
    $finalPath = Get-VmRunPath @runPathArguments
    $creatingPath = "$finalPath.creating"
    if (
        -not (Test-Path -LiteralPath $creatingPath -PathType Container) -and
        -not $PSBoundParameters.ContainsKey('Date') -and
        $RunType -ne 'Archive'
    ) {
        $machine = ConvertTo-VmSafeName -Name $env:COMPUTERNAME
        $runTypeRoot = Join-Path (Join-Path $configuration.StoreRoot $machine) $RunType
        if (Test-Path -LiteralPath $runTypeRoot -PathType Container) {
            $candidates = @(Get-ChildItem -LiteralPath $runTypeRoot -Directory -Recurse -Force |
                Where-Object { $_.Name.EndsWith('.creating') } |
                ForEach-Object {
                    $candidateMetadataPath = Join-Path $_.FullName 'Run.json'
                    if (-not (Test-Path -LiteralPath $candidateMetadataPath -PathType Leaf)) {
                        return
                    }
                    try {
                        $candidateMetadata = Get-Content -LiteralPath $candidateMetadataPath -Raw |
                            ConvertFrom-Json
                        if ([string]$candidateMetadata.runType -ne $RunType) {
                            return
                        }
                        $startedProperty = $candidateMetadata.PSObject.Properties['started']
                        $started = if ($startedProperty -and $startedProperty.Value) {
                            [datetime]$startedProperty.Value
                        }
                        else {
                            $_.LastWriteTime
                        }
                        [pscustomobject]@{
                            Path    = $_.FullName
                            Started = $started
                        }
                    }
                    catch {
                        return
                    }
                } | Sort-Object Started -Descending)
            if ($candidates.Count -gt 0) {
                $creatingPath = [string]$candidates[0].Path
                Write-Host "Resolved newest incomplete $RunType run: $creatingPath"
            }
        }
    }
    if (-not (Test-Path -LiteralPath $creatingPath -PathType Container)) {
        throw "No incomplete run exists: $creatingPath"
    }

    $metadataPath = Join-Path $creatingPath 'Run.json'
    if (-not (Test-Path -LiteralPath $metadataPath -PathType Leaf)) {
        throw "Refusing to cancel an incomplete run without metadata: $metadataPath"
    }
    $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json
    if ([string]$metadata.runType -ne $RunType) {
        throw "Run metadata type '$($metadata.runType)' does not match requested type '$RunType'."
    }
    if (-not $metadata.runId) {
        throw "Refusing to cancel an incomplete run without a run ID: $metadataPath"
    }

    $processIdProperty = $metadata.PSObject.Properties['processId']
    if ($processIdProperty -and [int]$processIdProperty.Value -ne $PID) {
        $ownerProcess = Get-Process -Id ([int]$processIdProperty.Value) -ErrorAction SilentlyContinue
        if ($ownerProcess) {
            throw "Run process $($ownerProcess.Id) is still active. Stop it with Ctrl+C before cancelling the run."
        }
    }

    $payloadCount = @($metadata.sources | Where-Object { $_.payload }).Count
    $description = "Cancel incomplete $RunType run, remove $payloadCount recorded payload(s), and clear resumable state"
    if (-not $PSCmdlet.ShouldProcess($creatingPath, $description)) {
        return
    }

    Remove-VmRunPayload -RunPath $creatingPath -Configuration $configuration
    Remove-VmLastRunState -Configuration $configuration -RunId ([string]$metadata.runId)
    Remove-Item -LiteralPath $creatingPath -Recurse -Force

    return [pscustomobject]@{
        PSTypeName      = 'VolumeManagement.CancelledRun'
        RunId           = [string]$metadata.runId
        RunType         = $RunType
        RunPath         = $creatingPath
        PayloadsRemoved = $payloadCount
        Status          = 'Cancelled'
    }
}
