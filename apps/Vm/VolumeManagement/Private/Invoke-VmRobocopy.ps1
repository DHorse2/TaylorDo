function Invoke-VmRobocopy {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string] $Source,

        [Parameter(Mandatory)]
        [string] $Destination,

        [Parameter(Mandatory)]
        [string] $LogPath,

        [string[]] $ExcludeDirectories = @(),

        [string[]] $ExcludeFiles = @(),

        [int] $RetryCount = 3,

        [int] $WaitSeconds = 5,

        [int] $ThreadCount = 8,

        [switch] $Mirror,

        [switch] $RootOnly,

        [switch] $AppendLog,

        [int] $ProgressId = 1,

        [string] $Activity,

        [int64] $ExpectedBytes = 0,

        [int64] $InitialCompletedBytes = 0,

        [string] $OrchestrationLogPath,

        [string] $RunId
    )

    $robocopyCommand = Get-Command robocopy.exe -ErrorAction SilentlyContinue
    if (-not $robocopyCommand) {
        throw 'robocopy.exe is not available.'
    }

    $null = New-Item -ItemType Directory -Path $Destination -Force
    $null = New-Item -ItemType Directory -Path (Split-Path -Parent $LogPath) -Force

    $arguments = @(
        $Source,
        $Destination,
        $(if ($Mirror) { '/MIR' } else { '/E' }),
        '/COPY:DAT',
        '/DCOPY:DAT',
        '/Z',
        "/R:$RetryCount",
        "/W:$WaitSeconds",
        '/XJ',
        '/TEE',
        '/BYTES',
        $(if ($AppendLog) { "/LOG+:$LogPath" } else { "/LOG:$LogPath" })
    )

    if ($ThreadCount -gt 1) {
        $arguments += "/MT:$ThreadCount"
    }

    if ($RootOnly) {
        $arguments += '/LEV:1'
    }

    if ($ExcludeDirectories.Count -gt 0) {
        $arguments += '/XD'
        $arguments += $ExcludeDirectories
    }

    if ($ExcludeFiles.Count -gt 0) {
        $arguments += '/XF'
        $arguments += $ExcludeFiles
    }

    $startInfo = [Diagnostics.ProcessStartInfo]::new()
    $startInfo.FileName = $robocopyCommand.Source
    $startInfo.Arguments = ($arguments | ConvertTo-VmNativeArgument) -join ' '
    $startInfo.UseShellExecute = $false
    $startInfo.RedirectStandardOutput = $true
    $startInfo.RedirectStandardError = $false

    $process = [Diagnostics.Process]::Start($startInfo)
    if ($OrchestrationLogPath) {
        Write-VmOrchestrationLog `
            -Path $OrchestrationLogPath `
            -RunId $RunId `
            -Message "Robocopy started pid=$($process.Id) source='$Source' destination='$Destination'"
    }
    if ([string]::IsNullOrWhiteSpace($Activity)) {
        $Activity = "Backup $Source to $Destination"
    }
    $progressBuffer = [Text.StringBuilder]::new()
    [int64]$totalBytes = 0
    [int64]$copiedBytes = 0
    [int64]$completedProgressBytes = [Math]::Min(
        [Math]::Max([int64]0, $InitialCompletedBytes),
        [Math]::Max([int64]0, $ExpectedBytes)
    )
    [int64]$currentFileBytes = 0
    try {
        while (($characterCode = $process.StandardOutput.Read()) -ne -1) {
            $character = [char]$characterCode
            if ($character -eq "`r" -or $character -eq "`n") {
                if ($progressBuffer.Length -eq 0) {
                    continue
                }

                $outputText = $progressBuffer.ToString().Trim()
                $null = $progressBuffer.Clear()

                if ($outputText -match '(?<Size>\d+)\s+[A-Za-z]:\\.*$') {
                    $currentFileBytes = [int64]$Matches.Size
                }
                if ($outputText -match '(?<Percent>\d{1,3}(?:\.\d+)?)%') {
                    $filePercent = [Math]::Min(100, [Math]::Max(0, [double]$Matches.Percent))
                    if ($ExpectedBytes -gt 0 -and $currentFileBytes -gt 0) {
                        [int64]$currentFileProgressBytes = [int64](
                            $currentFileBytes * ($filePercent / 100.0)
                        )
                        [int64]$displayBytes = [Math]::Min(
                            $ExpectedBytes,
                            $completedProgressBytes + $currentFileProgressBytes
                        )
                        $percentComplete = [Math]::Min(
                            100,
                            [Math]::Round(($displayBytes * 100.0) / $ExpectedBytes, 2)
                        )
                        $status = '{0:N2}% ({1} / {2})' -f `
                            $percentComplete, `
                            (ConvertTo-VmByteSize $displayBytes), `
                            (ConvertTo-VmByteSize $ExpectedBytes)
                        if ($filePercent -ge 100) {
                            $completedProgressBytes = $displayBytes
                            $currentFileBytes = 0
                        }
                    }
                    else {
                        $percentComplete = $filePercent
                        $status = "$percentComplete%"
                    }
                    Write-Progress `
                        -Id $ProgressId `
                        -Activity $Activity `
                        -Status $status `
                        -PercentComplete $percentComplete
                }
                if ($outputText -match '^\s*Bytes\s*:\s*(?<Total>\d+)\s+(?<Copied>\d+)') {
                    $totalBytes = [int64]$Matches.Total
                    $copiedBytes = [int64]$Matches.Copied
                }
            }
            else {
                $null = $progressBuffer.Append($character)
            }
        }

        $process.WaitForExit()
        $exitCode = $process.ExitCode
        if ($OrchestrationLogPath) {
            Write-VmOrchestrationLog `
                -Path $OrchestrationLogPath `
                -RunId $RunId `
                -Message "Robocopy exited pid=$($process.Id) exitCode=$exitCode source='$Source'"
        }
    }
    finally {
        Write-Progress -Id $ProgressId -Activity $Activity -Completed
        if ($null -ne $process) {
            $process.Dispose()
        }
    }

    $result = Get-VmRobocopyExitMeaning -ExitCode $exitCode
    $result | Add-Member -NotePropertyName TotalBytes -NotePropertyValue $totalBytes
    $result | Add-Member -NotePropertyName CopiedBytes -NotePropertyValue $copiedBytes

    if (-not $result.Succeeded) {
        throw "Robocopy failed with exit code $($result.ExitCode): $($result.Meaning)"
    }

    return $result
}
