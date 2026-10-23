# Tag Index: MdmTaylorDo

Shared tag meanings are defined in `D:\AI\.AI\Standards\Shared_Tag_Index.md`.
This project index extends that vocabulary and maps MdmDefrag tags to project
artifacts and evidence.

## Project Identity

- Project ID: `mdm-defrag`
- Project root: `D:\MdmTaylorDo\MdmDefrag`
- Project tag: `project/mdm-defrag`

## Project Tag Index

<!-- markdownlint-disable MD013 -->

| Tag | Description | Cardinality and applicability | Indexed artifacts |
| --- | --- | --- | --- |
| `project/mdm-defrag` | Validated MdmDefrag identity. | Exactly one on project artifacts. | `.codex\ai-project.json`; `Status\` |
| `component/taylordo` | TaylorDo application and setup deliverables. | One or more components where applicable. | `TaylorDoUi\`; `TaylorDoVs0_5\` |
| `component/mydefrag-scripts` | MyDefrag analysis and display scripts. | One or more components where applicable. | `TaylorDoVs0_5\src\Scripts\` |
| `component/entity-database` | MySQL entity and web-resource persistence. | One or more components where applicable. | `data\dict\MySql\EntityDatabase\` |
| `component/research-capture` | Forum, website, and page-research capture. | One or more components where applicable. | `data\dict\MySql\EntityDatabase\scripts\`; `runs\2026-08-16\` |
| `area/database` | Database schema and data-access work. | Shared meaning; index when used locally. | `data\dict\MySql\EntityDatabase\schema\`; `data\dict\MySql\EntityDatabase\migrations\` |
| `area/device-validation` | Camera and device permission validation. | Shared meaning; index when used locally. | `runs\2026-08-16\20260816-1753_c84273e6_Re-request-Codex-camera-and-device-approvals` |
| `area/research` | Forum and website evidence gathering. | Shared meaning; index when used locally. | `runs\2026-08-16\20260816-1528_3c3d7ee0_forum-and-website-research-links` |
| `area/project-status` | Monthly MdmDefrag reporting. | One on monthly reports. | `Status\*.md` |
| `workflow/evidence` | Structured or reviewable evidence. | Conditional. | `runs\` |

## Aliases And Deprecations

| Alias or deprecated tag | Replacement | Rule |
| --- | --- | --- |
| `component/mysql-database` | `component/entity-database` | Preserve legacy use; use the narrower entity-database value for new artifacts. |
| `area/web-research` | `component/research-capture` and `area/research` | Use component and area tags together when both dimensions apply. |

<!-- markdownlint-enable MD013 -->

## Cardinality And Applicability

- Apply exactly one project, status, and phase tag to governed objects.
- Apply only component and area tags supported by the object's actual scope.
- Device and research tags describe evidence, not unverified capability.

## Index Maintenance

- Preserve prior tag meanings and document replacements.
- Map each project-specific value to at least one artifact or planned use.
- Keep contextual tags on indexed objects; this file remains the discovery index.
