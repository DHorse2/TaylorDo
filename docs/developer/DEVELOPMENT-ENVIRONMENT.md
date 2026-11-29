# TaylorDo Development Environment

## Purpose

This document defines the required authoring environment for TaylorDo source
maintenance and original development. It does not describe the smaller set of
requirements for an end user who only runs an already prepared TaylorDo
installation.

## Table of Contents

- [Required Maintainer Toolchain](#required-maintainer-toolchain)
- [Why the Toolchain Is Required](#why-the-toolchain-is-required)
- [Installation](#installation)
- [Open the TaylorDo Workspace](#open-the-taylordo-workspace)
- [Verify the Environment](#verify-the-environment)
- [MyDefrag Runtime](#mydefrag-runtime)
- [Repository and Related Project Tests](#repository-and-related-project-tests)
- [Maintainer Workflow](#maintainer-workflow)
- [User and Maintainer Requirements](#user-and-maintainer-requirements)
- [Related Documentation](#related-documentation)

## Required Maintainer Toolchain

Official TaylorDo maintenance and original development require both of these
components:

- VSCodium, used as the supported editor and extension host.
- MyDefrag Syntax (`macrodm.mydefrag-syntax`), used to author, inspect, compose,
  and validate MyDefrag `.MyD`, `.MyDc`, and `.MyDs` files.

The MyDefrag Syntax source repository is a separate project. On the current
development machine its checkout is:

```text
D:\Script\MyDefrag-syntax
```

That path is a local convention, not a requirement for other machines. A
maintainer may use another location, but must install the extension into
VSCodium and keep the TaylorDo and MyDefrag Syntax versions compatible.

Visual Studio Code may be supported by the extension itself, but it does not
replace VSCodium in the official TaylorDo maintenance environment.

## Why the Toolchain Is Required

TaylorDo is primarily a MyDefrag policy and script system. Its source is a
large include graph rather than a conventional compiled application alone.
Plain-text editing does not provide enough assurance that include paths,
language constructs, and composed scripts remain valid.

MyDefrag Syntax supplies the language-aware capabilities needed for this work:

- syntax highlighting and language identification;
- diagnostics and error reporting;
- recursive include resolution;
- composed-script preview;
- navigation through the script library;
- validation before packaging or release.

VSCodium supplies the supported host for those capabilities and the workspace
in which TaylorDo is maintained.

## Installation

### Install VSCodium

Install a current x64 VSCodium release that satisfies the engine requirement
declared by the MyDefrag Syntax extension.

Confirm that the command-line launcher is available:

```powershell
codium --version
```

If `codium` is not on `PATH`, use the full path to `codium.cmd`. A standard
machine-wide Windows installation normally provides it under:

```text
C:\Program Files\VSCodium\bin\codium.cmd
```

### Obtain MyDefrag Syntax

Obtain the separate MyDefrag Syntax repository and follow its own build and
installation instructions. For the current checkout, those instructions are
in:

```text
D:\Script\MyDefrag-syntax\docs\install.md
```

Use a VSIX produced by the intended MyDefrag Syntax source revision. Do not
assume that an older installed extension matches the current source checkout.

### Install the Extension in VSCodium

Build the VSIX from the selected source revision and install that exact output.
The following command works with the current development-machine checkout and
stops instead of silently reusing an older package when packaging fails:

```powershell
Push-Location 'D:\Script\MyDefrag-syntax'
try {
    $packageStartedAt = [DateTime]::UtcNow
    npm run pack:vsix
    if ($LASTEXITCODE -ne 0) {
        throw "MyDefrag Syntax VSIX packaging failed with exit code $LASTEXITCODE."
    }

    $vsixPath = Join-Path (Get-Location) `
        'artifacts\mydefrag-syntax-Release.vsix'
    if (-not (Test-Path -LiteralPath $vsixPath -PathType Leaf)) {
        throw "Packaging did not produce the expected VSIX: $vsixPath"
    }

    $vsix = Get-Item -LiteralPath $vsixPath
    if ($vsix.LastWriteTimeUtc -lt $packageStartedAt.AddSeconds(-2)) {
        throw "The VSIX was not refreshed by this packaging run: $vsixPath"
    }

    codium --install-extension $vsix.FullName --force
    if ($LASTEXITCODE -ne 0) {
        throw "VSCodium extension installation failed with exit code $LASTEXITCODE."
    }
} finally {
    Pop-Location
}
```

Confirm the installed identifier and version:

```powershell
codium --list-extensions --show-versions |
    Select-String '^macrodm\.mydefrag-syntax@'
```

The reported version should match the MyDefrag Syntax revision selected for
TaylorDo development.

## Open the TaylorDo Workspace

Open the repository root in VSCodium so that diagnostics and include handling
operate with the intended workspace context:

```powershell
codium "D:\MdmTaylorDo\MdmDefrag"
```

Do not treat the legacy Visual Studio solution as the authoritative entry
point for MyDefrag script development. VSCodium with MyDefrag Syntax is the
authoritative script-authoring environment.

## Verify the Environment

Before changing TaylorDo scripts:

1. Open a `.MyD` or `.MyDc` file.
2. Confirm that its language mode is `MyDefrag Script`.
3. Run `MyDefrag: Open Settings`.
4. Confirm that `MyDefrag Diagnostics` is available in Explorer.
5. Run `MyDefrag: Open Preview` on a representative entry script.
6. Review diagnostics and the recursively composed preview before release.

An installed extension entry alone is not sufficient. Language activation,
diagnostics, and preview must all work in the TaylorDo workspace.

## MyDefrag Runtime

MyDefrag Syntax is an authoring and validation dependency. It does not execute
disk optimization. Runtime testing also requires the supported MyDefrag engine
and a deliberately selected safe test volume.

Do not test optimization scripts against production or irreplaceable data.
Review the composed script and selected volume before invoking MyDefrag.

## Repository and Related Project Tests

Run TaylorDo commands from `D:\MdmTaylorDo\MdmDefrag` in Windows PowerShell
5.1 unless a command says otherwise. The current tests support Pester 3.4 or
later. Confirm the available version before the first run:

```powershell
Get-Module -ListAvailable Pester |
    Sort-Object Version -Descending |
    Select-Object -First 1 Name, Version, Path
```

The expected result on the current development machine is Pester 3.4.0. The
commands below use `-EnableExit` where no caller-side cleanup is required so a
failed test produces a nonzero process exit code for scripts and continuous
integration.

### MyDefrag feature-exercise inventory and WhatIf

The feature exercise is non-executing by default. It inventories 148 documented
MyDefrag language forms without creating a fixture or launching MyDefrag:

```powershell
.\tests\mydefrag\Invoke-MyDefragFeatureExercise.ps1
```

Expected result:

- `Mode` is `Inventory`;
- `FeatureCount` is `148`;
- `EngineLaunched` and `DiskActionsExecuted` are `False`.

Exercise the PowerShell `ShouldProcess` boundary without starting MyDefrag:

```powershell
.\tests\mydefrag\Invoke-MyDefragFeatureExercise.ps1 -Execute -WhatIf
```

Expected result:

- PowerShell prints the proposed parser-only action;
- `Mode` is `WhatIf`;
- no `MyDefragFeatureExercise-*` temporary directory is created;
- no MyDefrag process or disk action is started.

Run the harness regression tests without elevation:

```powershell
powershell.exe -NoLogo -NoProfile -NonInteractive -Command "Import-Module Pester; Invoke-Pester -Script '.\tests\mydefrag\Invoke-MyDefragFeatureExercise.Tests.ps1' -Verbose -EnableExit"
```

The current suite contains four tests. They validate PowerShell syntax,
inventory-only default behavior, the no-write WhatIf boundary, and explicit
rejection of a non-elevated execution request.

### TaylorDo installer ownership tests

Run the static NSIS ownership-contract regression tests:

```powershell
powershell.exe -NoLogo -NoProfile -NonInteractive -Command "Import-Module Pester; Invoke-Pester -Script '.\TaylorDoVs0_5\src\Commands\Install\TaylorDoSetupFull.Tests.ps1' -Verbose -EnableExit"
```

The current suite contains two tests. It reads
`TaylorDoSetupFull.nsi`; it does not compile the installer, launch an installer
or uninstaller, change the registry, or modify the installed MyDefrag runtime.
The expected result is two passing tests.

### Volume Management tests

Run the Volume Management Pester suite when a filesystem drive named `F:` is
available:

```powershell
powershell.exe -NoLogo -NoProfile -NonInteractive -Command "Import-Module Pester; Invoke-Pester -Script '.\apps\Vm\Tests\VolumeManagement.VolumeManagement.Tests.ps1' -Verbose -EnableExit"
```

The current suite contains 40 tests and does not perform a real Robocopy
backup. Two path-layout tests intentionally resolve `F:\`; on a machine without
an `F:` drive, those tests fail with `DriveNotFoundException` even though the
remaining tests pass.

Use this complete wrapper when `F:` is absent. It maps `F:` to a uniquely named
temporary directory only for the current PowerShell process, runs the suite,
removes the mapping, verifies the cleanup target, removes that temporary
directory, and then returns a failing exit code if Pester reported failures:

```powershell
$ErrorActionPreference = 'Stop'
Import-Module Pester

$temporaryRoot = Join-Path ([IO.Path]::GetTempPath()) `
    ('TaylorDoVmTests-' + [Guid]::NewGuid().ToString('N'))
$temporaryBase = [IO.Path]::GetFullPath([IO.Path]::GetTempPath()).TrimEnd('\') + '\'
$createdFDrive = $false
$result = $null

[void](New-Item -ItemType Directory -Path $temporaryRoot)
try {
    if (-not (Get-PSDrive -Name F -ErrorAction SilentlyContinue)) {
        [void](New-PSDrive -Name F -PSProvider FileSystem `
            -Root $temporaryRoot -Scope Global)
        $createdFDrive = $true
    }

    $result = Invoke-Pester `
        -Script '.\apps\Vm\Tests\VolumeManagement.VolumeManagement.Tests.ps1' `
        -Verbose `
        -PassThru
} finally {
    if ($createdFDrive) {
        Remove-PSDrive -Name F -Scope Global -Force
    }

    $resolvedTemporaryRoot = [IO.Path]::GetFullPath($temporaryRoot)
    $expectedLeaf = Split-Path -Leaf $resolvedTemporaryRoot
    if (-not $resolvedTemporaryRoot.StartsWith(
            $temporaryBase,
            [StringComparison]::OrdinalIgnoreCase) -or
        $expectedLeaf -notlike 'TaylorDoVmTests-*') {
        throw "Refusing to remove unexpected test path: $resolvedTemporaryRoot"
    }

    [IO.Directory]::Delete($resolvedTemporaryRoot, $true)
}

if (-not $result -or $result.FailedCount -ne 0) {
    exit 1
}
```

The expected result is 40 passing tests, zero failures, removal of the
process-local `F:` mapping when the wrapper created it, and removal of the
temporary directory.

### Installed MyDefrag parser tests

The commands in this subsection require an Administrator Windows PowerShell
session because the installed `MyDefrag.exe` manifest requests elevation.
Close every existing MyDefrag process first. These are parser diagnostics, not
disk-optimization tests.

Run the broad feature parser probe:

```powershell
.\tests\mydefrag\Invoke-MyDefragFeatureExercise.ps1 -Execute
```

The harness creates an isolated temporary script containing the 148 inventoried
feature forms and an intentional invalid final statement. MyDefrag documents
that it checks the complete script before executing it. Success requires the
debug log to identify that exact final line. The harness also uses a volume
selection that cannot match, stops only the process it launched, and removes
its temporary fixture after success. `ParserReachedSentinel` should be `True`
and `DiskActionsExecuted` should remain `False`.

Run the two installed-engine include diagnostics:

```powershell
powershell.exe -NoLogo -NoProfile -NonInteractive -Command "Import-Module Pester; Invoke-Pester -Script '.\tests\mydefrag\feature\Include.Tests.ps1' -Verbose -EnableExit"
```

Run every installed-runtime test carrying the `InstalledMyDefrag` tag:

```powershell
powershell.exe -NoLogo -NoProfile -NonInteractive -Command "Import-Module Pester; Invoke-Pester -Script '.\tests\mydefrag' -Tag InstalledMyDefrag -Verbose -EnableExit"
```

The include suite uses temporary ASCII fixtures, expects two passing tests,
reads `MyDefrag.debuglog`, and terminates only the MyDefrag process started by
the test. A missing runtime, non-elevated session, or existing MyDefrag process
is an explicit failure rather than a skipped test.

### MyDefrag Syntax project tests

MyDefrag Syntax is a separate project. Run its tests from the current checkout
instead of from the TaylorDo repository:

```powershell
Push-Location 'D:\Script\MyDefrag-syntax'
try {
    npm test
} finally {
    Pop-Location
}
```

`npm test` currently selects the `Fast` suite. Use these exact commands to
inspect or broaden coverage:

```powershell
Push-Location 'D:\Script\MyDefrag-syntax'
try {
    npm run test:list
    npm run test:scripts
    npm run test:parser
    npm run test:diagnostics
    npm run test:all
} finally {
    Pop-Location
}
```

- `test:list` lists the suites recognized by the shared test runner.
- `test:scripts` checks MyDefrag script syntax behavior.
- `test:parser` runs parser-focused tests.
- `test:diagnostics` runs language-diagnostic tests.
- `test:all` is the broadest and slowest available suite.

TaylorDo validation results must identify which command ran, its pass/fail
counts, whether the shell was elevated, whether a temporary `F:` mapping was
used, and whether any installed-runtime test was intentionally deferred.

## Maintainer Workflow

Use this minimum workflow for script changes:

1. Confirm the VSCodium and MyDefrag Syntax versions.
2. Open the TaylorDo repository root in VSCodium.
3. Make the change in the owning `.MyD`, `.MyDc`, or `.MyDs` source file.
4. Resolve new diagnostics.
5. Inspect the composed preview and its include paths.
6. Run repository-specific static validation and tests.
7. Test runtime behavior only on an approved disposable or recoverable volume.
8. Record tool versions and validation results with the change.

## User and Maintainer Requirements

| Activity | VSCodium | MyDefrag Syntax | MyDefrag runtime |
| --- | --- | --- | --- |
| Run a prepared TaylorDo installation | No | No | Yes |
| Change TaylorDo configuration scripts | Required | Required | Required for runtime testing |
| Maintain TaylorDo source | Required | Required | Required for runtime testing |
| Perform original TaylorDo development | Required | Required | Required for runtime testing |
| Develop MyDefrag Syntax itself | Required | Run from source or install a VSIX | Optional for language-only tests |

## Related Documentation

- [Developer documentation index](README.md)
- [Installed MyDefrag test guide](../../tests/mydefrag/README.md)
- [TaylorDo, MyDefrag, and Volume Management review](TaylorDoMyDefragVolumeManagementReview.md)
- [Volume Management architecture](../../apps/Vm/docs/ARCHITECTURE.md)
