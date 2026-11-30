# TaylorDo

TaylorDo supplies MyDefrag automation while keeping authoring tools, disk
execution, and optional storage orchestration in distinct system boundaries.

## System Boundary Assessment

The intended active relationship is:

1. VSCodium and MyDefrag Syntax provide the authoring and validation
   environment.
2. TaylorDo supplies MyDefrag scripts, configuration mutation, and scheduling.
3. MyDefrag performs the disk operation.
4. Volume Management is optional higher-level storage orchestration, not a
   dependency of TaylorDo's core execution.
