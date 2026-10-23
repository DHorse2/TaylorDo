function Complete-VmRunDirectory {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $CreatingPath,

        [Parameter(Mandatory)]
        [string] $FinalPath
    )

    $fullCreatingPath = [IO.Path]::GetFullPath($CreatingPath)
    $fullFinalPath = [IO.Path]::GetFullPath($FinalPath)

    if (-not (Test-Path -LiteralPath $fullCreatingPath -PathType Container)) {
        throw "Creating path does not exist: $fullCreatingPath"
    }
    if (Test-Path -LiteralPath $fullFinalPath) {
        throw "Final path already exists: $fullFinalPath"
    }

    [IO.Directory]::Move($fullCreatingPath, $fullFinalPath)
    return Get-Item -LiteralPath $fullFinalPath
}
