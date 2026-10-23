function New-VmPayloadDirectory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [hashtable] $Configuration
    )

    $payloadRoot = if ($Configuration.PayloadRoot) {
        [string]$Configuration.PayloadRoot
    } else {
        [string]$Configuration.StoreRoot
    }

    if (-not (Test-Path -LiteralPath $payloadRoot -PathType Container)) {
        $null = New-Item -ItemType Directory -Path $payloadRoot -Force
    }
    for ($number = 1; $number -lt [int]::MaxValue; $number++) {
        $candidate = Join-Path $payloadRoot ([string]$number)
        if (Test-Path -LiteralPath $candidate) {
            continue
        }

        try {
            return New-Item -ItemType Directory -Path $candidate -ErrorAction Stop
        }
        catch [IO.IOException] {
            if (Test-Path -LiteralPath $candidate) {
                continue
            }
            throw
        }
    }

    throw "No numeric payload directory is available below $payloadRoot"
}
