# Integration tests for include behavior reported by the installed MyDefrag engine.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

function Resolve-MyDefragExecutable {
    $candidates = New-Object System.Collections.Generic.List[string]

    $command = Get-Command MyDefrag.exe -ErrorAction SilentlyContinue
    if ($command) {
        $candidates.Add($command.Source)
    }

    foreach ($programFilesRoot in @($env:ProgramFiles, ${env:ProgramFiles(x86)})) {
        if (-not [string]::IsNullOrWhiteSpace($programFilesRoot)) {
            $candidates.Add((Join-Path $programFilesRoot 'MyDefrag v4.3.1\MyDefrag.exe'))
        }
    }

    $association = Get-ItemProperty `
        -Path 'Registry::HKEY_CLASSES_ROOT\MyDefrag v4.3.1\shell\open\command' `
        -ErrorAction SilentlyContinue
    if ($association) {
        $openCommand = [string]$association.'(default)'
        if ($openCommand -match '^"([^"]+MyDefrag\.exe)"') {
            $candidates.Add($Matches[1])
        }
    }

    foreach ($candidate in ($candidates | Select-Object -Unique)) {
        if (Test-Path -LiteralPath $candidate -PathType Leaf) {
            return (Get-Item -LiteralPath $candidate).FullName
        }
    }

    throw 'An installed MyDefrag.exe was not found in PATH, the standard install folders, or the MyDefrag v4.3.1 file association.'
}

function Write-AsciiFile {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path,

        [Parameter(Mandatory = $true)]
        [AllowEmptyString()]
        [string]$Text
    )

    [System.IO.File]::WriteAllBytes($Path, [System.Text.Encoding]::ASCII.GetBytes($Text))
}

function Read-AllTextShared {
    param(
        [Parameter(Mandatory = $true)]
        [string]$Path
    )

    $stream = New-Object System.IO.FileStream(
        $Path,
        [System.IO.FileMode]::Open,
        [System.IO.FileAccess]::Read,
        [System.IO.FileShare]::ReadWrite)
    try {
        $reader = New-Object System.IO.StreamReader($stream)
        try {
            return $reader.ReadToEnd()
        } finally {
            $reader.Dispose()
        }
    } finally {
        $stream.Dispose()
    }
}

function Invoke-MyDefragSyntaxProbe {
    param(
        [Parameter(Mandatory = $true)]
        [string]$ExecutablePath,

        [Parameter(Mandatory = $true)]
        [string]$EntryPath,

        [int]$TimeoutSeconds = 15
    )

    $existing = @(Get-Process -Name MyDefrag -ErrorAction SilentlyContinue)
    if ($existing.Count -gt 0) {
        throw "MyDefrag is already running (PID $($existing.Id -join ', ')). Close it before running installed-runtime tests."
    }

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        throw 'Installed MyDefrag runtime tests require an elevated PowerShell session because MyDefrag.exe requests administrator privileges.'
    }

    $workingDirectory = Split-Path -Parent $EntryPath
    $debugLogPath = Join-Path $workingDirectory 'MyDefrag.debuglog'
    if (Test-Path -LiteralPath $debugLogPath) {
        Remove-Item -LiteralPath $debugLogPath -Force
    }

    $startInfo = New-Object System.Diagnostics.ProcessStartInfo
    $startInfo.FileName = $ExecutablePath
    $startInfo.Arguments = '-d 3 -r "{0}"' -f $EntryPath
    $startInfo.WorkingDirectory = $workingDirectory
    $startInfo.UseShellExecute = $false
    $process = $null
    $processId = $null
    $logText = ''
    try {
        $process = [System.Diagnostics.Process]::Start($startInfo)
        $processId = $process.Id

        $deadline = [DateTime]::UtcNow.AddSeconds($TimeoutSeconds)
        do {
            Start-Sleep -Milliseconds 100
            if (Test-Path -LiteralPath $debugLogPath -PathType Leaf) {
                $logText = Read-AllTextShared -Path $debugLogPath
                if ($logText -match 'Syntax error in script') {
                    break
                }
            }
        } while ([DateTime]::UtcNow -lt $deadline -and -not $process.HasExited)

        if ($logText -notmatch 'Syntax error in script') {
            $exitDetail = if ($process.HasExited) {
                " It exited with code $($process.ExitCode)."
            } else {
                ''
            }
            throw "MyDefrag did not write a syntax-error diagnostic within $TimeoutSeconds seconds.$exitDetail"
        }
    } finally {
        if ($process -and -not $process.HasExited -and $processId) {
            Stop-Process -Id $processId -Force -ErrorAction SilentlyContinue
            [void]$process.WaitForExit(5000)
        }
        if ($process) {
            $process.Dispose()
        }
    }

    if (Test-Path -LiteralPath $debugLogPath -PathType Leaf) {
        $logText = Read-AllTextShared -Path $debugLogPath
    }

    return [PSCustomObject]@{
        DebugLogPath = $debugLogPath
        LogText = $logText
    }
}

Describe 'MyDefrag feature - include processing' -Tags 'InstalledMyDefrag', 'MyDefragFeature', 'Include' {
    BeforeAll {
        $myDefragExecutable = Resolve-MyDefragExecutable
    }

    It 'does not count the include directive as an expanded-script line' {
        $caseRoot = Join-Path $TestDrive 'include-line-number'
        [void](New-Item -ItemType Directory -Path $caseRoot)
        $entryPath = Join-Path $caseRoot 'IncludeLineNumber.MyD'
        $includePath = Join-Path $caseRoot 'FirstInclude.MyDc'

        $entryText = @(
            '# entry line 1'
            '# entry line 2'
            '!include "FirstInclude.MyDc"!'
            '# entry line 4'
            ''
        ) -join "`r`n"
        $includeText = @(
            '# included line 1'
            '# included line 2'
            '# included line 3'
            'ThisIsNotAValidMyDefragKeyword()'
            ''
        ) -join "`r`n"
        Write-AsciiFile -Path $entryPath -Text $entryText
        Write-AsciiFile -Path $includePath -Text $includeText

        $result = Invoke-MyDefragSyntaxProbe `
            -ExecutablePath $myDefragExecutable `
            -EntryPath $entryPath

        $expectedErrorLine = 2 + 4
        $lineIfDirectiveWereCounted = $expectedErrorLine + 1
        if ($result.LogText -notmatch "Syntax error in script '[^']*IncludeLineNumber\.MyD' at line $expectedErrorLine column [0-9]+\.") {
            throw "Expected the included error on expanded line $expectedErrorLine. Debug log: $($result.DebugLogPath)"
        }
        if ($result.LogText -match "Syntax error in script '[^']*IncludeLineNumber\.MyD' at line $lineIfDirectiveWereCounted column") {
            throw "The include directive was incorrectly counted as expanded line $lineIfDirectiveWereCounted."
        }
        if ($result.LogText -notmatch '(?m)^\s*6\.\s+ThisIsNotAValidMyDefragKeyword\(\)\r?$') {
            throw 'MyDefrag did not render the included error text as expanded line 6.'
        }
    }

    It 'keeps an embedded include without a final CRLF on the current line' {
        $caseRoot = Join-Path $TestDrive 'embedded-no-final-crlf'
        [void](New-Item -ItemType Directory -Path $caseRoot)
        $entryPath = Join-Path $caseRoot 'EmbeddedInclude.MyD'
        $includePath = Join-Path $caseRoot 'EmbeddedNoFinalNewline.MyDc'

        $entryText = @(
            '# entry line 1'
            'SetVariable(IncludeProbe,"prefix!include "EmbeddedNoFinalNewline.MyDc"!suffix")'
            'ThisIsNotAValidMyDefragKeyword()'
            ''
        ) -join "`r`n"
        Write-AsciiFile -Path $entryPath -Text $entryText
        Write-AsciiFile -Path $includePath -Text 'middle'

        $includeBytes = [System.IO.File]::ReadAllBytes($includePath)
        if ($includeBytes.Length -eq 0 -or $includeBytes[-1] -in @(10, 13)) {
            throw 'The embedded include fixture must contain text and have no final CR or LF byte.'
        }

        $result = Invoke-MyDefragSyntaxProbe `
            -ExecutablePath $myDefragExecutable `
            -EntryPath $entryPath

        if ($result.LogText -notmatch "Syntax error in script '[^']*EmbeddedInclude\.MyD' at line 3 column [0-9]+\.") {
            throw "Expected the intentional error on line 3. Debug log: $($result.DebugLogPath)"
        }
        if ($result.LogText -notmatch '(?m)^\s*2\.\s+SetVariable\(IncludeProbe,"prefixmiddlesuffix"\)\r?$') {
            throw 'The embedded include introduced a line break or other characters instead of joining the current line exactly.'
        }
    }
}
