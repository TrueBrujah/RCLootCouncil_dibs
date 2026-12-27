# Implementation Plan: Categorized UI Sub-Tabs

**Branch**: `[030-nested-ui-tabs]` | **Date**: 2026-12-01 | **Spec**: [spec.md](./spec.md)

**Input**: Feature specification from `specs/030-nested-ui-tabs/spec.md`

## Summary

Add horizontal sub-tabs inside five existing Player and Officer routes so each view renders one task category at a time. Preserve the left-side navigation, shared Midnight shell, frame-local form state, and all current domain actions, permissions, validations, and lifecycle rules. Classify the Officer seasonal workspace and Season calendar under Guild Rules, keep initial guild setup routes under Guild Setup, and localize Officer navigation section headings. Extend the AceGUI adapter's tab helper to host a tab group inside an existing page while preserving existing top-level callers. Provide localized help, regression tests, updated guides, and pending Retail layout checks.

## Technical Context

**Duplicate removal (2026-12-04)**: Consolidate the visible Officer season menu
only when an accessible, enabled roster workspace contains saved seasons. Keep
the existing `seasons`/`ranks` routes for compatibility and expose their historical
tools from Revision History with a return button and consistent tree selection.
Use the existing same-season lifecycle lookup to replace duplicate Player and
Officer identity tabs with contextual links when that workspace is available.
Retain the legacy identity tabs for native seasons not represented by the roster
or when the module/route is unavailable. Preserve all pending fields; no routing
or presentation change may select a different season implicitly. Avoid duplicate
disclosure headers, and preserve the legacy suspension action in seasonal review.

**Officer navigation classification (2026-12-06)**: Put the visible seasonal
workspace and Season calendar routes under Guild Rules. Keep Guided Setup, Guild
Setup Checks, and Guild Ledgers under Guild Setup. Localize every Officer
navigation section heading in English and French; retain the route values,
permissions, route visibility, and empty/disabled/inaccessible fallbacks.

**Language/Version**: WoW Retail Lua, using the repository's Lua 5.1-compatible style.

**Primary Dependencies**: Existing Dibs AceGUI adapter and embedded AceGUI-3.0 `TabGroup`; no new dependency.

**Storage**: None. Selected sub-tabs and unsaved form values remain page-frame state; no SavedVariables or schema changes.

**Testing**: Focused integration suites under `tests/run.lua` with WoW/Ace3/RCLootCouncil doubles, plus a manual Retail narrow/wide layout check.

**Target Platform**: World of Warcraft Retail addon UI, in standalone and optional RCLootCouncil environments.

**Project Type**: Lua addon.

**Performance Goals**: Render only the selected category's content. Keep page-level tabs visible while a category's longer body scrolls; do not add duplicate route roots or unbounded tables.

**Constraints**: Preserve the existing main TreeGroup navigation, stable route values, localization fallback, authority/feature gates, explicit writes and confirmations. Navigation group labels may change, but they must not alter route identifiers or access behavior. Do not change the ordered Guided Setup or season draft stepper. Keep category selection presentation-only.

**Scale/Scope**: Five existing routes: Player Raid Roster, Player My Dibs, Officer Seasonal Roster, Officer Loot Eligibility, and Officer Announcements. Also update focused English/French labels, help, guides, tests, and the Retail checklist.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **Principles I, V, and XI — WoW/API, visibility, authority**: PASS. No protected action is introduced; existing player/Officer visibility and point-of-acceptance authorization remain unchanged.
- **Principles XIII and XVII — persistence and isolation**: PASS. The feature adds no persisted data and does not change guild or character scope.
- **Principle XVI — embedded framework integration**: PASS. Reuse the already loaded AceGUI TabGroup through the Dibs adapter; do not add or modify a third-party library.
- **Principles XVIII and XXI — diagnostics and interface quality**: PASS. Localize tab labels and concise tab help; preserve explicit states, readable layout, and narrow/wide validation.
- **Principle XIX — change notes/versioning**: PASS. Add a dated note under the current unreleased version. Do not publish, deploy, or bump the release version as part of this implementation.
- **Principle XXII — documentation**: PASS. Update affected French and English Player/GM-Officer guides and record screenshots as pending until captured in Retail.
- **Principle XXIII — bounded work/testing**: PASS. Keep changes to the five approved routes, shared tab adapter, their tests, and directly affected documentation. Preserve the already-dirty worktree.

No constitution violations or data/domain changes are required.

## Research Summary

See [research.md](./research.md). Repository evidence confirms an embedded AceGUI TabGroup with value-based selection, multi-row tab layout at narrower widths, and an existing adapter helper whose current parent is the window. Player and Officer route selection already uses a left-side TreeGroup. The nested tab selection therefore belongs in page-local frame state; each sub-view must be mounted as a bounded body under a tab group at the page root.

## Design and Contracts

See [data-model.md](./data-model.md) for view-local state and invariants, and [quickstart.md](./quickstart.md) for automated and Retail validation. The feature adds no external or public domain interface, so no `contracts/` artifacts are required.

### User-facing categories

- **Player Raid Roster**: Enrollment; My Characters; Guild Roster.
- **Player My Dibs**: Summary; Pre-Dibs; Characters.
- **Officer Seasonal Roster**: Season Operations; Configuration; Roster; Identity Review; Revision History.
- **Officer Loot Eligibility**: Loot Policy; Main/Alt Review; Balance Review.
- **Officer Announcements**: Templates; Delivery Channels; Preview.

Selected-season and essential status context stays visible above or alongside the categories. The selected category's body owns its bounded scrolling region. Existing controls remain in the category matching their task, and category navigation itself cannot submit anything.

### Officer navigation sections

- Keep Guided Setup, Guild Setup Checks, and Guild Ledgers in Guild Setup.
- Put the seasonal workspace route and Season calendar in Guild Rules; preserve legacy Seasons/Rank Rules fallback visibility there.
- Localize all Officer section headings in English and French while deriving TreeGroup selection paths from the existing stable section identifiers.
- Preserve route values, visibility checks, permissions, and historical return paths.

## Project Structure

### Documentation (this feature)

```text
specs/030-nested-ui-tabs/
├── spec.md
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── checklists/requirements.md
└── tasks.md
```

### Source Code

```text
src/
├── ui/AceGUI.lua
├── ui/PlayerUI.lua
├── ui/OfficerUI.lua
└── locales/
    ├── enUS.lua
    └── frFR.lua

tests/integration/
├── retail_navigation_spec.lua
├── b11_player_ui_spec.lua
├── seasonal_roster_completion_ui_spec.lua
├── b11_request_eligibility_ui_spec.lua
└── predibs_announcements_spec.lua

docs/
├── player/
├── officer/
└── audits/0.8.12-TESTS-RETAIL-FR.md
```

**Structure Decision**: Use the existing addon UI adapter, route controllers, locale tables, integration suites, and guide/audit locations. Do not add a separate UI subsystem or alter domain modules.

## Complexity Tracking

No constitution violations requiring justification.
