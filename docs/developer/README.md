# TaylorDo Developer Documentation

Status: Active

Audience: TaylorDo maintainers, script authors, reviewers, and release
engineers.

## Start Here

- [Development environment](DEVELOPMENT-ENVIRONMENT.md) defines the required
  VSCodium and MyDefrag Syntax authoring toolchain and provides exact commands,
  prerequisites, safety boundaries, and expected results for the available
  TaylorDo, MyDefrag, Volume Management, installer, and MyDefrag Syntax tests.
- [TaylorDo, MyDefrag, and Volume Management review](TaylorDoMyDefragVolumeManagementReview.md)
  is the accepted assessment, repair, and ToDo baseline for the current project
  phase.
- [Volume Management architecture](../../apps/Vm/docs/ARCHITECTURE.md) describes
  the standalone PowerShell module and its current scope.
- [Naming conventions](<Development Standards – Naming Conventions.md>) define
  PascalCase filenames for new or renamed descriptive Markdown documents.

## Component Boundaries

TaylorDo owns MyDefrag policy, scripts, configuration, installation, and
scheduling. MyDefrag is the execution engine. MyDefrag Syntax and VSCodium form
the required development environment. Volume Management is an optional,
higher-level storage orchestration utility that can work with TaylorDo and
other utilities without becoming a core TaylorDo runtime dependency.

`TaylorDoUi` is a stale marker/prototype. It is not the TaylorDo product, an
active control plane, or a release component.

End-user instructions belong under `docs/user`. Design, maintenance, build,
validation, and review material belongs under `docs/developer`.
