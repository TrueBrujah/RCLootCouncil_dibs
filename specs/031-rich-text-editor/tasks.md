---
description: "Implementation tasks for LibRichTextEditor-1.0"
---

# Tasks: LibRichTextEditor-1.0

**Input**: Design documents from `specs/031-rich-text-editor/`

**Prerequisites**: `plan.md`, `spec.md`, `research.md`, `data-model.md`, `contracts/`, and `quickstart.md`

**Tests**: Tests are explicitly required by the feature specification. Add focused regression cases before the implementation they protect and verify they fail for the missing behavior.

**Organization**: Tasks are grouped by user story and ordered by required dependencies.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel because files and prerequisites are independent
- **[Story]**: Maps to the corresponding user story in `spec.md`
- Every task names its concrete file path.

## Phase 1: Setup

**Purpose**: Establish first-party library loading without modifying embedded third-party libraries.

- [X] T001 Create the `src/LibRichTextEditor-1.0/` directory structure and XML load manifest, then include it after embedded LibStub/AceGUI and before Dibs UI callers in `src/RCLootCouncil_dibs.toc`.
- [X] T002 Add a no-Dibs library test bootstrap in `tests/helpers/rich_text_library.lua` that loads library chunks with LibStub/AceGUI doubles and verifies the global `Dibs` namespace is not required.

---

## Phase 2: Foundational

**Purpose**: Define shared bounds, locale fallback, and stable errors required by every story.

- [X] T003 Add the shared library constants, locale lookup, bounded diagnostics, and explicit error codes in `src/LibRichTextEditor-1.0/LibRichTextEditor-1.0.lua` and `src/LibRichTextEditor-1.0/Locales/enUS.lua`.
- [X] T004 Add French and English library-owned toolbar/help labels in `src/LibRichTextEditor-1.0/Locales/frFR.lua` and `src/LibRichTextEditor-1.0/Locales/enUS.lua`.

**Checkpoint**: First-party library code is loadable in the addon order, and tests can load it without Dibs.

---

## Phase 3: User Story 1 - Edit and preview portable rich text (Priority: P1) 🎯 MVP

**Goal**: Create and edit portable Markdown-derived documents with formatting commands, UTF-8 character counts, bounded history, and a separate preview.

**Independent Test**: Run document/UTF-8/editor tests and verify formatting actions preserve source, history behaves correctly, and the preview reflects supported styles or their documented fallback.

### Tests for User Story 1

- [X] T005 [P] [US1] Add parser/serializer round-trip, block formatting, toolbar-command, and 1,000 deterministic valid UTF-8 fixtures; assert at least 990 preserve exact source for SC-005 in `tests/unit/rich_text_document_spec.lua`.
- [X] T006 [P] [US1] Add UTF-8 count, limit boundary, selection/caret, insertion, and undo/redo regression cases in `tests/unit/rich_text_editor_spec.lua`.

### Implementation for User Story 1

- [X] T007 [US1] Implement document validation, UTF-8 counting, parser, serializer, supported formatting tokens, and plain-text fallback in `src/LibRichTextEditor-1.0/Core/Document.lua`, `src/LibRichTextEditor-1.0/Core/Parser.lua`, and `src/LibRichTextEditor-1.0/Core/Serializer.lua`.
- [X] T008 [US1] Implement bounded history, cursor/selection tracking, insertion, and formatting commands in `src/LibRichTextEditor-1.0/Core/History.lua`, `src/LibRichTextEditor-1.0/Editor/Selection.lua`, and `src/LibRichTextEditor-1.0/Editor/Commands.lua`.
- [X] T009 [US1] Implement editor widget methods, toolbar, multiline editing, character counter, separate preview, and change callbacks in `src/LibRichTextEditor-1.0/Widgets/AceGUIWidget-RichTextEditor.lua`.
- [X] T010 [US1] Run the focused User Story 1 suites and record any native selection/style limitation in `specs/031-rich-text-editor/research.md` and `specs/031-rich-text-editor/contracts/format.md`.

**Checkpoint**: The editor can set/get a portable document, apply supported formatting, undo/redo, and retain valid UTF-8 without silent truncation.

---

## Phase 4: User Story 2 - Safely view shared or imported documents (Priority: P1)

**Goal**: Safely render untrusted documents with allowlisted output, bounded parsing, and explicit errors.

**Independent Test**: Run hostile-input, parser-budget, link-scheme, and renderer-escaping suites; assert no raw HTML or user WoW escape sequence reaches SimpleHTML.

### Tests for User Story 2

- [X] T011 [P] [US2] Add fixtures for raw HTML, WoW escape injection, malformed delimiters, disallowed links, hostile textures/atlases, invalid UTF-8, nested input, and oversized documents in `tests/unit/rich_text_sanitizer_spec.lua`.
- [X] T012 [P] [US2] Add output allowlist and visible fallback assertions in `tests/unit/rich_text_renderer_spec.lua`.

### Implementation for User Story 2

- [X] T013 [US2] Implement UTF-8/size/depth/node/operation validation, raw-markup escaping, URL and reference allowlists, and stable validation diagnostics in `src/LibRichTextEditor-1.0/Core/Sanitizer.lua`.
- [X] T014 [US2] Implement bounded AST-to-SimpleHTML rendering and readable fallback generation in `src/LibRichTextEditor-1.0/Renderer/SimpleHTML.lua`.
- [X] T015 [US2] Implement the read-only viewer widget, render diagnostics, hyperlink callbacks, and safe release behavior in `src/LibRichTextEditor-1.0/Widgets/AceGUIWidget-RichTextViewer.lua`.
- [X] T016 [US2] Run parser/security suites and revise `specs/031-rich-text-editor/contracts/format.md` only where tests establish a narrower supported grammar; preserve all fail-closed requirements.

**Checkpoint**: Untrusted content is inert, bounded, and readable on malformed or unsupported syntax.

---

## Phase 5: User Story 3 - Embed a reusable AceGUI editor or viewer (Priority: P1)

**Goal**: Expose stable LibStub/AceGUI APIs and prove version coexistence and complete widget pooling cleanup without Dibs.

**Independent Test**: Load the library without Dibs, resolve it through LibStub, create both widgets, exercise the public API, and release/reacquire them 100 times.

### Tests for User Story 3

- [X] T017 [P] [US3] Add tests for library minor coexistence, missing AceGUI degradation, public method results, and no-Dibs loading in `tests/integration/rich_text_editor_widget_spec.lua`.
- [X] T018 [P] [US3] Add exactly 100 consecutive acquire/release cycles verifying callbacks, source strings, history, locale, limits, timers, read-only state, and child-widget cleanup in `tests/integration/rich_text_widget_lifecycle_spec.lua`.

### Implementation for User Story 3

- [X] T019 [US3] Register `LibRichTextEditor-1.0` using LibStub and expose the documented API in `src/LibRichTextEditor-1.0/LibRichTextEditor-1.0.lua`.
- [X] T020 [US3] Register `RichTextEditor` and `RichTextViewer` with AceGUI and fully reset their pooled state in `src/LibRichTextEditor-1.0/Widgets/AceGUIWidget-RichTextEditor.lua` and `src/LibRichTextEditor-1.0/Widgets/AceGUIWidget-RichTextViewer.lua`.
- [X] T021 [US3] Run no-Dibs and 100-cycle lifecycle tests, then update `specs/031-rich-text-editor/contracts/public-api.md` to match verified public behavior without weakening required safeguards.

**Checkpoint**: Both widgets coexist with newer LibStub library copies and release all owner-specific state.

---

## Phase 6: User Story 4 - Preserve Dibs text and integrate progressively (Priority: P2)

**Goal**: Use the library for existing season rules/descriptions while preserving existing Dibs ownership and authorization.

**Independent Test**: View existing plain text, edit an authorized draft or published rule through existing seasonal service calls, and verify revisions/permissions remain in force with no new ledger or sync records.

### Tests for User Story 4

- [X] T022 [P] [US4] Add UI integration coverage for plain-text compatibility, read-only display, existing revision capture, rejected writes, and no direct persistence calls in `tests/integration/rich_text_dibs_integration_spec.lua`.

### Implementation for User Story 4

- [X] T023 [US4] Replace the Player seasonal rules plain label with `RichTextViewer` while retaining the existing season projection and localization in `src/ui/PlayerUI.lua`.
- [X] T024 [US4] Replace the Officer draft/published rules multiline text controls with `RichTextEditor`, keeping `UpdateDraft`/`PublishSeasonPolicy`, captured revisions, existing error paths, and permission checks in `src/ui/OfficerUI.lua`.
- [X] T025 [US4] Add a changelog entry and update the 029 season feature's rich-text addendum in `CHANGELOG.md`, `specs/029-seasonal-raid-roster/spec.md`, and `specs/029-seasonal-raid-roster/plan.md`; do not add event payloads, SavedVariables, or sync fields.

**Checkpoint**: Existing season strings remain readable and edits still pass through the original service/revision boundary.

---

## Phase 7: User Story 5 - Use verified World of Warcraft references (Priority: P2)

**Goal**: Support only validated native references and safe insertion/tooltip behavior; keep unsupported reference classes inert.

**Independent Test**: Run reference fixtures for every implemented identifier type and complete the linked Retail checks before claiming client support.

### Tests for User Story 5

- [X] T026 [P] [US5] Add identifier validation and forbidden-scheme fixtures for item, spell, quest, player, URL, and invalid link payloads in `tests/unit/rich_text_links_spec.lua`.
- [X] T027 [P] [US5] Add insertion tests proving malformed WoW hyperlink strings are rejected and generated source uses portable identifiers in `tests/integration/rich_text_editor_widget_spec.lua`.

### Implementation for User Story 5

- [X] T028 [US5] Implement strict parsers and render/tooltip handlers for verified item, spell, quest, and player link kinds in `src/LibRichTextEditor-1.0/Core/Sanitizer.lua` and `src/LibRichTextEditor-1.0/Renderer/SimpleHTML.lua`.
- [X] T029 [US5] Implement safe `InsertItemLink`/`InsertSpellLink` conversion and copy-only external URL handling in `src/LibRichTextEditor-1.0/Editor/Commands.lua` and the two AceGUI widgets.
- [X] T030 [US5] Record Retail results, unsupported texture/atlas/raid-marker/role/class-color references, and a viability decision for each advanced feature in FR-017 in `specs/031-rich-text-editor/quickstart.md` and `specs/031-rich-text-editor/contracts/format.md`.

**Checkpoint**: No unverified native markup is accepted and no external link is automatically opened.

---

## Phase 8: User Story 6 - Obtain a portable example and API guidance (Priority: P2)

**Goal**: Provide a usable independent example, distribution instructions, API/format docs, and license attribution.

**Independent Test**: Follow the example instructions with the library and AceGUI available but Dibs absent; verify both widgets and every documented public method.

### Tests for User Story 6

- [X] T031 [P] [US6] Add a packaging/layout test that builds a local library/demo addon tree from the single first-party source and verifies required TOC/XML/license files in `tests/integration/rich_text_package_spec.lua`.

### Implementation for User Story 6

- [X] T032 [US6] Create the independent example addon's TOC, source, error examples, editor/viewer showcase, and installation guide in `examples/LibRichTextEditorDemo/LibRichTextEditorDemo.toc`, `examples/LibRichTextEditorDemo/LibRichTextEditorDemo.lua`, and `examples/LibRichTextEditorDemo/README.md`.
- [X] T033 [US6] Add independent library installation/API/format documentation and MIT attribution in `src/LibRichTextEditor-1.0/README.md`, `src/LibRichTextEditor-1.0/LICENSE`, and `src/LibRichTextEditor-1.0/CHANGELOG.md`.
- [X] T034 [US6] Add a non-destructive local package builder for the library and demo in `scripts/Build-RichTextEditorDemo.ps1`; keep all output under ignored `dist/` and do not publish or install it.
- [X] T035 [US6] Run the package/layout test and verify the example loads without RCLootCouncil_Dibs in the documented local test setup.

**Checkpoint**: A developer can reproduce the independent demo/package from repository files with licenses and dependencies explained.

---

## Final Phase: Polish and Cross-Cutting Validation

**Purpose**: Validate requirements, docs, load order, performance evidence, and residual Retail gates.

- [X] T036 [P] Add a bounded 10,000-character parse plus FontString-layout benchmark with 25 iterations; fail when p95 exceeds 100 ms and report runtime, nesting, median, and p95 in `tests/performance/rich_text_performance_spec.lua` and `specs/031-rich-text-editor/quickstart.md`.
- [X] T037 Run the combined targeted Fengari suites and `git diff --check` using the commands in `specs/031-rich-text-editor/quickstart.md`.
- [X] T038 Verify addon TOC/XML load order, locale coverage, library file packaging, and no changes inside `src/libs/` with `tests/integration/toc_load_spec.lua`, `scripts/Test-DibsAddonFiles.ps1`, and a scoped diff review.
- [X] T039 Complete or explicitly leave open the Retail-client checks in `specs/031-rich-text-editor/quickstart.md`; never mark unexecuted native/API, combat, styling, or pooling checks as passing.

## Approved preview typography extension (2026-12-05)

**Goal**: Render bold and italic text with actual font faces rather than stripping the delimiters in the preview.

- [X] T040 [P] [US6] Include the four approved, unmodified Lato static font files and SIL OFL 1.1 license, and record their pinned source revision, copyright notice, and SHA-256 fingerprints in `src/LibRichTextEditor-1.0/Fonts/`.
- [X] T041 [US1] Implement bounded FontString flow layout for sanitized document runs, including fixed regular/bold/italic/bold-italic faces, line wrapping, headings, colors, and validated native links in `src/LibRichTextEditor-1.0/Renderer/FontString.lua`.
- [X] T042 [US1] Replace SimpleHTML as the visible editor/viewer preview with the reusable FontString renderer; preserve widget pooling, resize, scroll, link callbacks, and explicit fallback diagnostics in `src/LibRichTextEditor-1.0/Widgets/WidgetSupport.lua`, `src/LibRichTextEditor-1.0/Widgets/AceGUIWidget-RichTextEditor.lua`, and `src/LibRichTextEditor-1.0/Widgets/AceGUIWidget-RichTextViewer.lua`.
- [X] T043 [US1] Add focused tests for style-face selection, Unicode measurement/wrapping, nested styles/colors, links, segment limits, missing-font fallback, and widget reuse in `tests/unit/rich_text_renderer_spec.lua`, `tests/helpers/rich_text_library.lua`, and `tests/integration/rich_text_editor_widget_spec.lua`.
- [X] T044 [US6] Include and validate the approved font license and assets in the standalone package builder and demo instructions in `scripts/Build-RichTextEditorDemo.ps1`, `tests/integration/rich_text_package_spec.lua`, and `src/LibRichTextEditor-1.0/README.md`.
- [X] T045 Update the rendering contract and changelogs, run focused suites and package validation, and leave in-client typography/scrolling checks explicitly pending in `specs/031-rich-text-editor/contracts/format.md`, `specs/031-rich-text-editor/quickstart.md`, `CHANGELOG.md`, and `src/LibRichTextEditor-1.0/CHANGELOG.md`.

---

## Dependencies & Execution Order

### Phase dependencies

- Setup (Phase 1) precedes all implementation.
- Foundational (Phase 2) precedes all user stories.
- User Stories 1–3 deliver the independent core and are prerequisites for Dibs integration and the standalone demo.
- User Story 2's security work is required before User Story 5 native links can be enabled.
- User Story 4 uses the completed versioned editor/viewer and does not change library security policy.
- User Story 5 is optional native-reference capability beyond the core MVP; unsupported features remain inert and documented.
- User Story 6 and final validation follow the stable public API.

### User-story and renderer dependencies

- **US1 (P1)**: Depends on Setup and Foundational; standalone editor/format core.
- **US2 (P1)**: Depends on Setup and Foundational; parser hardening and viewer.
- **US3 (P1)**: Depends on Setup and Foundational; widget versioning and lifecycle.
- **US4 (P2)**: Depends on US1, US2, and US3.
- **US5 (P2)**: Depends on US2 and US3.
- **US6 (P2)**: Depends on US1, US2, and US3; native examples may additionally depend on US5.
- T040 supplies and fingerprints the fonts before T041 implements font selection.
- T041 depends on the sanitized AST from T007/T013/T014; T042 depends on T041.
- T043 validates T041/T042; T044 packages the assets from T040; T045 follows implementation, tests, and package validation.

### Parallel opportunities

- T005 and T006 can be authored in parallel after the shared test loader exists.
- T011 and T012 can be authored in parallel.
- T017 and T018 can be authored in parallel.
- T022 and T026 can be authored in parallel after their respective test helpers exist.
- T031 can be authored alongside documentation tasks T032–T033 because it targets a distinct test file; package building T034 depends on the final source layout.

## Parallel Example: Parser Security and UI Contracts

```text
Task: Add hostile-input fixtures in tests/unit/rich_text_sanitizer_spec.lua
Task: Add renderer output allowlist fixtures in tests/unit/rich_text_renderer_spec.lua
Task: Add lifecycle tests in tests/integration/rich_text_widget_lifecycle_spec.lua
```

## Implementation Strategy

### MVP

Complete Setup, Foundational, and User Stories 1–3 first. Validate portable source editing, safe viewing, and pooled AceGUI lifecycle without Dibs. Do not add native references or Dibs integration until the standalone core and hostile-input tests pass.

### Incremental delivery

1. Establish the first-party load path and test bootstrap.
2. Deliver the standalone editor, format model, and safe viewer.
3. Validate LibStub coexistence and widget recycling.
4. Integrate existing season description/rule fields through current Dibs owners.
5. Add only native reference kinds that pass validation and Retail review; leave others inert.
6. Deliver the demo, docs, local package check, performance evidence, and explicit Retail status.

## Notes

- `[P]` means independent files and prerequisites only; all task descriptions retain exact paths.
- Tests precede implementation within each story.
- No remote repository, release, push, live install, calendar wire-schema change, or third-party library modification is authorized by this task list.

## Approved list and toolbar corrections (2026-12-06)

- [X] T046 Add regression coverage and implement sequential hierarchical ordered-list labels; bind toolbar actions safely for WoW Lua, surface palette-creation failures, bump the library/widget minors, and update the format/API documentation and changelogs in `src/LibRichTextEditor-1.0/`, `tests/unit/rich_text_editor_spec.lua`, `tests/unit/rich_text_renderer_spec.lua`, and `specs/031-rich-text-editor/`.

## Approved palette positioning correction (2026-12-06)

- [X] T047 Anchor the color palette to its triggering control, keep it within screen bounds and flip it below when needed; preserve palette cleanup ownership, add positioning regression tests, and update API/format guidance and changelogs in `src/LibRichTextEditor-1.0/`, `tests/unit/rich_text_editor_spec.lua`, and `specs/031-rich-text-editor/`.
