function Test-VmStorageRun {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [string] $Path,

        [switch] $VerifyHashes
    )

    process {
        $runPath = (Resolve-Path -LiteralPath $Path).ProviderPath
        $manifestPath = Join-Path $runPath 'Manifest.jsonl'
        $errors = [Collections.Generic.List[string]]::new()
        $checked = 0
        $payloadsByName = @{}
        try {
            foreach ($payload in @(Get-VmRunPayloads -RunPath $runPath)) {
                $payloadsByName[$payload.Name] = $payload
            }
        }
        catch {
            $errors.Add($_.Exception.Message)
        }

        if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
            $errors.Add('Manifest.jsonl is missing.')
        }
        elseif ($errors.Count -eq 0) {
            Get-Content -LiteralPath $manifestPath | ForEach-Object {
                if ([string]::IsNullOrWhiteSpace($_)) { return }
                $entry = $_ | ConvertFrom-Json
                $parts = ([string]$entry.pathUtc).Split('\')
                if ($parts.Count -lt 2 -or -not $payloadsByName.ContainsKey($parts[0]) -or
                    ($parts | Where-Object { $_ -match '^(?:\.|\.\.)?$|[:/]' })) {
                    $errors.Add("Invalid manifest path: $($entry.pathUtc)")
                    return
                }
                $payload = $payloadsByName[$parts[0]]
                $filePath = Join-Path $payload.Path ($parts[1..($parts.Count - 1)] -join '\')
                if ($filePath -eq $payload.BacklinkPath) { return }
                $checked++

                if (-not (Test-Path -LiteralPath $filePath -PathType Leaf)) {
                    $errors.Add("Missing file: $($entry.pathUtc)")
                    return
                }

                $item = Get-Item -LiteralPath $filePath
                if ($item.Length -ne [int64]$entry.length) {
                    $errors.Add("Length mismatch: $($entry.pathUtc)")
                }

                if ($VerifyHashes -and $entry.sha256) {
                    $hash = (Get-FileHash -LiteralPath $filePath -Algorithm SHA256).Hash
                    if ($hash -ne [string]$entry.sha256) {
                        $errors.Add("Hash mismatch: $($entry.pathUtc)")
                    }
                }
            }
        }

        [pscustomobject]@{
            PSTypeName = 'VolumeManagement.StorageRunValidation'
            Path       = $runPath
            IsValid    = ($errors.Count -eq 0)
            FilesChecked = $checked
            Errors     = $errors.ToArray()
        }
    }
}
