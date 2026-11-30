# TaylorDo Design and Code Criticism

Review date: 2026-11-26

Document status: Critical assessment

Release recommendation: **NO-GO**

Project root: `D:\MdmTaylorDo\MdmDefrag`

## Table of Contents

- [Executive Verdict](#executive-verdict)
- [Review Scope and Evidence Rules](#review-scope-and-evidence-rules)
- [Severity Model](#severity-model)
- [System Boundary Assessment](#system-boundary-assessment)
- [Findings at a Glance](#findings-at-a-glance)
- [Critical Findings](#critical-findings)
- [High Findings](#high-findings)
- [Medium Findings](#medium-findings)
- [Systemic Design Criticism](#systemic-design-criticism)
- [What the Passing Tests Do Not Prove](#what-the-passing-tests-do-not-prove)
- [Required Remediation Order](#required-remediation-order)
- [Release Acceptance Gates](#release-acceptance-gates)
- [Validation Performed](#validation-performed)
- [Review Limitations](#review-limitations)
- [Evidence Index](#evidence-index)

## Executive Verdict

TaylorDo is not release-ready, and the current repository does not provide a trustworthy path from source to installed, scheduled, recoverable behavior.

The most serious problems are functional and safety-related rather than stylistic:

- The full installer attempts to execute the bundled MyDefrag installer before the section that copies that installer into `$INSTDIR`.
- The same installer later deletes MyDefrag's default `*.MyD` scripts but does not copy the TaylorDo script tree into the MyDefrag `Scripts` directory.
- Scheduled tasks run as `SYSTEM` and launch batch files that depend on an unspecified current working directory. The monthly task also names a file that does not exist.
- The automatic-mode enable and disable commands copy the same interactive configuration, making the advertised automatic mode ineffective.
- An explicitly unfinished cleanup script is packaged even though it disables hibernation, shrinks the pagefile, disables System Restore, removes the Windows Search database, and forces a reboot without transactional recovery.
- Volume Management stores run data behind junctions and then restores with Robocopy `/XJ`, which excludes those junctions. The recovery path therefore appears designed to skip the data it is supposed to restore.
- The MyDefrag preprocessor emits error annotations but returns success, resolves nested includes against the wrong root for this script model, and contains an infinite-loop defect when `-IncIncludeLine` is used.
- The solution and project metadata do not describe the active product. The solution references four missing projects, omits `TaylorDoVs0_5`, and cannot build.

The repository currently behaves more like a historical archive, research store, release staging area, and active source tree combined into one directory than a controlled software product. That ambiguity is itself a major design failure: a maintainer cannot determine what constitutes the product, which files are authoritative, or which command proves a releasable state.

The correct release decision is **NO-GO** until the critical and high findings are repaired and tested through real end-to-end workflows in disposable environments.

This document supplements the accepted [TaylorDo MyDefrag Volume Management Review](TaylorDoMyDefragVolumeManagementReview.md). It does not replace or cancel that baseline. It deliberately applies a more adversarial standard and includes current evidence that extends the earlier review.

## Review Scope and Evidence Rules

The review covered the current working tree, including:

- `TaylorDoVs0_5` scripts, preprocessor, installer, scheduler, configuration commands, and project metadata;
- `apps\Vm` Volume Management public and private PowerShell code plus tests;
- `MdmDefrag.sln`, C# projects, root package metadata, and build entry points;
- `data\dict\MySql\EntityDatabase` schema and bootstrap paths;
- documentation completeness, repository composition, tracked binary content, and source-control hygiene;
- static safety and sensitive-data indicators in research imports;
- existing automated tests and safe build/parser checks.

The following labels are used throughout:

- **Verified** means the condition was observed directly in source, metadata, or a command result during this review.
- **Inference** means the consequence follows from the observed code but was not exercised against a live machine or live data.
- **Proposal** means a recommended change, not a claim about current behavior.
- **Not tested** identifies behavior intentionally excluded because it could modify disks, schedules, services, registry state, installed software, or real backup storage.

The working tree was already dirty and `main` was one commit ahead when the review began. Existing modifications and untracked files were treated as user-owned work and were not reverted, staged, or rewritten. Findings therefore describe the inspected working-tree snapshot, not a clean-commit release candidate.

## Severity Model

| Severity | Meaning in this review |
| --- | --- |
| Critical | Credible risk of destructive system behavior, failed recovery, or an installer/release path that cannot safely produce the claimed product. Blocks release. |
| High | Core behavior is incorrect, falsely reports success, is not reproducible, or has no adequate validation. Blocks release unless explicitly excluded from the product. |
| Medium | Material maintainability, supply-chain, documentation, or repository-quality defect that amplifies other failures. |
| Low | Localized quality issue with limited direct operational effect. Low items were not emphasized because the project has more consequential defects. |

## System Boundary Assessment

The intended active relationship is reasonably inferable:

1. VSCodium plus MyDefrag Syntax provide the authoring and validation environment.
2. TaylorDo supplies MyDefrag scripts, configuration mutation, and scheduling.
3. MyDefrag performs the disk operation.
4. Volume Management is optional higher-level storage orchestration, not a dependency of TaylorDo's core execution.
5. `TaylorDoUi` is a stale prototype/marker, not an active product component.

The repository metadata does not enforce that boundary. The solution still builds the stale `TaylorDoUi`, references historical projects that no longer exist, omits the active `TaylorDoVs0_5`, and mixes Volume Management, database research, raw web captures, installer payloads, generated logs, historical snapshots, and product source.

This makes the architectural boundary documentary rather than executable. A build system, release manifest, or CI pipeline should embody the component model. Here, no such authority exists.

## Findings at a Glance

| ID | Severity | Deficiency | Status |
| --- | --- | --- | --- |
| CR-01 | Critical | Full installer executes an unavailable payload, continues after failure, and corrupts the MyDefrag script deployment | Verified statically |
| CR-02 | Critical | Scheduled automation is path-dependent, names a missing monthly script, and does not enable automatic mode | Verified statically |
| CR-03 | Critical | Unfinished privileged cleanup scripts are shipped with destructive system mutations and no rollback | Verified statically |
| CR-04 | Critical | Volume Management restore excludes the junctions that expose the backed-up payload | Closed in source after a real Windows backup and restore |
| HI-01 | High | MyDefrag preprocessing can return success with missing includes and can loop forever with `-IncIncludeLine` | Verified statically and by safe representative run |
| HI-02 | High | The representative `DefragAnyDisk.MyD` release entry is incomplete | Verified by bounded include traversal |
| HI-03 | High | Volume Management resume identity collides across sources | Verified statically |
| HI-04 | High | Volume Management labels manifest generation as verification without comparing source and destination | Verified statically |
| HI-05 | High | Public backup/archive paths bypass the available configuration validator, which is itself incomplete | Verified statically |
| HI-06 | High | Configuration batch commands can partially mutate state and continue after errors | Verified statically |
| HI-07 | High | The solution and active project inventory cannot reproduce a build | Verified by build attempts |
| HI-08 | High | The MySQL database bootstrap contains invalid or contradictory schema definitions and divergent entry points | Verified statically |
| HI-09 | High | Automated tests emphasize text shape and helper behavior over install, schedule, restore, and execution behavior | Verified from tests and coverage gaps |
| HI-10 | High | Release contents and third-party executable provenance are uncontrolled | Verified statically |
| ME-01 | Medium | Repository history, product source, generated output, and binary payloads are heavily duplicated | Verified by Git object inventory |
| ME-02 | Medium | Documentation presents an extensive structure whose content is predominantly placeholders | Verified by document inventory |
| ME-03 | Medium | Root package and lint metadata are fragments, not usable tool entry points | Verified by file inspection and `npm test` |
| ME-04 | Medium | Raw research captures contain sensitive-looking identifiers and token-like material | Verified by redacted pattern scan; sensitivity not adjudicated |
| ME-05 | Medium | Naming, version, licensing, and toolchain metadata contradict one another | Verified statically |

## Critical Findings

### CR-01 Full installer cannot safely produce a fresh installation

**Verified evidence**

The `MyDefrag Section` starts at `TaylorDoVs0_5\src\Commands\Install\TaylorDoSetupFull.nsi:445`. At line 491 it executes:

`$INSTDIR\Download\MyDefrag-v4.3.1.exe`

The `Matt Taylor Libraries` section does not begin until line 553, and its broad recursive `File /r ..\..\*.*` copy is at line 607. On a fresh installation, the payload is therefore referenced before the section that places it in `$INSTDIR`.

The child exit code is inspected only to decide whether to create an ownership marker at lines 495-507. Failure does not abort the section. Lines 519-539 continue with success-oriented detail messages and registry writes.

The later deployment logic makes the failure worse:

- line 632 deletes `$ProductAppInstallDir\Scripts\*.MyD`;
- line 639 copies only `$INSTDIR\*.*` to the MyDefrag root;
- lines 641-642, which would copy TaylorDo scripts into MyDefrag's `Scripts` folder, are commented out.

This creates a credible fresh-install and upgrade path in which MyDefrag is missing, default scripts are deleted, or TaylorDo scripts are not installed where execution expects them.

The replacement path at lines 467-482 can also uninstall an existing MyDefrag before a replacement has been staged and proven. There is no transaction, rollback, preflight checksum, or recovery branch.

The ownership-marker work at lines 495-507 and 892-935 is a useful partial repair: an unmarked MyDefrag installation is preserved during uninstall. It does not repair installation ordering, child-failure handling, script deployment, or upgrade rollback. The uninstall path also reconstructs a fixed Program Files directory at lines 883-888 instead of using the actual installed location, so custom owned installations are not handled reliably.

**Inference**

A real installer run could leave the machine in a worse state than before installation. The source is sufficient to make release unsafe; a destructive live test is not required to establish that risk.

**Required correction**

The installer needs an explicit staged payload, preflight validation, deterministic section order, checked child exit codes, correct recursive script deployment, and rollback. No destructive replacement should occur until the new payload is verified and recoverable.

### CR-02 Scheduled automation is structurally broken

**Verified evidence**

`DoTaskScheduleInstall.bat:11-26` creates tasks that run with `/ru SYSTEM /rl Highest`. The task action directly launches batch files under the MyDefrag `Scripts\ScriptsAutomatic` directory, but it does not set a working directory.

`Scripts\ScriptsAutomatic\DailyAutomatic.bat:9-10` immediately calls relative paths:

- `..\..\Commands\DoDefragAutomaticOn.bat`
- `..\ScriptsDaily\AllDaily.bat`

The script never anchors itself with `%~dp0`, `pushd`, or `cd /d`. Task Scheduler does not guarantee the script directory as the current working directory. The same pattern affects the other automatic entry points.

The monthly task at `DoTaskScheduleInstall.bat:17` names `MonthlyAutomatic.bat`. The actual file is misspelled `MontlyAutomatic.bat`; `MonthlyAutomatic.bat` does not exist.

The automatic-mode implementation is internally contradictory:

- `DoDefragAutomaticOn.bat:7` copies `ZoneDoActionInteractive.MyDc`;
- its actual automatic copy is commented out at line 8;
- `DoDefragAutomaticOff.bat:7` copies the same interactive file.

“On” and “Off” are therefore functionally identical.

The scheduler adds further defects:

- lines 7 and 39 use `pause()`, which is not the `pause` command;
- line 11 passes locale-dependent `%DATE%` to `/SD`;
- most recurring tasks contain fixed 2021 start dates;
- lines 30-34 delete MyDefrag tasks and disable Windows ScheduledDefrag without transactional rollback or aggregate error checking.

The installer shortcut at `TaylorDoSetupFull.nsi:835` exposes the automatic scripts, and `TaylorDoConfig.nsi:1196-1204` can invoke the scheduler installer. This is not merely dead archival text.

**Inference**

Scheduled runs are likely to fail immediately, run with the wrong configuration, or leave the system's existing maintenance schedule disabled after partial failure.

**Required correction**

Every entry script must anchor to `%~dp0`, every task target must exist, automatic state must be explicit and testable, and scheduler changes must be applied as a checked transaction with rollback.

### CR-03 Unfinished privileged cleanup code is included in the distributable tree

**Verified evidence**

`DoSysCleanStep1Start.bat` labels itself `**** IN PROGRESS ****` at line 14 and warns that the design will delete restore points at lines 36-38. It then performs high-impact system changes:

- disables hibernation and deletes the hibernation file at lines 50-52;
- disables automatic pagefile management and sets the pagefile to 16 MB at lines 60-65;
- stops and disables the System Restore service at lines 72-74;
- stops Windows Search and deletes `Windows.edb` at lines 77-79;
- deletes hibernation and swap files at lines 88-91;
- forces an advanced reboot at line 97.

`DoSysCleanStep3Logon.bat:30-33` loops back to `:wsearch` indefinitely if starting the Search service continues to fail.

The full installer uses `File /r ..\..\*.*` at line 607, and the NSIS compile log shows these command files are included. The scripts do not provide a dry run, state capture sufficient for rollback, capability validation, a reliable abort window, or checked recovery.

**Inference**

An operator can trigger system-wide damage or enter an unrecoverable partial state from code presented as part of the product. A single `pause` is not an adequate safety boundary for privileged, multi-step OS mutation.

**Required correction**

Remove these scripts from the distributable immediately. If the feature remains desirable, redesign it as a separately reviewed administrative tool with explicit prerequisites, reversible operations, per-step validation, durable recovery state, and disposable-VM integration tests.

### CR-04 Volume Management restore excludes its own payload links

**Resolution**

New runs use ordinary Windows `.lnk` files in `Data` and a `$Back.lnk` in each
numbered payload. Restore and verification resolve payloads directly from
`Run.json`, including for completed legacy runs. The Windows integration test
backs up two sources, checks the shortcut targets, removes or breaks the
navigation links, restores both payloads, and compares their hashes. Companion
tests verify legacy data recovery and retry after shortcut publication fails.

**Verified evidence**

The following evidence describes the original implementation at review time.

`Invoke-VmRunCore.ps1:249-254` creates a junction under the run's `Data` directory for each destination, pointing to the real payload directory.

`Restore-VmStorageRun.ps1:20-33` uses the run's `Data` directory as the Robocopy source and adds `/XJ`. `/XJ` excludes junction points.

The public restore command therefore excludes the objects that connect `Data` to the stored payload.

The current 40-test Volume Management suite does not perform an end-to-end backup followed by restore through this junction layout.

**Inference**

Restore can report a Robocopy success code while restoring no meaningful payload. This is a critical recovery defect because users may discover it only after source data is lost.

**Required correction**

Restore from the payload paths recorded in `Run.json`, validate that every payload remains under the configured store root, and compare a restored tree against a known source fixture. A backup system is not credible until restore is the primary tested behavior.

## High Findings

### HI-01 The preprocessor treats broken input as successful output

`mydefrag-preprocess.ps1:110-137` converts circular and missing includes into annotation lines. It does not propagate an error state. After writing the merged file, lines 316-317 print `Done` and the process exits successfully.

A safe representative run against `Scripts\DefragAnyDisk.MyD` exited `0` while embedding three error annotations. Two arose from nested `Settings\Settings\...` paths and one from the genuinely missing `Defrag\DefragAnyVolume.MyDc`.

Nested includes are resolved relative to the current child file at lines 177-180. TaylorDo's include convention often assumes the main script root, which produces false nested paths.

The `-IncIncludeLine` branch at lines 172-174 decrements `$i` inside a `for` loop. The loop increment restores the same index, causing the same include line to be processed repeatedly. The feature description promises line-number behavior, but the implementation can loop forever.

This is a dangerous compiler-tool design: it emits an artifact, prints completion, and returns success even when the artifact is known to be incomplete.

### HI-02 The representative entry script is incomplete

`Scripts\DefragAnyDisk.MyD:22` includes `..\Defrag\DefragAnyVolume.MyDc`, which does not exist.

A bounded static traversal of the 20 top-level `.MyD` entries found 19 with resolvable include graphs and this one failure. The aggregate traversal encountered 7,248 include sites, including 32 `.MyD` include sites; those totals include shared graphs reached from multiple entries and are not unique-file counts.

The repository contains 112 `.MyD` files in the active source tree, but there is no authoritative release-entry manifest. It is therefore unclear whether `DefragAnyDisk.MyD` is a supported release entry, a stale example, or a required script. The name and installer layout suggest it matters, while the build system provides no answer.

### HI-03 Resume state is not scoped to a source

`Invoke-VmRunCore.ps1:173-185` loads one global `completedRoots` and `completedRootDetails` collection before looping across sources at line 188.

At lines 391-395, a directory is considered completed using only `$rootDirectory.Name`. At lines 460-465, completion is stored by that same bare name.

Two configured sources containing a root directory with the same name therefore collide. Resuming can skip the second source's directory because the first source completed a directory with that name.

The test at `VolumeManagement.VolumeManagement.Tests.ps1:722-723` explicitly asserts that the implementation contains `completedRoots -contains $rootDirectory.Name`. This freezes the faulty representation instead of testing correct multi-source identity.

### HI-04 “Verifying” does not verify the copy

`Invoke-VmRunCore.ps1:511-546` sets status to `Verifying`, writes “Verification started,” and generates manifests by scanning destination payloads. It never compares those manifests with source data, expected counts, expected bytes, or a pre-copy source manifest.

A destination-only inventory is useful metadata, but calling it verification creates false assurance. Even hashing destination files proves only that destination files can be read, not that they match the source or that omissions are absent.

### HI-05 Validation is incomplete and bypassed

`Test-VmVolumeConfiguration.ps1:20-33` checks only a store root, at least one source, source names, source paths, and source existence.

It does not reject:

- a store root inside a source or a source inside the store root;
- overlapping source paths;
- duplicate source names or destination names;
- unsafe relative or escaping destinations;
- invalid retry, wait, thread, retention, or verification values;
- payload paths outside the configured store.

`New-VmBackupRun.ps1:18` directly calls `Read-VmConfiguration` and invokes the core at lines 25-31. The available validator is not a required gate. The archive path follows the same pattern.

For a tool that copies, retains, prunes, and restores data, optional shallow validation is not an acceptable boundary.

### HI-06 Batch configuration is a mutable global state machine without atomicity

TaylorDo changes behavior by copying selected `.MyDc` fragments over shared “This” files. The approach is simple but unsafe under failure or concurrency.

Examples:

- `DoSortRegular.bat:16` has a truncated destination and an erroneous duplicated `ActionVerbs\ActionVerbs` segment.
- `DoSortFast.bat:35,38` omits `/Y`, so an unattended run can prompt when destination files exist.
- `ScriptsDaily\SysDaily.bat:9` reads `VolumeName`, but line 10 compares the literal empty string with `SKIP`. The intended variable is never tested.
- The same dead `if /I ""=="SKIP"` condition appears in 25 active or reset batch scripts.
- `SysDaily.bat:39` relies on the current directory and a file association to launch a `.MyD` file.

Most mutation chains do not check `errorlevel` after each copy. A failed copy can leave a mixture of old and new configuration and then continue into disk execution.

There is no lock, immutable generated configuration, transaction, provenance record, or reliable restore-on-failure path. Parallel or interrupted runs can silently cross-contaminate configuration.

### HI-07 There is no canonical buildable product graph

`MdmDefrag.sln` references:

- missing `TaylorDOVs0_3\TaylorDoVs0_3.csproj`;
- missing `MdmSysTools\MdmSysTools.csproj`;
- missing `TaylorDoVs0_2\TaylorDoVs0_2.csproj`;
- missing `TaylorDoVs0_4\TaylorDoVs0_4.csproj`.

It includes the stale `TaylorDoUi` and omits the active `TaylorDoVs0_5` project.

`dotnet msbuild MdmDefrag.sln` failed with missing-project errors, a `WsGithubIo` executable without a `Main`, and C# syntax errors in `TaylorDoUi`. Those stale components should not define current release health, but the solution explicitly says they do.

The active file is named `TaylorDoVs0_5\TaylorDoVs0_4.csproj`, targets .NET Framework 4.0 Client, declares 858 file items, and has 243 declared paths missing from disk. A modern SDK build also lacks the old targeting pack. The name, version, target, and content inventory disagree.

There is no CI workflow, root build script, pinned SDK, dependency lock, or single command that produces and validates a release.

### HI-08 Database bootstrap is internally inconsistent and invalid for its claimed engine

`Bootstrap_Database.sql` declares itself a MySQL schema at line 5, but lines 70-95 use PostgreSQL-style partial-index `WHERE` clauses. MySQL does not accept that index syntax.

The `contacts` table makes `email` `NOT NULL` at line 21, then declares an email-or-phone check at lines 57-58. Phone-only contacts remain impossible, so the constraint does not implement the stated alternative.

The file calls sample data optional at line 241 but unconditionally executes the sample-data source at line 245.

The developer bootstrap does not run this supposedly comprehensive file. `scripts\bootstrap-dev.ps1:75-77` separately runs `Create_Database.sql`, `Create_ContactTable.sql`, and `Create_WebResourceTables.sql`. `Create_ContactTable.sql` has a different schema, including `state` instead of `state_province`, no soft-delete column, and different uniqueness rules.

There are therefore multiple divergent schema authorities and no migration/version ledger or automated database bootstrap test. The database subsystem cannot claim a reproducible schema.

### HI-09 Tests provide narrow confidence and sometimes preserve implementation mistakes

Safe tests produced useful green results:

- 40 Volume Management tests passed;
- 4 MyDefrag feature-harness tests passed;
- 2 installer ownership-marker tests passed;
- 52 PowerShell files parsed with zero syntax errors.

Those results are much narrower than the product claims:

- the installer tests assert marker text and ordering, not installation, upgrade, rollback, custom paths, or script deployment;
- the Volume Management tests do not restore a created backup and include source-text regex assertions such as the faulty resume-key pattern;
- the feature harness verifies inventory, `WhatIf`, and non-elevated rejection, not installed MyDefrag execution semantics;
- parser success says nothing about path correctness, command exit handling, data recovery, or disk safety;
- no test creates and exercises the Task Scheduler definitions in a disposable VM;
- no database test executes the schema against MySQL.

The test suite is not worthless. The flaw is allowing narrow unit/static success to stand in for system behavior.

### HI-10 Release inputs and third-party provenance are uncontrolled

The installer compiles the broad glob `File /r ..\..\*.*`, so release contents depend on whatever happens to exist in the source tree. Logs, debug output, obsolete scripts, editor artifacts, research files, or generated binaries can be captured unless separately excluded.

The compiler also hard-codes an NSIS plugin directory at `TaylorDoSetupFull.nsi:55`, making the toolchain machine-specific.

The bundled file `Download\MyDefrag-v4.3.1.exe` has these observed properties:

- filename claims `4.3.1`;
- file and product version report `4.0.0.0`;
- Authenticode status is `NotSigned`;
- SHA-256 is `30E125A33F0043D7174C9CDF958A4B6BE6EEED289156C47A95CD94D8A89AFC31`.

The review did not establish an authoritative upstream checksum or redistribution record. The mismatch and lack of signature do not prove malware, but they make provenance and release integrity unacceptably weak.

## Medium Findings

### ME-01 The repository is an archive masquerading as a product tree

The Git inventory contained 4,037 tracked entries totaling approximately 158.8 MiB. Major tracked areas included about 57.0 MiB under `version`, 56.0 MiB under `Download`, and 26.2 MiB under `TaylorDoVs0_5`.

There were 212 tracked binary-like files, including executables, DLLs, ZIPs, libraries, shortcuts, images, and icons. Git object analysis found 741 duplicate blob groups containing 2,817 files, with 2,076 redundant instances beyond the first copy. Many duplicates cross current and historical areas.

The active `TaylorDoVs0_5\src` alone contained 893 files, including 35 zero-byte files, hundreds of MyDefrag fragments, 132 batch files, binaries, logs, and debug logs.

History is valuable, but putting history, downloads, release payloads, generated output, and current source under one ungoverned release glob makes both maintenance and supply-chain review much harder.

### ME-02 Documentation volume conceals documentation absence

Of 57 Markdown files under `docs`, 50 contained the standard `ToDo Complete Documentation` / `Placeholder created` stub.

Critical user entry points such as `INSTALL.md`, `QUICKSTART.md`, `USER-GUIDE.md`, `TROUBLESHOOTING.md`, and `FAQ.md` are placeholders. Critical developer documents such as `ARCHITECTURE.md`, `DATABASE.md`, and `LANGUAGE.md` are also placeholders.

The accepted review and development-environment documents are substantive, but they cannot substitute for install, architecture, recovery, and operator documentation. The current documentation tree creates an impression of coverage that the content does not support.

### ME-03 Root tooling metadata is nonfunctional

The root `package.json` is a fragment containing `languages` and `contributes`; it lacks the required identity, version, scripts, dependencies, and lockfile of a usable npm project. `npm test` fails because no test script exists.

`.markdownlint.json` is a zero-byte file. It neither configures linting nor constitutes valid useful JSON.

No root tool command ties together PowerShell tests, C# build checks, NSIS compile, script-graph validation, documentation checks, and packaging.

### ME-04 Raw research imports carry privacy and leakage risk

The database/research area includes 69 tracked raw-import files: HTML, JSON, and SQL. A redacted scan found six HTML captures containing email addresses and token-, API-key-, or CSRF-like fields.

This review did not determine whether those values are active, confidential, public client identifiers, or inert captured text. They should not be described as confirmed secrets without that validation.

The design flaw is storing raw third-party captures in the product repository without an automated sanitization gate, retention rule, or data classification. Even inactive values can expose personal data, internal identifiers, or stale authentication material.

### ME-05 Identity and policy metadata contradict one another

Examples include:

- `TaylorDoSetupFull.nsi:7` says the license is undetermined, while `TaylorDoVs0_5\src\License.txt:7` declares MIT;
- the active directory is `TaylorDoVs0_5`, the project file is `TaylorDoVs0_4.csproj`, and the installer version is `4.0.1.0`;
- the bundled MyDefrag filename and embedded version disagree;
- current architectural guidance excludes `TaylorDoUi`, while the solution still builds it;
- per-user/all-user UI state changes shell context, but the installer writes both HKCU and HKLM environment values at lines 661-672.

These are not harmless naming blemishes. They show that identity, release policy, installation scope, and legal metadata lack a single source of truth.

## Systemic Design Criticism

### There is no executable definition of the product

The repository relies on human memory to distinguish active source, stale prototypes, history, optional orchestration, research, and release payloads. A product boundary that exists only in conversation is not an architecture.

### Behavior is implemented by mutating shared files

TaylorDo's batch layer copies configuration fragments over globally named “This” files. This creates hidden state, makes concurrency unsafe, weakens provenance, and turns partial command failure into configuration corruption.

### Destructive workflows are not transactional

The installer removes an existing runtime before replacement is proven. The scheduler disables other maintenance tasks while creating new ones without rollback. Cleanup scripts alter multiple system services and files without durable recovery. Backup retention and restore do not have end-to-end recovery proof.

### Success is reported too early

The preprocessor returns success with error annotations. The installer continues after a failed child installer. Volume Management calls destination inventory “verification.” Robocopy success can be accepted while junctions containing the payload are excluded. These are variations of the same defect: completion state is based on reaching the end of a procedure, not on proving the intended postcondition.

### Tests are coupled to implementation text

Several tests inspect source with regular expressions. This can protect a narrow regression, but it also rewards preserving code shape rather than behavior. The resume test is the clearest example: it requires the exact bare-name comparison that causes cross-source collisions.

### Historical preservation has overwhelmed maintainability

The repository contains useful history, but history is duplicated inside the active engineering surface. This increases scan cost, creates false candidate entry points, expands installer risk, and makes it difficult to identify deletion-safe or release-safe content.

### Safety boundaries are user-interface gestures, not enforced properties

Prompts, `pause`, comments, and `WhatIf` in selected tools are not enough. The dangerous paths need privilege checks, validated plans, immutable inputs, checked postconditions, rollback, and tests in disposable environments.

## What the Passing Tests Do Not Prove

The current green tests do **not** prove that:

- the full installer can complete on a clean supported Windows machine;
- upgrading preserves or restores an existing MyDefrag installation;
- uninstall targets the actual custom install directory;
- all TaylorDo scripts are placed in the MyDefrag script directory;
- scheduled tasks start in the required directory or execute the intended mode;
- automatic mode differs from interactive mode;
- every supported `.MyD` entry preprocesses without missing includes;
- the preprocessor exits nonzero on an invalid graph;
- two Volume Management sources with identically named root directories resume correctly;
- a completed backup can be restored through the stored junction layout;
- verification compares source and destination;
- retention cannot delete the only recoverable copy;
- the MySQL bootstrap executes successfully;
- the bundled MyDefrag executable has verified provenance;
- raw research captures are sanitized;
- disk optimization behavior is safe on a real disk.

Passing parser and static tests should therefore be reported as narrow evidence, not as release qualification.

## Required Remediation Order

### 1. Freeze distribution and define the canonical product

Fixes: CR-01, CR-02, CR-03, HI-07, HI-10, ME-01, ME-05.

- Do not distribute the current full installer.
- Create an explicit release manifest listing every included file and its source.
- Remove historical snapshots, raw research, generated logs, unfinished admin scripts, and build tools from the distributable input.
- Make `TaylorDoVs0_5` identity consistent across directory, project, installer, documentation, and release version.
- Keep `TaylorDoUi` and Volume Management outside the TaylorDo core build unless explicitly selected.

### 2. Replace installer optimism with a transaction

Fixes: CR-01, HI-10, ME-05.

- Stage and checksum all payloads before changing the machine.
- Preserve the current installation until the replacement passes validation.
- Abort on child-process failure.
- Copy the complete intended script tree to the correct location.
- Record the actual installed paths and use them during uninstall.
- Test clean install, upgrade, declined replacement, child failure, custom path, and uninstall in disposable VMs.

### 3. Quarantine privileged system-cleanup features

Fixes: CR-03.

- Exclude all unfinished cleanup scripts from packaging and menus.
- Do not reintroduce them until each mutation has a supported reverse operation and recovery checkpoint.
- Require a separate threat/safety review and disposable-VM tests.

### 4. Redesign scheduling and command entry points

Fixes: CR-02, HI-06.

- Anchor every batch script to its own directory.
- Eliminate the `Monthly`/`Montly` mismatch.
- Make mode selection immutable per run instead of copying shared fragments.
- Check every command result and stop on failure.
- Apply scheduler changes transactionally and restore the prior Windows/MyDefrag schedule on failure.
- Test the actual scheduled principal, action, working directory, and exit status.

### 5. Make preprocessing a strict build gate

Fixes: HI-01, HI-02.

- Define supported entry scripts in a manifest.
- Define one include-root rule and enforce it consistently.
- Return nonzero for missing files, cycles, ambiguous roots, or invalid syntax.
- Remove the `-IncIncludeLine` loop defect and add a bounded regression test.
- Refuse to publish an output containing error annotations.

### 6. Prove recovery before expanding backup behavior

Fixes: CR-04, HI-03, HI-04, HI-05, HI-09.

- Restore from recorded payloads rather than excluding `Data` junctions.
- Key resume state by stable source identity plus relative path.
- Generate a source manifest before copy and compare it with the destination.
- Make configuration validation mandatory and reject overlap/escape conditions.
- Add end-to-end backup, interruption, resume, verify, restore, and compare tests.

### 7. Establish one build and test authority

Fixes: HI-07, HI-09, ME-03.

- Replace or retire the stale solution.
- Remove missing project references and historical prototypes from the active build.
- Pin required SDKs, targeting packs, NSIS version, and plugins.
- Provide a root command that performs graph validation, parsers, unit tests, installer compile, package inventory, and documentation checks.
- Run that command in CI on a clean checkout.

### 8. Separate or repair the database and research subsystem

Fixes: HI-08, ME-04.

- Decide whether EntityDatabase belongs in this product repository.
- Select one migration-based MySQL schema authority.
- Execute it in a disposable MySQL instance in CI.
- Sanitize or remove raw captures and add automated secret/PII checks.
- Keep research imports out of release input regardless of repository placement.

### 9. Replace placeholder documentation with operational contracts

Fixes: ME-02 and every release gate dependent on human operation.

Prioritize architecture, clean install, upgrade, uninstall, scheduling, MyDefrag entry points, backup, restore, incident recovery, and developer build instructions. Documentation should state exact commands, prerequisites, expected results, rollback, and known limitations.

## Release Acceptance Gates

A future release candidate should not be approved until all of these are true:

- A clean checkout has one documented build command and produces a deterministic file manifest.
- No release input is selected by an uncontrolled recursive source-tree glob.
- Clean install, upgrade, declined replacement, failed dependency install, custom path, and uninstall pass in disposable VMs.
- The installer never removes the existing usable runtime before a verified replacement is staged.
- All scheduled tasks target existing files, use an explicit working-directory strategy, and pass under the installed principal.
- Automatic and interactive modes produce demonstrably different intended configuration.
- Every supported MyDefrag entry has a fully resolvable include graph and preprocessing fails closed.
- Destructive cleanup prototypes are absent from the package.
- Backup, interrupted resume, verification, restore, and byte/content comparison pass for multiple sources with duplicate directory names.
- Configuration validation rejects overlapping, escaping, duplicate, and invalid paths before mutation.
- The database bootstrap runs from empty state against the declared MySQL version.
- Third-party binaries have documented origin, accepted license, exact checksum, and an explicit update policy.
- Raw imports pass a reviewed sanitization policy.
- User installation, recovery, and troubleshooting documents are complete.
- All test/build/package checks run in CI from a clean environment.

## Validation Performed

| Check | Result | Interpretation |
| --- | --- | --- |
| Git/worktree inventory | 4,037 tracked entries; approximately 158.8 MiB; dirty tree preserved | Review snapshot is broad but not a clean release candidate |
| Git duplicate-blob inventory | 741 duplicate groups; 2,817 files in those groups | Substantial historical/current duplication |
| Solution build | Failed | Missing projects, stale UI errors, and invalid `WsGithubIo` executable |
| Active project static inventory | 858 declared items; 243 missing paths | Project file is not an authoritative active inventory |
| Active project SDK build | Failed | Missing .NET Framework 4.0 reference assemblies in current SDK environment |
| NSIS full-installer compile to temporary output | Succeeded with 10 warnings | Syntax compiles; runtime correctness is not established |
| Full-installer ownership tests | 2 passed | Ownership marker guard only |
| Volume Management Pester suite | 40 passed | Unit/static coverage passed; restore behavior remains unproved |
| MyDefrag feature-harness tests | 4 passed | Inventory/WhatIf/non-elevated safety checks passed |
| PowerShell parser scan | 52 files, 0 parser errors | Syntax only |
| Representative preprocessing | Exit 0 with 3 embedded error annotations | Confirms false-success behavior |
| Top-level include traversal | 20 entries; 19 resolved; `DefragAnyDisk.MyD` failed | One representative entry is incomplete |
| Root npm test | Failed: missing `test` script | Root package metadata is not an executable project |
| Documentation inventory | 50 of 57 Markdown files are placeholders | Documentation coverage is largely nominal |
| MyDefrag executable metadata | Version mismatch; unsigned; SHA-256 recorded | Provenance requires independent resolution |
| Redacted raw-import scan | 6 HTML files with sensitive-looking patterns | Classification and sanitization required |

No live installer, uninstaller, Task Scheduler, registry, service, pagefile, hibernation, System Restore, disk optimization, real backup/restore, or MySQL mutation was performed.

## Review Limitations

- The review was performed on the current dirty working tree. Some observed installer and Volume Management files contain user work in progress.
- Static analysis can establish contradictions and unsafe control flow, but it cannot measure every Windows-version-specific runtime effect.
- The NSIS compile proves parse/compile viability only; the installer was not executed.
- The MyDefrag engine was not run against a disk, and installed-engine parsing semantics were not exercised.
- Volume Management tests used safe temporary/process-local facilities. No real storage backup or restore was performed.
- The database schema was not applied to a live MySQL instance.
- Sensitive-looking capture values were detected by patterns and deliberately not reproduced. Their current validity or confidentiality was not tested.
- The bundled executable was not reverse engineered or submitted to external analysis.
- `TaylorDoUi` build errors are evidence that the solution is stale, not evidence that the stale prototype must be repaired or returned to product scope.

These limits reduce claims about live consequences. They do not weaken the release blockers established directly by ordering, missing paths, wrong targets, unchecked failures, and contradictory control flow.

## Evidence Index

Primary TaylorDo evidence:

- `TaylorDoVs0_5\src\Commands\Install\TaylorDoSetupFull.nsi:445-545` — MyDefrag install ordering and failure handling.
- `TaylorDoVs0_5\src\Commands\Install\TaylorDoSetupFull.nsi:553-685` — broad source copy, script deletion/deployment, and environment scope.
- `TaylorDoVs0_5\src\Commands\Install\TaylorDoSetupFull.nsi:883-974` — fixed uninstall path, ownership guard, and recursive removal.
- `TaylorDoVs0_5\src\Commands\TaskScheduler\DoTaskScheduleInstall.bat:7-39` — malformed pauses, task targets, principals, dates, and schedule mutation.
- `TaylorDoVs0_5\src\Scripts\ScriptsAutomatic\DailyAutomatic.bat:9-10` — unanchored relative calls.
- `TaylorDoVs0_5\src\Commands\DoDefragAutomaticOn.bat:7-8` — automatic mode disabled in code.
- `TaylorDoVs0_5\src\Commands\DoDefragAutomaticOff.bat:7` — same interactive copy as “On.”
- `TaylorDoVs0_5\src\Commands\DoSortRegular.bat:12-16` — malformed mode destination.
- `TaylorDoVs0_5\src\Scripts\ScriptsDaily\SysDaily.bat:9-39` — dead skip check and path-dependent launch.
- `TaylorDoVs0_5\src\Commands\DoSysCleanStep1Start.bat:14-97` — unfinished destructive cleanup.
- `TaylorDoVs0_5\src\Commands\DoSysCleanStep3Logon.bat:29-40` — unbounded service-start loop.
- `TaylorDoVs0_5\src\mydefrag-preprocess.ps1:110-180` — swallowed graph errors, loop defect, and include-root logic.
- `TaylorDoVs0_5\src\mydefrag-preprocess.ps1:300-317` — successful artifact completion despite embedded errors.
- `TaylorDoVs0_5\src\Scripts\DefragAnyDisk.MyD:14-22` — representative include graph and missing target.
- `MdmDefrag.sln:14-35` — stale and missing project inventory.
- `TaylorDoVs0_5\TaylorDoVs0_4.csproj:6-9` — active identity and framework mismatch.

Volume Management evidence:

- `apps\Vm\VolumeManagement\Private\Invoke-VmRunCore.ps1:173-205` — global resume state across sources.
- `apps\Vm\VolumeManagement\Private\Invoke-VmRunCore.ps1:249-254` — `Data` junction creation.
- `apps\Vm\VolumeManagement\Private\Invoke-VmRunCore.ps1:387-465` — bare-name resume identity.
- `apps\Vm\VolumeManagement\Private\Invoke-VmRunCore.ps1:511-546` — destination-only “verification.”
- `apps\Vm\VolumeManagement\Public\Restore-VmStorageRun.ps1:20-44` — restore from `Data` with `/XJ`.
- `apps\Vm\VolumeManagement\Public\Test-VmVolumeConfiguration.ps1:20-33` — shallow validation.
- `apps\Vm\VolumeManagement\Public\New-VmBackupRun.ps1:18-31` — validation bypass.
- `apps\Vm\Tests\VolumeManagement.VolumeManagement.Tests.ps1:722-723` — test that preserves the bare-name comparison.

Database and documentation evidence:

- `data\dict\MySql\EntityDatabase\schema\Bootstrap_Database.sql:17-95` — contradictory contact rules and invalid partial indexes.
- `data\dict\MySql\EntityDatabase\schema\Bootstrap_Database.sql:241-245` — “optional” sample data executed unconditionally.
- `data\dict\MySql\EntityDatabase\schema\Create_ContactTable.sql:1-38` — divergent contact schema.
- `data\dict\MySql\EntityDatabase\scripts\bootstrap-dev.ps1:38-77` — separate bootstrap authority.
- `docs\developer\ARCHITECTURE.md:6-10` — placeholder architecture documentation.
- `docs\user\INSTALL.md:6-10` — placeholder installation documentation.
- `docs\user\TROUBLESHOOTING.md:6-10` — placeholder troubleshooting documentation.
- `package.json` — incomplete root package fragment.
- `.markdownlint.json` — zero-byte lint configuration.

The evidence supports a blunt conclusion: TaylorDo contains valuable domain work, but its current engineering system does not reliably transform that work into a safe, installable, scheduled, testable, or recoverable product.
