# TaylorDo, MyDefrag, and Volume Management Review

Review date: 2026-10-22

Document status: Accepted

Accepted for: Current project phase and ToDo

Review type: design, code, implementation, packaging, documentation, and
validation review

Overall status: Significant open defects; not release-ready as an integrated
TaylorDo distribution

## Contents

- [Executive Summary](#executive-summary)
- [Status Definitions](#status-definitions)
- [Scope and Method](#scope-and-method)
- [System Model](#system-model)
- [Strengths](#strengths)
- [Review Items](#review-items)
- [Validation Results](#validation-results)
- [Recommended Repair Order](#recommended-repair-order)
- [Release Assessment](#release-assessment)

## Executive Summary

This review is the accepted assessment, repair, and ToDo baseline for the
current project phase. Acceptance establishes the document as the current
project record; it does not change the open status of individual findings or
the release assessment.

The intended architecture is sound when the components are assigned clear
roles:

```text
Volume Management and other orchestration
                |
                +---- TaylorDo policy, configuration, and scheduling
                |            |
                |            +---- MyDefrag execution engine
                |
                +---- Other utilities, including WinSimLink

VSCodium + MyDefrag Syntax ---- authoring and validation only
```

Volume Management logically sits above TaylorDo/MyDefrag and peer utilities
such as WinSimLink. It is useful orchestration, but it is not central to the
TaylorDo optimization algorithm and should remain optional. The current Volume
Management code follows that standalone-first direction and does not have a
direct runtime dependency on TaylorDo, MyDefrag, WinSimLink, or MCP.

TaylorDo is primarily a MyDefrag script library, configuration system, and
installer. `TaylorDoConfig.exe` owns TaylorDo configuration. Volume Management
has a separate configuration model. `TaylorDoUi` is therefore a stale,
redundant marker/prototype, not the TaylorDo product or a release component.
Its build failure is repository hygiene evidence and is not a failure of the
core TaylorDo script design.

The release-significant TaylorDo problems are in the active script, preview,
and packaging paths. Windows associates `.MyD` files with MyDefrag, so opening
or starting a `.MyD` file triggers MyDefrag execution. It is therefore the
intended executable entry script and, when launched, the ultimate parent of its
include graph.
`.MyDc` identifies an include component and `.MyDs` identifies a selection
include component, but MyDefrag permits an include target to have any extension,
including `.MyD` or `.txt`. The earlier claim that `.MyD`-to-`.MyD` includes
are invalid has therefore been withdrawn (`Td-02`). `DefragAnyDisk.MyD` still
requests a target that does not exist under its explicit
`DefragAnyVolume.MyDc` name (`Td-01`). The preprocessors also lose the main
`.MyD` entry directory while resolving nested include paths and can return
success for invalid output (`Td-03`, `Dev-03`) or loop indefinitely (`Td-04`).
The installer has ordering, deployment, and ownership defects (`Td-05` through
`Td-07`).

Volume Management has the strongest implementation discipline of the reviewed
components: it has explicit public/private boundaries, resumable run metadata,
atomic completion, path checks around payload deletion, and 40 passing Pester
tests. It nevertheless has two high-impact correctness defects in restore and
multi-source resume behavior (`Vm-01`, `Vm-02`), plus validation and
verification gaps (`Vm-03` through `Vm-05`).

Maintenance and original development of TaylorDo require VSCodium and the
separate MyDefrag Syntax extension. That requirement is now explicit in
[the development environment guide](DEVELOPMENT-ENVIRONMENT.md) (`Dev-02`),
although the installed extension version trails its source checkout (`Dev-01`)
and the source preview resolver does not yet honor TaylorDo's entry-based path
model (`Dev-03`).

## Status Definitions

| Status | Meaning |
| --- | --- |
| Confirmed - Open | Source or executed validation confirms the item; no code fix was made in this review. |
| Validated - Passing | The reviewed behavior passed the stated validation. |
| Documented - Complete | The documentation change requested by this review has been made. |
| Design position - Confirmed | The intended component responsibility is established; implementation may still need cleanup. |
| Corrected - Not a defect | Later evidence or clarification shows that the earlier interpretation was incorrect. |
| Proposed - Not implemented | This is a recommendation, not current behavior. |
| Not runtime-tested | Static evidence exists, but exercising the behavior would risk real storage or installation state. |

Item references use the compact `Ab-99` form, such as `Td-01`, `Vm-01`,
`Dev-01`, and `Doc-01`. Repair recommendations identify the review items they
are intended to fix.

## Scope and Method

The review covered:

- `TaylorDoVs0_5`, including MyDefrag scripts, batch utilities, the PowerShell
  preprocessor, NSIS sources, scheduling commands, and the legacy project file;
- `TaylorDoUi` only to determine whether it is an active component;
- `MdmDefrag.sln` and its project references;
- `apps/Vm`, including the Volume Management module, launchers, documentation,
  configurations, and Pester tests;
- the installed MyDefrag engine and bundled installer metadata without running
  a disk optimization or installer;
- the separate `D:\Script\MyDefrag-syntax` checkout and installed VSCodium
  extension version;
- developer documentation in `docs/developer`.

Static inspection was combined with targeted builds, Pester tests, PowerShell
parser checks, include-graph checks, and a preprocessor run. MyDefrag disk
operations, TaylorDo installation/uninstallation, scheduled-task mutation, and
real backup/restore operations were intentionally not executed.

## System Model

### TaylorDo

TaylorDo owns storage-optimization policy expressed as MyDefrag scripts. It
also owns its configuration executable, volume classification, scheduling,
installation, and reporting. The meaningful product source is primarily the
script tree under `TaylorDoVs0_5/src` plus `TaylorDoConfig.exe`, not the stale
WinForms marker (`Td-08`). Script composition and packaging remain the active
product risks (`Td-01` and `Td-03` through `Td-07`).

### TaylorDo Script File Contract

TaylorDo signals an intended semantic role through the filename extension:

| Extension | TaylorDo role |
| --- | --- |
| `.MyD` | Windows-associated MyDefrag execution entry and ultimate parent when launched |
| `.MyDc` | Include component; not a Windows-associated execution entry |
| `.MyDs` | File-selection include component; not a Windows-associated execution entry |

This contract is stated in
`TaylorDoVs0_5/src/$ TaylorDo Analyst Readme.md:369` through `:379`. MyDefrag's
generic include macro can insert a file regardless of its extension; the
bundled help explicitly demonstrates `snippet.txt`. The extension communicates
the file's intended role, not whether it is eligible to be included. A `.MyD`
file can therefore be both a Windows-launchable MyDefrag entry and a valid
include target. On the reviewed machine, `assoc .myd` resolves to
`MyDefrag v4.3.1`, whose Windows open command invokes `MyDefrag.exe -r` with the
selected file. The bundled examples directory contains 22 `.MyD` scripts and
no `.MyDc` files; that inventory confirms the normal runnable extension but
does not restrict include targets.

The bundled MyDefrag help states that include paths use the same lookup rules
as `RunScript`, whose search includes the directory of the main script. The
TaylorDo component tree is authored against that main-entry directory. Nested
includes, regardless of their extension, must therefore retain the original
launched `.MyD` entry context. Rebasing each path to the directory of the
currently expanded child produces false paths such as `Settings/Settings` and
`Zone/Zone`.

### MyDefrag

MyDefrag is the external execution engine. TaylorDo supplies policy and inputs;
MyDefrag performs the actual filesystem optimization. The engine should be
treated as a separately owned runtime dependency, even when its installer is
bundled for convenience.

### MyDefrag Syntax and VSCodium

MyDefrag Syntax is the required authoring, diagnostics, include-composition,
and validation environment hosted in VSCodium. It is a development dependency,
not part of the end-user runtime call chain. Its preview implementation is the
right place for language-aware composition, but its current include-base logic
must be corrected before its preview can be treated as authoritative for the
TaylorDo tree (`Dev-03`).

### Volume Management

Volume Management is a standalone-first PowerShell orchestration and backup
utility with its own configuration. Logically it can coordinate storage
workflows above TaylorDo/MyDefrag and peer tools such as WinSimLink. It should
communicate through stable contracts and artifacts rather than becoming a
required dependency of those lower-level utilities. The current open defects
are internal restore, resume, verification, and validation issues (`Vm-01`
through `Vm-05`), not cross-product dependency failures.

### TaylorDo UI Marker

`TaylorDoUi` is a stale marker/prototype. It is redundant because TaylorDo
configuration is handled by `TaylorDoConfig.exe`, while Volume Management owns
separate configuration. It is not an operational control plane and should not
participate in the active build or release path (`Td-08`, `Td-09`).

## Strengths

### S-01 Clear policy-engine separation

Status: Design position - Confirmed

TaylorDo's script-oriented design keeps optimization policy separate from the
MyDefrag execution engine. This is the correct basic boundary for maintaining
and reviewing storage policy without reimplementing filesystem movement.

### S-02 Volume Management run lifecycle

Status: Validated - Passing

Volume Management isolates incomplete runs in `.creating` directories, records
`Run.json`, creates JSON Lines manifests, and atomically renames completed run
directories. Its default copy path avoids Robocopy `/MIR`, and destructive
public operations expose `ShouldProcess`/`-WhatIf` behavior.

### S-03 Volume Management module structure

Status: Validated - Passing

The module has a readable public/private split and a dependency-free capability
description. All module PowerShell files parsed without syntax errors, and all
40 existing Pester tests passed.

### S-04 Development tooling exists as a separate concern

Status: Documented - Complete

MyDefrag Syntax already provides the right language-specific place for
diagnostics and recursive preview. The TaylorDo documentation now states that
VSCodium plus MyDefrag Syntax is required for source maintenance and original
development. The separation is sound even though the current preview resolver
still requires the correction in `Dev-03`.

## Review Items

### Td-01 Representative entry names a missing include target

Severity: High

Status: Confirmed - Open

Evidence: `TaylorDoVs0_5/src/$ TaylorDo Analyst Readme.md:369` through `:379`,
`TaylorDoVs0_5/src/Scripts/DefragAnyDisk.MyD:22`, and the generated preprocess
artifact at lines 846, 1227, and 1850.

Running `mydefrag-preprocess.ps1` against
`TaylorDoVs0_5/src/Scripts/DefragAnyDisk.MyD` completed with exit code zero but
embedded three missing-file errors in the generated output:

- two settings paths were incorrectly rebased to their containing component
  directories and therefore acquired a false `Settings/Settings` segment;
- `DefragAnyDisk.MyD` requests `DefragAnyVolume.MyDc`, which does not exist.

The two settings files do exist and resolve when the original entry directory
is retained. Those two annotations are preprocessor defects, not missing
TaylorDo components. The third annotation is a real missing target.
`DefragAnyVolume.MyD` exists and is a legal include target, but MyDefrag does not
automatically substitute it for the explicitly requested
`DefragAnyVolume.MyDc` path. The correct repair may be to target the existing
`.MyD` file or to supply the intended `.MyDc` component; that choice requires
confirmation of the author's intended content boundary.

`DefragAnyDisk.MyD` therefore remains incomplete, but for one confirmed missing
component rather than three missing files. The preprocessor's wrong resolution
base and successful exit are tracked separately by `Td-03`.

### Td-02 Including `.MyD` files is permitted

Severity: None

Status: Corrected - Not a defect

Evidence: `TaylorDoVs0_5/MyDefrag Help/Scripts-Macros.html:45` through `:54`, the
extension roles in `TaylorDoVs0_5/src/$ TaylorDo Analyst Readme.md:369` through
`:379`, and the recursively reachable literal includes under
`TaylorDoVs0_5/src/Scripts`.

The current top-level `Scripts` directory contains 20 `.MyD` entry files. Of
those, 16 entries -- the Archive, Data, Dev, and System families across Daily,
Monthly, Weekly, and Yearly variants -- directly include a `DefragVolume*.MyD`
file. Four of those shared entry files then include
`DefragAnyComplexVolume.MyD`. Across the union of these active graphs there are
20 `.MyD` include sites targeting five distinct `.MyD` files.

These include sites are valid. MyDefrag's include macro accepts a file of any
extension, and the TaylorDo extension names describe intended roles rather than
an include-eligibility rule. An included `.MyD` file remains a Windows-launchable
MyDefrag entry when opened directly; its textual use inside another entry's
graph is not a defect. The earlier interpretation that these 20 sites violate
the extension contract is withdrawn.

The earlier containing-file-relative inventory -- 306 unresolved directives
and 91 unique targets -- is not a valid TaylorDo baseline. Rechecking the 20
top-level entries while retaining the main-entry directory resolves every
literal target for 19 entries. Only `DefragAnyDisk.MyD` retains a missing target:
`DefragAnyVolume.MyDc` (`Td-01`). The corrected baseline therefore contains one
missing explicit target and no extension-based defect for the other include
sites.

### Td-03 Preprocessor loses the `.MyD` entry root

Severity: High

Status: Confirmed - Open

Evidence: `TaylorDoVs0_5/src/mydefrag-preprocess.ps1:20`, `:124`, `:178` through
`:180`, and `:316`; bundled MyDefrag help in
`TaylorDoVs0_5/MyDefrag Help/Scripts-Macros.html:45` through `:50` and
`Settings-RunScript.html:14` through `:30`.

The preprocessor documentation describes its root as a `.MyDc` script, even
though `.MyD` is the intended executable entry extension and ultimate parent
of the include graph. This is a root-description error, not a restriction on
the extensions of files below it: include targets may be `.MyD`, `.MyDc`,
`.MyDs`, `.txt`, or any other file type. During recursion the implementation
resolves every include relative to the directory of the currently processed
file. That loses the launched `.MyD` entry directory required by the TaylorDo
tree and created two false missing-file annotations in the
`DefragAnyDisk.MyD` preview.

`mydefrag-preprocess.ps1` turns missing files and circular includes into warning
annotations and continues. It does not retain a failure count or return a
non-zero exit code after writing an invalid composed output. Build or release
automation can therefore accept an unusable result such as the output described
by `Td-01`.

The preprocessor should accept a `.MyD` entry, allow included files of any
extension, retain the entry's directory as the include-resolution context
throughout recursive expansion, distinguish preview-with-errors from successful
composition, and return a failing exit code for unresolved or circular
includes.

### Td-04 `IncIncludeLine` causes an endless include loop

Severity: High

Status: Confirmed - Open

Evidence: `TaylorDoVs0_5/src/mydefrag-preprocess.ps1:155` and
`TaylorDoVs0_5/src/mydefrag-preprocess.ps1:172`.

When `-IncIncludeLine` is enabled, the loop decrements `$i` on every include.
The `for` loop increment then restores the same index, so the same include line
is processed again indefinitely. This was confirmed by control-flow inspection;
the option was not executed because it would create unbounded output.

The feature needs a separate displayed source-line counter. It must not mutate
the collection iteration index.

### Td-05 Fresh installer invokes MyDefrag before extracting it

Severity: High

Status: Confirmed - Open; not runtime-tested

Evidence: `TaylorDoVs0_5/src/Commands/Install/TaylorDoSetupFull.nsi:444`,
`:488`, `:490`, and `:592`.

The NSIS MyDefrag section runs
`$INSTDIR\Download\MyDefrag-v4.3.1.exe` before the later TaylorDo section executes
the recursive `File` instruction that populates `$INSTDIR`. The direct NSIS
`File` instruction in the MyDefrag section is commented out.

The returned installer code is printed but not enforced, and registry writes
continue. A fresh install can therefore record MyDefrag as installed after the
child installer failed to start.

Even after correcting this order, script deployment must also be repaired as
described by `Td-06`.

### Td-06 Installer deletes scripts without deploying TaylorDo scripts

Severity: High

Status: Confirmed - Open; not runtime-tested

Evidence: `TaylorDoSetupFull.nsi:617`, `TaylorDoSetupFull.nsi:624`,
`TaylorDoSetupFull.nsi:626`, and
`TaylorDoVs0_5/src/Commands/TaskScheduler/DoTaskScheduleInstall.bat:11`.

The installer deletes the default MyDefrag `.MyD` scripts and creates the
target Scripts directory. It then copies only `$INSTDIR\*.*` to the MyDefrag
program root. The recursive script-copy instructions are commented out, while
scheduled tasks point to scripts below the MyDefrag Scripts directory.

Installation can consequently remove working examples without installing the
TaylorDo entry scripts required by the scheduler. The aggregate task-disable
typo in `Td-11` is a separate scheduler lifecycle defect.

### Td-07 Uninstaller does not preserve external MyDefrag ownership

Severity: High

Status: Confirmed - Open; not runtime-tested

Evidence: `TaylorDoVs0_5/src/Commands/Install/TaylorDoSetupFull.nsi:863` through
`:911`.

The TaylorDo uninstaller locates MyDefrag at a fixed Program Files path, stops
the process, invokes the MyDefrag uninstaller when present, and recursively
removes the directory. It does this without recording whether TaylorDo
installed MyDefrag or the user already owned that installation.

Uninstalling TaylorDo can therefore remove a separately installed runtime.
Installation ownership must be recorded and honored.

### Td-08 TaylorDo UI is a stale, redundant marker

Severity: Low

Status: Design position - Confirmed; cleanup open

Evidence: `TaylorDoUi/GetDrives.cs:32`, `TaylorDoUi/SystemVolumes.cs:14`, and
`TaylorDoUi/Form1.Designer.cs`.

`TaylorDoUi` is not the TaylorDo product. It is redundant because
`TaylorDoConfig.exe` handles TaylorDo configuration and Volume Management has a
separate configuration. Its default form and incomplete source confirm its
prototype status; a rebuild fails with three C# compiler errors.

The project should be labeled as archive/prototype material or removed from the
active solution. No effort should be spent turning it into a second
configuration UI unless the architecture is deliberately changed. The stale
solution and project inventory are tracked by `Td-09`.

### Td-09 Repository solution and legacy project are stale inventory

Severity: Medium

Status: Confirmed - Open

Evidence: `MdmDefrag.sln:14`, `MdmDefrag.sln:18`, `MdmDefrag.sln:31`, and
`MdmDefrag.sln:35`, plus `TaylorDoVs0_5/TaylorDoVs0_4.csproj`.

`MdmDefrag.sln` references a missing `MdmSysTools` project, builds an empty
`WsGithubIo` executable without `Main`, includes the stale `TaylorDoUi` marker,
and points at legacy TaylorDo project locations. The current
`TaylorDoVs0_5/TaylorDoVs0_4.csproj` has no compile items and numerous missing
Content, None, and Folder entries.

These files do not define a reproducible build. The repository needs a declared
entry-script set and one reproducible packaging flow for those `.MyD` entries
and every resource they include, regardless of extension, while prototypes and
historical projects should be clearly separated from it.

### Td-10 Volume classification batch scripts can produce wrong state

Severity: Medium

Status: Confirmed - Open

Evidence: `TaylorDoVs0_5/src/TdoSetVolume.bat:68` and
`TaylorDoVs0_5/src/TdoListVolumes.bat:10`.

`TdoSetVolume.bat` redirects the `SKIP` value to `"%OutputFile%"F`, which targets
a name with a trailing `F` instead of the displayed output file.
`TdoListVolumes.bat` initializes `DiskType` for each drive but does not clear
`TrimInfo`; a failed `fsutil` query can reuse the preceding drive's result.

Both scripts also infer SSD status from a localized `fsutil` text match. That
heuristic should fail safe to `Unknown` and should not be the sole release-time
guard against running MyDefrag on an SSD.

### Td-11 Scheduled-task disable command contains a dead call

Severity: Medium

Status: Confirmed - Open

Evidence:
`TaylorDoVs0_5/src/Commands/TaskScheduler/DoDisableSchTasks.bat:5`.

`DoDisableSchTasks.bat` calls `DoDisableMontly`, but the repository contains
`DoDisableMonthly.bat`. The monthly task is not disabled through this aggregate
command.

### Td-12 Development helper contains a machine-specific VSCodium path

Severity: Low

Status: Confirmed - Open

Evidence: `TaylorDoVs0_5/src/TdoMapStdRegistryHives.bat:6` and
`TaylorDoVs0_5/src/VsCodiumMyDefragExtension/AddVsCodiumToExplorer.bat:10`.

`TdoMapStdRegistryHives.bat` embeds a single user's Local AppData VSCodium path.
Another helper already checks standard machine-wide, 32-bit, and per-user
locations. The hard-coded script should use the same resolver or be retired.

### Td-13 Bundled MyDefrag installer lacks a verified supply-chain contract

Severity: Medium

Status: Confirmed - Open

Evidence: `TaylorDoVs0_5/src/Download/MyDefrag-v4.3.1.exe` file metadata,
Authenticode status, and SHA-256 inspection.

The repository bundles `MyDefrag-v4.3.1.exe`. The reviewed file is not
Authenticode-signed and has SHA-256:

```text
30E125A33F0043D7174C9CDF958A4B6BE6EEED289156C47A95CD94D8A89AFC31
```

The installed engine reports version 4.3.1.0, while the installer file's
version resources report 4.0.0.0. Bundling may be necessary for an archived
dependency, but the repository needs an explicit provenance, expected hash,
license, supported-platform statement, and replacement policy.

### Dev-01 Required editor extension is behind its source checkout

Severity: Medium

Status: Confirmed - Open

Evidence: VSCodium command-line extension inventory and
`D:\Script\MyDefrag-syntax\package.json`.

The reviewed machine has VSCodium `1.135.06055` x64 and
`macrodm.mydefrag-syntax@0.4.0` installed. The separate MyDefrag Syntax checkout
declares version `0.5.0`. Until versions are aligned, results from the installed
extension cannot be assumed to represent the current extension source. That
weakens the validation baseline for `Td-01` and `Dev-03`.

### Dev-02 Maintainer requirements were understated

Severity: Medium

Status: Documented - Complete

Evidence: `docs/developer/DEVELOPMENT-ENVIRONMENT.md` and
`docs/developer/README.md`.

The previous guide called MyDefrag Syntax strongly recommended and mentioned
both VSCodium and Visual Studio Code. The revised guide now makes VSCodium and
MyDefrag Syntax mandatory for official TaylorDo source maintenance and original
development, while keeping end-user runtime requirements separate.

### Dev-03 MyDefrag Syntax preview loses the `.MyD` entry root

Severity: High

Status: Confirmed - Open

Evidence: `D:\Script\MyDefrag-syntax\src\preprocess\mydefrag-preprocess.js:152`,
`:255`, and `:354`, plus
`D:\Script\MyDefrag-syntax\src\previewPreprocessor.test.js`.

The source checkout's preview processor recalculates `includeDir` from every
recursively processed file and documents the entry as a root `.MyDc` script.
The documentation therefore misstates the intended `.MyD` entry extension, and
the resolver rebases nested paths away from the launched entry's directory.
Accepting include targets of any extension is correct and must be preserved;
there is no requirement that nested targets be `.MyDc` files.

The existing preview test proves only that a non-empty document is returned. It
does not cover a `.MyD` entry with nested TaylorDo-style includes of varied file
types, the main-entry-directory lookup rule, an unresolved target, or a
non-zero error result. Version alignment alone therefore cannot make the
extension an authoritative TaylorDo validator. The resolver and its regression
coverage must also be corrected.

### Vm-01 Restore excludes the payload junctions it must traverse

Severity: High

Status: Confirmed - Open; not runtime-tested

Evidence:
`apps/Vm/VolumeManagement/Private/Invoke-VmRunCore.ps1:249` and
`apps/Vm/VolumeManagement/Public/Restore-VmStorageRun.ps1:20` through `:44`.

Backup creation places each logical source under `RunPath/Data` as a junction
to its numbered payload directory. Restore uses `RunPath/Data` as its Robocopy
source and passes `/XJ`. Robocopy documents `/XJ` as excluding symbolic links
and junction points, so the restore excludes the entries that lead to the
actual payloads.

Restore should use the payload paths recorded in `Run.json`, validate each path
against the configured payload root, and restore each logical destination
explicitly. Removing `/XJ` without equivalent trust-boundary checks would make
restore follow arbitrary junctions and is not sufficient by itself.

The missing end-to-end regression coverage for this layout is tracked by
`Vm-05`.

### Vm-02 Resume keys collide across multiple sources

Severity: High

Status: Confirmed - Open

Evidence: `apps/Vm/VolumeManagement/Private/Invoke-VmRunCore.ps1:173`, `:188`,
`:391`, and `:460`.

`completedRoots` and `completedRootDetails` are shared across the outer source
loop. Directory completion is stored and queried only by the root directory
name. If two configured sources both contain a root folder such as `Projects`,
resuming after the first completes can cause the second source's `Projects`
folder to be treated as already copied.

The root-files key already includes the source name, showing the intended
direction. Directory keys and detail lookup must likewise include a stable
source identity and destination identity. The current tests assert the
name-only expression but do not cover two sources with the same root name
(`Vm-05`).

### Vm-03 The `Verifying` phase verifies the destination against itself

Severity: Medium

Status: Confirmed - Open

Evidence: `apps/Vm/VolumeManagement/Private/Invoke-VmRunCore.ps1:511` through
`:546`.

After copy, the module sets status to `Verifying` and generates a manifest by
enumerating each destination payload. It does not compare source and
destination counts, sizes, paths, or hashes during this phase. Even when a hash
algorithm is selected, the hash describes the destination rather than proving
that it matches the source.

The manifest remains valuable for later integrity checks, but the state should
be named `Manifesting` unless a source-to-destination comparison is added.

### Vm-04 Public run commands bypass full configuration safety validation

Severity: High

Status: Confirmed - Open

Evidence:
`apps/Vm/VolumeManagement/Public/Test-VmVolumeConfiguration.ps1:20`,
`apps/Vm/VolumeManagement/Public/New-VmBackupRun.ps1:18`, and
`apps/Vm/VolumeManagement/Public/New-VmArchivePoint.ps1:18`.

`New-VmBackupRun` and `New-VmArchivePoint` read caller-supplied PSD1 data and
invoke the core directly. `Test-VmVolumeConfiguration` checks only that a store
root and at least one named, existing source are present. It does not reject a
store or payload root inside a source, duplicate source/destination names,
overlapping source and destination paths, or invalid copy and retention
values.

The convenience `Start-Backup.ps1` performs additional checks and generates a
controlled configuration, but the module's exported public APIs remain a wider
unsafe entry surface. Validation should be centralized and mandatory inside
the public commands. That validation should also protect the payload trust
boundary required by the `Vm-01` repair.

### Vm-05 Existing automated suite does not cover the critical gaps

Severity: Medium

Status: Confirmed - Open

Evidence: `apps/Vm/Tests/VolumeManagement.VolumeManagement.Tests.ps1`, including
the name-only resume assertion at line 722.

All 40 current tests pass, which is useful evidence for module structure,
metadata, manifests, retention helpers, progress, and command installation.
There is no end-to-end restore test through the `Data` junction layout and no
multi-source resume test with colliding root directory names. The passing suite
therefore does not contradict `Vm-01` or `Vm-02`.

### Doc-01 Developer documentation remains incomplete outside this review

Severity: Low

Status: Confirmed - Open

Evidence: placeholder files elsewhere under `docs/developer` and `docs/user`.

The development-environment guide and developer index are now substantive, but
several broader architecture and user documents in the repository remain
placeholders. Documentation should be updated after the extension roles and
extension-agnostic include behavior are stated consistently, the entry-script
inventory is made explicit, and the installer and packaging flow are decided
so it does not institutionalize obsolete project structure. The completed
environment requirement is recorded separately by `Dev-02`.

## Validation Results

| Validation | Result | Status | Items |
| --- | --- | --- | --- |
| `TaylorDoUi.csproj` Debug rebuild | Failed with three C# errors; confirms stale prototype condition | Design position - Confirmed | `Td-08` |
| `MdmDefrag.sln` Debug build | Failed on missing, invalid, or stale projects | Confirmed - Open | `Td-08`, `Td-09` |
| Volume Management Pester suite | 40 passed, 0 failed | Validated - Passing | `Vm-05` |
| Volume Management PowerShell parser pass | No parser errors | Validated - Passing | `Vm-01` through `Vm-05` |
| Windows `.MyD` association | `.myd=MyDefrag v4.3.1`; the open command invokes `MyDefrag.exe -r` with the selected file | Validated - Passing | `Td-02` |
| Representative PowerShell preprocess | Exit 0 with three missing-file annotations; two are false paths caused by the wrong include base and one is a real missing explicit `.MyDc` target | Confirmed - Open | `Td-01`, `Td-03` |
| Entry-root include scan | 20 top-level `.MyD` entries; 19 resolve every literal target from the main-entry directory; 16 legally include other `.MyD` files at 20 sites targeting five runnable entries | Confirmed - Open | `Td-01`; `Td-02` corrected |
| VSCodium installation | Version 1.135.06055 x64 present | Validated - Passing | `Dev-01`, `Dev-02` |
| MyDefrag Syntax activation package | 0.4.0 installed; source declares 0.5.0 | Confirmed - Open | `Dev-01` |
| MyDefrag Syntax preview source | Recomputes the include base from each nested file, misdescribes the entry as `.MyDc`, and lacks entry-root resolution coverage across include file types | Confirmed - Open | `Dev-03` |
| MyDefrag disk execution | Not run against a real volume | Not runtime-tested | `Td-01`, `Td-13` |
| NSIS install/uninstall execution | Not run because it mutates installed software | Not runtime-tested | `Td-05` through `Td-07` |
| Volume Management real backup/restore | Not run against live storage | Not runtime-tested | `Vm-01` through `Vm-05` |

The prior evidence-only preprocess output is preserved in the execution record
as `artifacts/DefragAnyDisk.review.merged.MyDc`. It is a diagnostic artifact,
not an executable entry script.

## Recommended Repair Order

### Priority 0: Prevent data loss and false success

Status: Proposed - Not implemented

1. Make TaylorDo uninstall ownership-aware and stop deleting an independently
   installed MyDefrag runtime. Fixes: `Td-07`.
2. Repair Volume Management restore to use trusted payload metadata and add an
   end-to-end junction-layout restore test. Fixes: `Vm-01`, `Vm-05`.
3. Scope resume completion identities by source and destination, then add a
   colliding-name multi-source regression test. Fixes: `Vm-02`, `Vm-05`.
4. Make the TaylorDo preprocessor fail non-zero on missing or circular includes
   and remove the `IncIncludeLine` loop defect. Fixes: `Td-03`, `Td-04`.

### Priority 1: Establish a valid TaylorDo product path

Status: Proposed - Not implemented

1. Inventory the intended packaged `.MyD` entry set and validate each graph
   while retaining its launched entry directory as the include base. Permit
   include targets of any extension. Fixes: `Td-03`, `Dev-03`.
2. Resolve `DefragAnyVolume.MyDc` for `DefragAnyDisk.MyD`: either correct the
   directive to target the existing `DefragAnyVolume.MyD` after confirming its
   semantics, or supply the intended `.MyDc` file. Fixes: `Td-01`.
3. Correct NSIS ordering, enforce child exit codes, deploy scripts, and verify
   scheduled-task lifecycle commands before registering tasks. Fixes: `Td-05`,
   `Td-06`, `Td-11`.
4. Exclude the redundant `TaylorDoUi` marker and other stale projects from the
   active build/release path; preserve them only as clearly labeled archive or
   prototype material if still useful. Fixes: `Td-08`.
5. Replace the stale solution and project inventory with one reproducible build
   and packaging flow centered on the `.MyD` entry set, every referenced include
   resource regardless of extension, and `TaylorDoConfig.exe`. Fixes: `Td-09`.

### Priority 2: Strengthen operational controls

Status: Proposed - Not implemented

1. Make Volume Management configuration validation mandatory in every public
   operation and enforce source/destination separation. Fixes: `Vm-04`.
2. Rename manifest generation to avoid claiming verification, or implement a
   real comparison contract. Fixes: `Vm-03`.
3. Fix the volume selection and scheduled-task batch defects. Fixes: `Td-10`,
   `Td-11`.
4. Correct and test the MyDefrag Syntax entry-root resolver, then align the
   installed extension with that source version and record it in release
   evidence. Fixes: `Dev-01`, `Dev-03`.
5. Record MyDefrag binary provenance and expected hashes. Fixes: `Td-13`.
6. Replace the machine-specific VSCodium helper path with the existing portable
   resolver or retire the duplicate helper. Fixes: `Td-12`.

### Priority 3: Complete the documentation set

Status: Proposed - Not implemented

1. Replace placeholder architecture and user documents after the `.MyD` entry
   convention, `.MyDc` and `.MyDs` component conventions, and extension-agnostic
   include behavior are documented consistently. Fixes: `Doc-01`.
2. Document the contract between higher-level Volume Management orchestration
   and leaf utilities without creating direct dependencies. Fixes: `Doc-01`.
3. Add a release checklist covering diagnostics, composed previews, builds,
   tests, installer dry runs, and disposable-volume runtime validation. Fixes:
   `Doc-01`, `Vm-05`; supports closure of `Td-01` through `Td-07`.

## Release Assessment

TaylorDo should not currently be released through the reviewed integrated
installer. The script library remains valuable source material, and 19 of the
20 top-level `.MyD` entries have no missing literal target under the corrected
main-entry-directory resolution model. The 16 entries that include other
`.MyD` files do so legally and are not a release blocker (`Td-02`). Release is
still blocked because `DefragAnyDisk.MyD` explicitly names an absent target,
both preview implementations lose the launched `.MyD` entry root, the
PowerShell processor can report false success, and its include-line option can
loop indefinitely (`Td-01`, `Td-03`, `Td-04`, `Dev-03`). The installer
lifecycle also needs repair (`Td-05` through `Td-07`). The stale `TaylorDoUi`
prototype is not part of this release assessment and should simply be excluded
from active build and release definitions (`Td-08`, `Td-09`).

Volume Management is structurally stronger and its existing suite is green,
but restore and multi-source resume should be treated as blocked for production
use until `Vm-01` and `Vm-02` are repaired and covered by realistic regression
tests (`Vm-05`).

The documented VSCodium and MyDefrag Syntax environment should be established
before further TaylorDo script maintenance, but version alignment alone is not
enough. The preview resolver and its entry-root regression coverage must be
corrected before the extension can provide a trustworthy TaylorDo validation
baseline (`Dev-01` through `Dev-03`).
