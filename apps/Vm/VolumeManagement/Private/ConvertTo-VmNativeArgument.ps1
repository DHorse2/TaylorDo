function ConvertTo-VmNativeArgument {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowEmptyString()]
        [string] $Argument
    )

    process {
        if ($Argument.Length -gt 0 -and $Argument -notmatch '[\s"]') {
            return $Argument
        }

        $builder = [Text.StringBuilder]::new()
        $null = $builder.Append('"')
        $backslashCount = 0

        foreach ($character in $Argument.ToCharArray()) {
            if ($character -eq '\') {
                $backslashCount++
                continue
            }

            if ($character -eq '"') {
                if ($backslashCount -gt 0) {
                    $null = $builder.Append('\' * ($backslashCount * 2))
                    $backslashCount = 0
                }

                $null = $builder.Append('\"')
                continue
            }

            if ($backslashCount -gt 0) {
                $null = $builder.Append('\' * $backslashCount)
                $backslashCount = 0
            }

            $null = $builder.Append($character)
        }

        if ($backslashCount -gt 0) {
            $null = $builder.Append('\' * ($backslashCount * 2))
        }

        $null = $builder.Append('"')
        return $builder.ToString()
    }
}
