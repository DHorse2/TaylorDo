function Restore-VmStorageRun {
    [CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
    param(
        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [string] $RunPath,

        [Parameter(Mandatory, ValueFromPipelineByPropertyName)]
        [string] $DestinationPath,

        [Parameter(ValueFromPipelineByPropertyName)]
        [switch] $Overwrite,

        [int] $RetryCount = 3,

        [int] $WaitSeconds = 5,

        [int] $ThreadCount = 8
    )

    process {
        $resolvedRun = (Resolve-Path -LiteralPath $RunPath).ProviderPath
        $mappings = @(Get-VmRestoreMappings -RunPath $resolvedRun -DestinationPath $DestinationPath)
        $description = ($mappings | ForEach-Object { "$($_.SourcePath) -> $($_.DestinationPath)" }) -join '; '

        if (-not $PSCmdlet.ShouldProcess($DestinationPath, "Restore $description")) { return }

        $logRoot = Join-Path $resolvedRun 'Logs'
        $null = New-Item -ItemType Directory -Path $logRoot -Force
        $timestamp = Get-VmTimestamp
        $combinedExitCode = 0
        foreach ($mapping in $mappings) {
            $logPath = Join-Path $logRoot ('restore-{0}-{1}.log' -f $timestamp, $mapping.Name)
            $arguments = @(
                $mapping.SourcePath,
                $mapping.DestinationPath,
                '/E',
                '/COPY:DAT',
                '/DCOPY:DAT',
                '/Z',
                "/R:$RetryCount",
                "/W:$WaitSeconds",
                '/XJ',
                "/MT:$ThreadCount",
                '/NP',
                '/TEE',
                "/LOG:$logPath"
            )

            if (-not $Overwrite) {
                $arguments += @('/XC', '/XN', '/XO')
            }
            if ($mapping.BacklinkPath) {
                $arguments += @('/XF', $mapping.BacklinkPath)
            }

            & robocopy.exe @arguments
            $result = Get-VmRobocopyExitMeaning -ExitCode $LASTEXITCODE
            if (-not $result.Succeeded) {
                throw "Restore of '$($mapping.Name)' failed with exit code $($result.ExitCode): $($result.Meaning) See $logPath"
            }
            $combinedExitCode = $combinedExitCode -bor $result.ExitCode
        }
        Get-VmRobocopyExitMeaning -ExitCode $combinedExitCode
    }
}
