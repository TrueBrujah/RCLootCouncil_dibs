# Implementation Plan: LibRichTextEditor-1.0

**Branch**: `031-rich-text-editor` | **Date**: 2026-12-04 | **Spec**: [spec.md](spec.md)

## Summary

Create a standalone, versioned Lua library that registers AceGUI editor and viewer widgets through LibStub, stores documents as bounded portable Markdown-derived text, and parses/renders an explicitly allowlisted subset without raw HTML or arbitrary WoW escape sequences. Reuse the repository's current AceGUI and LibStub copies without changing them; do not embed an external parser. Start Dibs integration by rendering and editing existing season description/rule fields through their existing revisioned, permission-checked owners. A separate event-description field and calendar wire-schema change are out of scope for this initial integration.

## Technical Context

**Language/Version**: WoW Retail Lua, compatible with the project's Lua 5.1 conventions.

**Primary Dependencies**: Existing LibStub (minor 2) and AceGUI-3.0 (minor 41); approved Lato regular, bold, italic, and bold-italic static TTFs under SIL OFL 1.1. No new code dependency.

**Storage**: Library is stateless with respect to SavedVariables. It reads/writes document strings only through its owner. The first Dibs integration reuses existing season `description` and `raidRules` fields; no new schema or sync field.

**Testing**: Existing Fengari test harness (`tests/run.lua`) with bounded targeted suites; Lua syntax/load checks where available; deterministic parser/security fixtures and a reproducible performance benchmark. Retail checks are separate and must not be inferred from simulation.

**Target Platform**: World of Warcraft Retail UI, using the interface range declared by the current addon TOC; target-specific native links and UI behavior require an in-client check.

**Project Type**: Reusable embedded Lua UI library plus a standalone example addon and one existing-addon integration.

**Performance Goals**: Meet SC-004 for a 10,000-character document at configured nesting limits in the documented benchmark environment. The benchmark includes parsing and FontString layout using reusable test doubles. Parsing/rendering is bounded and does not create an unjustified permanent OnUpdate loop.

**Constraints**: UTF-8 and Lua 5.1 compatibility; only verified WoW UI APIs; no protected-action bypass, no arbitrary document code, no unsanitized native links or textures, no third-party library edits, and no new Dibs persistence/sync fields. Fixed licensed font assets are used only for renderer-selected bold/italic faces; documents cannot select font paths. Widget state and callbacks must be cleared on AceGUI release.

**Scale/Scope**: MVP parser/editor/viewer, versioned AceGUI widgets, English/French UI text, supported native reference evaluation, standalone demo, API/format docs, tests, and an initial season text integration. The preview uses bounded FontString runs for actual bold/italic typography; remaining unsupported styles retain an explicit plain-text fallback. Optional advanced features are gated by safe, demonstrated feasibility.

## Constitution Check

*GATE: Must pass before implementation and re-check after design.*

| Principle/gate | Plan evidence | Status |
|---|---|---|
| I. WoW API compliance | Use source editing and FontString APIs only through verified APIs; no protected gameplay automation. Actual font loading and layout remain manual Retail checks. | PASS |
| VII. Optional RCLootCouncil | Library and initial integration do not depend on RCLootCouncil or alter its core. | PASS |
| XI/XVII. Authority and data isolation | Library owns no Dibs persistence or policy. Existing season writes keep current service, revision, authorization, guild isolation, and sync paths. | PASS |
| XVI. Embedded framework integration | Reuse existing LibStub/AceGUI; no vendor source or version changes. Bundle only the specifically approved unmodified OFL fonts, retain their license and source fingerprints, and load first-party code after the framework. Keep standalone Dibs tests. | PASS |
| XVIII. Diagnostics and localization | EN/FR fallback; report sanitized validation error codes without logging document contents, identifiers, or links. | PASS |
| XIX. Change notes/versioning | Add a dated changelog entry; do not publish or commit. Apply the project's version gate when a source commit/release is prepared. | PASS |
| Protected UI and combat safety | No protected templates/actions; Dibs creation/refresh continues through current combat-aware UI lifecycle. | PASS |
| External library integrity | First-party implementation is placed outside `src/libs/`; no external file is changed, patched, copied, or repackaged. | PASS |

**Pre-research result**: PASS. No constitution exception is required.

## Research Decisions

See [research.md](research.md). The selected implementation is a small first-party parser/sanitizer because the active candidate renderer does not provide the required input and processing bounds and does not render real inline bold/italic. EditBox is source editing, not rich-text editing; SimpleHTML has documented inline-style limitations. No feature is called WYSIWYG.

## Project Structure

```text
src/
├── LibRichTextEditor-1.0/
│   ├── LibRichTextEditor-1.0.lua
│   ├── LibRichTextEditor-1.0.xml
│   ├── LibRichTextEditor-Finalize.lua
│   ├── Core/
│   │   ├── Document.lua
│   │   ├── Parser.lua
│   │   ├── Sanitizer.lua
│   │   ├── Serializer.lua
│   │   └── History.lua
│   ├── Editor/
│   │   ├── Selection.lua
│   │   └── Commands.lua
│   ├── Renderer/
│   │   ├── SimpleHTML.lua
│   │   └── FontString.lua
│   ├── Fonts/
│   │   ├── Lato-Regular.ttf
│   │   ├── Lato-Bold.ttf
│   │   ├── Lato-Italic.ttf
│   │   ├── Lato-BoldItalic.ttf
│   │   ├── OFL.txt
│   │   └── PROVENANCE.txt
│   ├── Widgets/
│   │   ├── WidgetSupport.lua
│   │   ├── AceGUIWidget-RichTextEditor.lua
│   │   └── AceGUIWidget-RichTextViewer.lua
│   ├── Locales/
│   │   ├── enUS.lua
│   │   └── frFR.lua
│   ├── API.md
│   ├── README.md
│   ├── LICENSE
│   └── CHANGELOG.md
├── ui/
│   ├── OfficerUI.lua
│   └── PlayerUI.lua
└── RCLootCouncil_dibs.toc

examples/
└── LibRichTextEditorDemo/
    ├── LibRichTextEditorDemo.toc
    ├── LibRichTextEditorDemo.lua
    └── README.md

tests/
├── unit/
│   ├── rich_text_document_spec.lua
│   ├── rich_text_editor_spec.lua
│   └── rich_text_sanitizer_spec.lua
│   ├── rich_text_renderer_spec.lua
│   └── rich_text_links_spec.lua
├── integration/
│   ├── rich_text_editor_widget_spec.lua
│   ├── rich_text_widget_lifecycle_spec.lua
│   ├── rich_text_dibs_integration_spec.lua
│   └── rich_text_package_spec.lua
└── performance/
    └── rich_text_performance_spec.lua
```

The FontString renderer consumes only sanitized AST nodes. The SimpleHTML renderer
remains available as a safe markup projection for non-widget consumers; the AceGUI
editor and viewer use FontString runs for visible preview text.

The standalone package is assembled by
`scripts/Build-RichTextEditorDemo.ps1`; generated output remains under ignored
`dist/`.

The unit test slice also includes
`rich_text_editor_spec.lua`, `rich_text_renderer_spec.lua`, and
`rich_text_links_spec.lua`; package layout is checked by
`rich_text_package_spec.lua`. The standalone tree is built by
`scripts/Build-RichTextEditorDemo.ps1`.

**Structure Decision**: First-party library code is kept in `src/LibRichTextEditor-1.0/`, not the protected third-party `src/libs/` tree. It is loaded through a dedicated XML include after LibStub/AceGUI and before Dibs screens that create its widgets. The demo remains outside the addon source package and demonstrates the library without loading Dibs. Tests remain isolated from live SavedVariables and raid traffic.

## Phase 0: Research

Completed in [research.md](research.md): compared upstream availability, release activity, licenses, Retail interface metadata, parser/widget source, Blizzard UI API documentation mirrors, and the current calendar/season text contracts. Following explicit user approval on 2026-12-05, the design now includes four unmodified Lato static faces from the pinned Google Fonts revision recorded in `research.md`.

## Phase 1: Design

- [Data model](data-model.md): document, validated AST, render result, editor history and widget ownership.
- [Public API and format contract](contracts/public-api.md): versioning, methods, callbacks and lifecycle.
- [Markdown and rendering contract](contracts/format.md): bounded grammar, escaping, links, bundled font faces and explicit fallback for remaining unsupported styles.
- [Quickstart](quickstart.md): targeted automated, benchmark, package and manual Retail validation.
- Amend the existing seasonal feature documentation only to record the initial rich-text presentation of existing season fields; do not add calendar event payloads, SavedVariables, or sync fields.

## Post-design Constitution Check

| Gate | Design evidence | Status |
|---|---|---|
| No authority/storage migration | Library remains a projection/editor; Dibs save continues through existing season service APIs and captured revisions. | PASS |
| No untrusted markup passthrough | Parser emits bounded nodes; renderer creates fixed-font FontString runs and validated references; user input cannot choose a font or raw UI markup. | PASS |
| Compatibility and API limits | Unknown grammar becomes inert text; actual native behavior remains a Retail gate; no WYSIWYG claim. | PASS |
| External dependencies | Four unmodified OFL font files are approved and pinned with license/provenance; embedded AceGUI/LibStub files remain read-only. | PASS |
| Release/integration scope | No commit, push, install, remote repository, or publication. Changelog and active version checked before any future commit. | PASS |

**Post-design result**: PASS. No unresolved research clarification or constitution violation remains.

## Complexity Tracking

No constitution violations or additional architecture layers are justified. The separate parser, document model, sanitizer, serializer, and history are retained only to make the security and portability requirements independently testable.
