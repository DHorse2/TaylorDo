# Vm - Volume Management PowerShell Library

A TaylorDo utility and standalone-first, optionally MCP-enabled PowerShell
library for Windows volume inventory, backup, archiving, verification,
retention, and restoration.

## Requirements

- Windows
- Windows PowerShell 5.1 or PowerShell 7+
- `robocopy.exe`
- Pester 3.4 or later only for running the included tests

## Install for the current user

Copy the `VolumeManagement` module directory into:

```text
%USERPROFILE%\Documents\WindowsPowerShell\Modules\
```

or import it directly:

```powershell
Import-Module .\VolumeManagement\VolumeManagement.psd1 -Force
```

## Install the commands

Install `Start-Backup` and `vm-import` for the current Windows user:

```powershell
.\Install-VolumeManagementCommands.ps1
```

The app-owned `vm-import.ps1` sits beside `VolumeManagement.psd1` and resolves
the module from that location. The installer copies the command and module below
`%LOCALAPPDATA%\TaylorDo\Vm` and puts the `Start-Backup` and `vm-import`
command shims in `%LOCALAPPDATA%\TaylorDo\bin`; the `vm-import` shim delegates
to the app-owned importer and contains no module path of its own. The installer
adds the command directory to the user `PATH`; open a new terminal after the
first installation. Re-running the installer updates the installed commands.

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
Each source receives its own numbered payload and readable data link. For
example, D:\Dev and D:\Mdm appear as Data\D-Dev and Data\D-Mdm, linking to
separate payloads such as G:\1 and G:\2 under one dated run.

Selecting directories copies only those directory subtrees for the run. This
supports manually running Daily or Weekly backups only for folders known to
have changed. Each run still receives independent numbered payloads; this is
selective subtree backup, not block-level incremental backup or deduplication.

The command builds a temporary configuration. It keeps the readable run data
link at:

```text
F:\Vm\MDM-TJ9DTHV\Daily\2026\07\22\Data\D
```

The actual payload uses the next free numbered directory at the volume root,
such as `F:\1`, `F:\2`, or `F:\3`. `Data\D` is a junction to that payload,
so copied file paths stay short without losing the readable run layout.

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

Use `-VerifyHashes` when SHA-256 manifests were enabled.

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
