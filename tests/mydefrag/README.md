# Installed MyDefrag Tests

This category contains integration tests that run the installed MyDefrag
engine. It is separate from static TaylorDo tests because it depends on
machine-local software and observes MyDefrag's own runtime diagnostics.

## Broad feature exercise

`Invoke-MyDefragFeatureExercise.ps1` provides a fast, parser-only exercise of
the documented MyDefrag 4.3.1 script-language families. It inventories more
than 100 feature forms across script structure, volume predicates and actions,
file predicates and actions, settings, expressions, operators, macros, and
includes.

The default invocation is non-executing and only returns the coverage
inventory:

```powershell
.\tests\mydefrag\Invoke-MyDefragFeatureExercise.ps1
```

Preview the real-engine command boundary without launching MyDefrag or writing
temporary fixtures:

```powershell
.\tests\mydefrag\Invoke-MyDefragFeatureExercise.ps1 -Execute -WhatIf
```

Run the parser exercise from an Administrator Windows PowerShell session:

```powershell
.\tests\mydefrag\Invoke-MyDefragFeatureExercise.ps1 -Execute
```

MyDefrag documents that it checks an entire script before running it. The
generated exercise intentionally ends with an invalid statement. Success means
MyDefrag reports that exact final line, proving all preceding feature forms
parsed while preventing every volume action, file action, external program,
shutdown option, and other setting from executing. The harness also selects no
volume as a second safety boundary, refuses to start while another MyDefrag
process exists, stops only the process it launches, and removes its temporary
fixture after success. Use `-KeepArtifacts` to retain a successful fixture;
failed fixtures are retained automatically for diagnosis.

This is broad parser coverage, not proof of disk-operation semantics. Any
future runtime exercise of defragmentation, sorting, journal, dismount, or
power-management behavior should use a disposable test volume and a separate
explicit authorization boundary.

## Feature tests

The `feature` directory groups tests of MyDefrag language features. The first
feature area is include processing:

- the include directive does not consume an expanded-script line number;
- an include embedded in a line, whose file has no final CRLF, contributes
  only its bytes to the current line.

All tests in this installed-runtime category use the Pester tag
`InstalledMyDefrag`. The initial tests also use `MyDefragFeature` and `Include`.

The tests create intentionally invalid scripts in Pester's temporary test
drive. MyDefrag stops while parsing them, before any volume action can run.
Each test reads `MyDefrag.debuglog` and stops only the MyDefrag process that the
test itself started. Do not run this category while another MyDefrag instance
is active.

## Prerequisites

- Windows PowerShell 5.1;
- Pester 3.4 or later;
- an elevated PowerShell session, required by the MyDefrag executable manifest;
- an installed MyDefrag runtime, normally at
  `C:\Program Files\MyDefrag v4.3.1\MyDefrag.exe`.

## Run the include tests

From the repository root:

```powershell
powershell.exe -NoLogo -NoProfile -NonInteractive -Command "Import-Module Pester; Invoke-Pester -Script '.\tests\mydefrag\feature\Include.Tests.ps1' -Verbose"
```

When more installed-runtime tests have been added, run the entire category by
tag:

```powershell
powershell.exe -NoLogo -NoProfile -NonInteractive -Command "Import-Module Pester; Invoke-Pester -Script '.\tests\mydefrag' -Tag InstalledMyDefrag -Verbose"
```

Run PowerShell as Administrator, then use the command above. It should report
two passing tests. A missing runtime, non-elevated session, or already running
MyDefrag instance is reported as a test failure rather than silently skipping
installed-runtime coverage.
