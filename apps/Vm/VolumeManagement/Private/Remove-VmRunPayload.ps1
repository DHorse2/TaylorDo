function Remove-VmRunPayload {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $RunPath,

        [Parameter(Mandatory)]
        [hashtable] $Configuration
    )

    $metadataPath = Join-Path $RunPath 'Run.json'
    if (-not (Test-Path -LiteralPath $metadataPath -PathType Leaf)) {
        return
    }

    $payloadRoot = if ($Configuration.PayloadRoot) {
        [string]$Configuration.PayloadRoot
    } else {
        [string]$Configuration.StoreRoot
    }
    $expectedParent = [IO.Path]::GetFullPath($payloadRoot).TrimEnd('\')
    $metadata = Get-Content -LiteralPath $metadataPath -Raw | ConvertFrom-Json

    $payloadPaths = [Collections.Generic.List[string]]::new()
    foreach ($source in @($metadata.sources)) {
        if (-not $source.payload) {
            continue
        }

        $payloadPath = [IO.Path]::GetFullPath([string]$source.payload)
        $payloadParent = [IO.Path]::GetDirectoryName($payloadPath).TrimEnd('\')
        $payloadName = [IO.Path]::GetFileName($payloadPath)
        if ($payloadParent -ne $expectedParent -or $payloadName -notmatch '^\d+$') {
            throw "Refusing to remove unexpected payload path: $payloadPath"
        }
        $payloadPaths.Add($payloadPath)
    }

    foreach ($payloadPath in $payloadPaths) {
        if (Test-Path -LiteralPath $payloadPath) {
            Remove-Item -LiteralPath $payloadPath -Recurse -Force
        }
    }
}
