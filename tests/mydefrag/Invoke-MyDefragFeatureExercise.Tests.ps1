# Safety and inventory tests for the MyDefrag feature-exercise harness.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$harnessPath = Join-Path $PSScriptRoot 'Invoke-MyDefragFeatureExercise.ps1'

Describe 'MyDefrag feature-exercise harness' {
    It 'has valid PowerShell syntax' {
        $tokens = $null
        $parseErrors = $null
        [void][System.Management.Automation.Language.Parser]::ParseFile(
            $harnessPath,
            [ref]$tokens,
            [ref]$parseErrors)
        if (@($parseErrors).Count -ne 0) {
            throw "PowerShell parser errors: $($parseErrors.Message -join '; ')"
        }
    }

    It 'defaults to inventory mode without launching MyDefrag' {
        $beforeProcessIds = @(Get-Process -Name MyDefrag -ErrorAction SilentlyContinue | ForEach-Object Id)
        $result = & $harnessPath
        $afterProcessIds = @(Get-Process -Name MyDefrag -ErrorAction SilentlyContinue | ForEach-Object Id)

        if ($result.Mode -ne 'Inventory') {
            throw "Expected Inventory mode, found '$($result.Mode)'."
        }
        if ($result.ExecuteRequested -or $result.EngineLaunched -or $result.DiskActionsExecuted) {
            throw 'The default invocation crossed the non-executing inventory boundary.'
        }
        if ($result.FeatureCount -lt 100) {
            throw "Expected broad documented-feature coverage, found only $($result.FeatureCount) entries."
        }
        $familyTotal = 0
        foreach ($family in @($result.FeatureFamilies)) {
            $familyTotal += $family.Count
        }
        if ($familyTotal -ne $result.FeatureCount) {
            throw "Feature-family total $familyTotal does not match reported count $($result.FeatureCount)."
        }
        if (@(Compare-Object $beforeProcessIds $afterProcessIds).Count -ne 0) {
            throw 'The inventory invocation changed the set of running MyDefrag processes.'
        }
    }

    It 'honors WhatIf without creating a temporary exercise directory' {
        $temporaryPattern = Join-Path ([System.IO.Path]::GetTempPath()) 'MyDefragFeatureExercise-*'
        $beforeDirectories = @(Get-ChildItem -Path $temporaryPattern -Directory -ErrorAction SilentlyContinue | ForEach-Object FullName)
        $pipelineOutput = @(& $harnessPath -Execute -WhatIf)
        $result = @($pipelineOutput | Where-Object {
                $_ -and $_.PSObject.Properties['Mode']
            } | Select-Object -Last 1)[0]
        $afterDirectories = @(Get-ChildItem -Path $temporaryPattern -Directory -ErrorAction SilentlyContinue | ForEach-Object FullName)

        if (-not $result -or $result.Mode -ne 'WhatIf') {
            throw 'The -Execute -WhatIf invocation did not return a WhatIf summary.'
        }
        if ($result.EngineLaunched -or $result.ParserReachedSentinel -or $result.DiskActionsExecuted) {
            throw 'The WhatIf invocation reported runtime execution.'
        }
        if (@(Compare-Object $beforeDirectories $afterDirectories).Count -ne 0) {
            throw 'The WhatIf invocation created or removed a temporary feature-exercise directory.'
        }
    }

    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        It 'fails explicitly before launch when execution is requested without elevation' {
            $caught = $null
            try {
                & $harnessPath -Execute
            } catch {
                $caught = $_
            }
            if (-not $caught) {
                throw 'Expected the non-elevated execution request to fail.'
            }
            if ($caught.Exception.Message -notmatch 'requires an elevated PowerShell session') {
                throw "Unexpected non-elevated diagnostic: $($caught.Exception.Message)"
            }
        }
    }
}
