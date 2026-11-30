# Vm - Volume Management PowerShell Library

A TaylorDo utility and standalone-first, optionally MCP-enabled PowerShell
library for Windows volume inventory, backup, archiving, verification,
retention, and restoration.

## Table of Contents

- [Requirements](#requirements)
- [Register the live checkout](#register-the-live-checkout)
- [Import in the current session](#import-in-the-current-session)
- [Install the commands](#install-the-commands)
- [Configure a backup](#configure-a-backup)
- [Cancel an incomplete run](#cancel-an-incomplete-run)
- [Central backup log](#central-backup-log)
- [Initialize](#initialize)
- [Create backup runs](#create-backup-runs)
- [Create an archive point](#create-an-archive-point)
- [Inspect and verify](#inspect-and-verify)
- [Retention](#retention)
- [Restore](#restore)
- [Batch compatibility](#batch-compatibility)
- [MCP integration](#mcp-integration)
- [Current limits](#current-limits)

## Requirements

- Windows
- Windows PowerShell 5.1 or PowerShell 7+
- `robocopy.exe`
- Windows Script Host (`WScript.Shell`) for creating Explorer shortcuts
- Pester 3.4 or later only for running the included tests

## Register the live checkout

Run this once to make the checkout's module available from any project in
Windows PowerShell 5.1 and PowerShell 7:

```powershell
$manifest = 'D:\MdmTaylorDo\MdmDefrag\apps\Vm\VolumeManagement\VolumeManagement.psd1'
$registrar = 'D:\Script\Set-ProjectModuleRegistration.ps1'
& $registrar -ManifestPath $manifest -WhatIf
& $registrar -ManifestPath $manifest
```

The registrar reports `Created` for each new junction and `AlreadyPresent` on
repeat runs. It uses the current user's Documents folder, including folder
redirection, to locate `PowerShell\Modules` and `WindowsPowerShell\Modules`.
Both links point to live source. Use a checkout you trust.

Open a fresh PowerShell session from any directory and verify:

```powershell
Get-Module -ListAvailable -Name VolumeManagement |
    Select-Object Name, Version, Path
Get-Command Get-VmVolume
Get-Command Start-DToFBackup
@(Get-Command -Module VolumeManagement).Count
```

The expected version is `0.1.1`, with 18 exported functions after auto-loading.
PowerShell 7 can list both registration paths. Both point to the same manifest.
Open a new session or run `vm-import -Force` after editing functions already
loaded in a shell. If discovery fails, verify the intended user module
directory appears in `$env:PSModulePath` and check `Get-ExecutionPolicy -List`.
Use `VolumeManagement\Start-Backup --help` to select the module command
explicitly when a `Start-Backup.cmd` shim is also on `PATH`.
On this workstation, `D:\Script\Start-Backup.cmd` uses the copied TaylorDo
launcher if installed and falls back to the live checkout if it is missing.

To unregister, use the same manifest path:

```powershell
& $registrar -ManifestPath $manifest -State Absent -WhatIf
& $registrar -ManifestPath $manifest -State Absent
```

After moving a checkout, unregister using the original path and register
using the new path. For another project, pass the absolute path to its
`<ModuleName>\<ModuleName>.psd1`. If a destination is occupied by another module
or link, inspect the conflict before registering. Use `-ModuleRoots` only
when your PowerShell hosts already search specific custom module roots.

## Import in the current session

Use the project importer for a single shell, including one with no registration:

```powershell
& 'D:\MdmTaylorDo\MdmDefrag\apps\Vm\vm-import.ps1'
Get-Command -Module VolumeManagement
```

Pass `-Force` to reload or `-PassThru` to return the module object.

## Install the commands

Install `Start-Backup` and `vm-import` for the current Windows user:

```powershell
& 'D:\MdmTaylorDo\MdmDefrag\apps\Vm\Install-VolumeManagementCommands.ps1'
```

This creates a stable copy under `%LOCALAPPDATA%\TaylorDo\Vm`. The copied
importer loads `VolumeManagement\VolumeManagement.psd1` under its install
directory. The installer places the `Start-Backup` and `vm-import` shims in
`%LOCALAPPDATA%\TaylorDo\bin` and adds that directory to the user `PATH`.
Open a new terminal after the first installation. Re-run from the checkout to
update the installed commands. An upgrade retires the recognized 0.1.0 wrapper
files and stops if it finds a customized file at either former module path.

Choose **Custom** in the TaylorDo setup program to select the optional
**Volume Management (Vm)** component.

Verify it from any directory:

```powershell
Get-Command Start-Backup
Start-Backup --help
```

Import the full Volume Management PowerShell vocabulary into the current
session:

```powershell
vm-import
Get-Command -Module VolumeManagement
```

Use `vm-import -Force` to reload an existing import or add `-PassThru` to
return the imported module object.

Use `Get-Command vm-import -All` to identify which shim is selected if both a
development shim and an installed shim are on `PATH`. The ignored
`VolumeManagement-0.1.1.zip` is a historical artifact with an older module
inside. Use the checked-out module for registration, installation, and testing.

## Configure a backup

For a normal drive-to-drive backup, no configuration file is required:

```powershell
.\Start-Backup.cmd D: F:
```

Both volumes are optional and default to `D:` and `F:`:

```powershell
.\Start-Backup.cmd
.\Start-Backup.cmd D: F: --run-type Weekly
.\Start-Backup.cmd D: F: --run-type Archive
.\Start-Backup.cmd D: F: --run-type Archive --name before-upgrade
.\Start-Backup.cmd D: F: --force
.\Start-Backup.cmd D: F: --resume
.\Start-Backup.cmd D: F: --threads 16
.\Start-Backup.cmd D: F: -MT16
.\Start-Backup.cmd D:\Dev G: --run-type Daily
.\Start-Backup.cmd "D:\Project Files" G: --run-type Weekly
.\Start-Backup.cmd G: --source D:\Dev --source D:\Mdm --run-type Daily -MT16
```

The source may be a drive letter (D:), a drive root (D:\), or an absolute
directory path (D:\Dev). Quote a source containing spaces. The destination
remains a drive letter or drive root because Volume Management places its Vm
store and numbered payload directories at that destination volume's root.

Repeat --source to put multiple selected folders into one Daily, Weekly, or
other run. With --source, the single positional argument is the destination.
Each source receives a numbered payload folder and an Explorer shortcut. For
example, `D:\Dev` and `D:\Mdm` appear as `Data\D-Dev.lnk` and `Data\D-Mdm.lnk`,
opening separate payloads such as `G:\1` and `G:\2` under one dated run.

Selecting directories copies only those directory subtrees for the run. This
supports manually running Daily or Weekly backups only for folders known to
have changed. Each run still receives independent numbered payloads; this is
selective subtree backup, not block-level incremental backup or deduplication.

The command builds a temporary configuration. This is an example of a shortcut
for a drive-root backup:

```text
F:\Vm\MDM-TJ9DTHV\Daily\2026\07\22\Data\D.lnk
```

The actual payload uses the next free numbered directory at the volume root.
Open `F:\1\$Back.lnk` to return to the Vm run's `Data` folder. Volume Management
reserves `$Back.lnk` at each source root (case-insensitive) and skips any file or
directory with that name there. Nested entries with that name are backed up
normally. The generated backlink is excluded from the manifest and restores.

A run is published after both directions of shortcut are saved. If creation
fails, check that Windows Script Host is available and that the run and payload
folders are writable, then use `--resume`. A backlink in a `.creating` run may
keep pointing to the pending final path until publication. If a legacy incomplete
run already has an original `$Back.lnk` in its numbered payload, resume reports
the reserved-name conflict and preserves the entry.

Use `--what-if` to validate arguments and show the planned operation without
initializing the store or copying data. The copy first preserves files directly
in the source-volume root, then processes each immediate root directory and its
entire subtree as one job. Each directory is listed down the page while one
compact percentage bar shows the active directory. Detailed Robocopy output
remains in the run's `Logs` directory.

## Cancel an incomplete run

Stop an active backup with Ctrl+C first. Then preview cleanup of the incomplete
run, its recorded numbered payloads, and its resumable-state entry:

    Start-Backup G: --run-type Daily --cancel --what-if

Perform the cleanup without starting another backup:

    Start-Backup G: --run-type Daily --cancel

Cancellation reads the source and payload information from the incomplete
run's metadata, so --source is neither needed nor accepted. Use --name when
cancelling an Archive run. Future runs record their owning process ID, and
cancellation refuses cleanup while that process is still active.

When cancellation is requested without a date and today's run is absent, it
resolves the newest matching incomplete run. This allows a run interrupted
before midnight to be cancelled after midnight.

The blue PowerShell progress bar uses the active directory's total selected
bytes as its denominator. Robocopy's per-file percentages are converted into
cumulative directory bytes, so the bar advances across the whole directory
instead of restarting for each file. On resume, bytes already present in that
directory's payload initialize the bar.

When each root job completes, its final size is read from Robocopy's byte
summary and displayed with the cumulative total:

```text
      complete: MdmMcp - 28.42 GB | total 1.42 TB / 1.51 TB (94.04%)
```

For a drive-root source, the denominator is that source volume's used-byte
count. For a directory source, Volume Management recursively totals the
selected directory's files while applying configured directory and file
exclusions. Multiple directories on the same drive therefore do not count the
whole drive repeatedly. Filesystem changes during the run can still prevent the
final percentage from landing exactly on 100%. The cumulative byte count,
approximate percentage, completed root-job count, and last completed root name
are persisted in Run.json after every root job. Robocopy uses its raw-byte
summary so recorded sizes do not depend on locale-formatted display values.

If a run is interrupted, restart the same incomplete run with `--resume`:

```powershell
.\Start-Backup.cmd D: F: --resume
```

Resume reads the stored last-run pointer for the requested run type, restores
that run's original date and optional archive name, and reuses the numbered
payload already recorded by its `.creating` run. It does not use today's date
and does not allocate the next number. If the pointer or incomplete run metadata
is missing, resume stops instead of creating an empty current-date run. The
copy safely revisits completed root directories and Robocopy continues or skips
their existing files. Use `--force` only for a clean replacement; `--force` and
`--resume` are mutually exclusive.

Examples:

```powershell
# Last incomplete Daily run, even when it began on an earlier date
.\Start-Backup.cmd D: F: --resume

# Last incomplete Weekly run
.\Start-Backup.cmd D: F: --run-type Weekly --resume

# Last incomplete Archive run, regardless of name
.\Start-Backup.cmd D: F: --run-type Archive --resume

# Last incomplete Archive run stored for this name
.\Start-Backup.cmd D: F: --run-type Archive --name Test1 --resume
```

Resumable-run registry entries are stored below the machine's
`Vm\<machine>\State\Resumable` directory. Each run has its own entry, so a newer
completed or stale run cannot hide an older matching interrupted run. Resolution
is scoped by source identity, destination identity, run type, and optional
archive name.

## Central backup log

Basic commands and root-directory progress are also written to one machine-wide
log on the operating-system drive:

```text
C:\log\VolumeManagement-Backup.log
```

The drive is resolved from `%SystemDrive%`. The log records source and
destination identity, run type, resume resolution, original date and path,
root-level job numbers and names, Robocopy process IDs and exit codes,
verification, final rename, completion, and resumable failures. Per-run raw
Robocopy output remains in each run's `Logs` directory.

Archives use the supplied name directly:

```text
F:\Vm\MDM-TJ9DTHV\Archive\before-upgrade
```

For customized multi-source or retention settings, use a configuration file.

Copy and edit:

```text
VolumeManagement\Configuration\VolumeManagement.example.psd1
```

Set:

- `StoreRoot`
- source paths
- exclusions
- verification policy
- retention policy

## Initialize

```powershell
Initialize-VmVolumeStore -ConfigurationPath .\VolumeManagement.psd1
```

## Create backup runs

```powershell
New-VmBackupRun -ConfigurationPath .\VolumeManagement.psd1 -RunType Daily
New-VmBackupRun -ConfigurationPath .\VolumeManagement.psd1 -RunType Weekly
New-VmBackupRun -ConfigurationPath .\VolumeManagement.psd1 -RunType Monthly
New-VmBackupRun -ConfigurationPath .\VolumeManagement.psd1 -RunType Yearly
```

## Create an archive point

```powershell
New-VmArchivePoint `
    -ConfigurationPath .\VolumeManagement.psd1 `
    -Name 'before-abbotsford-sync' `
    -Reason 'Baseline before synchronization'
```

## Inspect and verify

```powershell
Get-VmStorageRun -ConfigurationPath .\VolumeManagement.psd1

Get-VmStorageRun -ConfigurationPath .\VolumeManagement.psd1 -Status Complete |
    Test-VmStorageRun
```

Use `-VerifyHashes` when SHA-256 manifests were enabled. Verification reads the
payload paths in `Run.json` and reports missing payloads even for empty sources.

## Retention

Preview first:

```powershell
Remove-VmExpiredStorageRun `
    -ConfigurationPath .\VolumeManagement.psd1 `
    -WhatIf
```

Archive points are never removed by retention.

## Restore

```powershell
$plan = New-VmRestorePlan `
    -RunPath 'E:\Vm\MACHINE\Daily\2026\07\18' `
    -DestinationPath 'D:\Restore-Test'

$plan | Restore-VmStorageRun -WhatIf
```

The preview lists each numbered payload and the subfolder it will restore to.
For example, the `D-Dev` payload restores into `D:\Restore-Test\D-Dev`. After
checking the mappings, run `$plan | Restore-VmStorageRun` to restore. Existing
files are preserved by default. To allow replacement, create the plan with
`New-VmRestorePlan -Overwrite`.

Use the updated module to restore both layouts. Restore reads `Run.json`
directly and works even when an Explorer shortcut is missing or broken. Legacy
completed runs can be restored in place, including any original root-level
`$Back.lnk` files they backed up.

## Batch compatibility

The `Batch` directory contains `.cmd` entry points. They launch the PowerShell module but preserve a batch-oriented operational surface for Volume Management scheduling and legacy workflows.

## MCP integration

```powershell
Export-VmMcpCapability -Path .\volume-management.capability.json
```

The descriptor defines a future adapter boundary. MCP is not required to install or use the module.

## Current limits

- Version 0.1 creates complete filesystem copies for each run; it does not yet implement deduplication or hard-link snapshot optimization.
- It does not yet use VSS for open-file snapshots.
- It does not yet integrate link repair, filesystem indexing, synchronization, or Volume Management disk optimization.
- Restore is intentionally conservative.
