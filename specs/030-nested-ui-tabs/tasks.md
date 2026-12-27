# Tasks: Categorized UI Sub-Tabs

**Input**: Design documents from `specs/030-nested-ui-tabs/`

**Prerequisites**: [plan.md](./plan.md), [spec.md](./spec.md), [research.md](./research.md), [data-model.md](./data-model.md), [quickstart.md](./quickstart.md)

**Tests**: Focused UI regression tests are required by the UI instructions and feature acceptance criteria.

**Organization**: Tasks are grouped by user story. Shared tab support is completed first; page stories are then implemented and validated in order.

## Phase 1: Setup

**Purpose**: Establish a regression boundary for nested tab mounting without changing existing navigation.

- [x] T001 Add nested TabGroup parent-mounting and existing-caller compatibility tests in `tests/integration/retail_navigation_spec.lua`.

## Phase 2: Foundational

**Purpose**: Provide reusable localized nested-tab support before page-specific work.

- [x] T002 Update `Dibs.AceGUI.AddTabs` in `src/ui/AceGUI.lua` to accept an optional parent, preserve the window-parent default, select by stable values, and attach per-tab localized help without replacing widget callbacks.
- [x] T003 [P] Add English and French labels and concise help descriptions for all five page-category sets in `src/locales/enUS.lua` and `src/locales/frFR.lua`.

**Checkpoint**: Shared tab support passes its focused compatibility tests and all category strings are available before route changes.

## Phase 3: User Story 1 - Navigate the player raid roster by task (Priority: P1)

**Goal**: Split the Player Raid Roster into Enrollment, My Characters, and Guild Roster categories.

**Independent Test**: Switch among all three categories, return to an unfinished enrollment, and verify state retention and zero submission from navigation.

### Tests for User Story 1

- [x] T004 [US1] Add Player Raid Roster category, empty/unavailable-state, draft-retention, and no-write-on-navigation regressions in `tests/integration/seasonal_roster_completion_ui_spec.lua`.

### Implementation for User Story 1

- [x] T005 [US1] Render only the selected Player Raid Roster category, retain season/status context and frame-local form values, and keep the tab row outside the category scroll body in `src/ui/PlayerUI.lua`.
- [x] T006 [US1] Run the focused Player Raid Roster and shared navigation suites from `specs/030-nested-ui-tabs/quickstart.md`.

**Checkpoint**: The player roster category flow is independently testable without changes to the Player main navigation or enrollment services.

## Phase 4: User Story 2 - Navigate Officer seasonal management by task (Priority: P1)

**Goal**: Split Officer Seasonal Roster into Season Operations, Configuration, Roster, Identity Review, and Revision History.

**Independent Test**: Navigate each category while preserving selected season and unsaved form state; verify lifecycle and guarded review actions remain unchanged.

### Tests for User Story 2

- [x] T007 [US2] Add Officer Seasonal Roster category, selected-season, draft-retention, permission-gate, and no-write-on-navigation regressions in `tests/integration/seasonal_roster_completion_ui_spec.lua`.

### Implementation for User Story 2

- [x] T008 [US2] Render only the selected Officer Seasonal Roster category, keep selected-season/lifecycle context visible, and preserve existing service guards in `src/ui/OfficerUI.lua`.
- [x] T009 [US2] Run the focused seasonal roster UI and shared navigation suites from `specs/030-nested-ui-tabs/quickstart.md`.

**Checkpoint**: Officer seasonal sub-tabs do not alter activation, publication, lifecycle, roster correction, or authorization behavior.

## Phase 5: User Story 3 - Browse My Dibs by information type (Priority: P1)

**Goal**: Separate My Dibs Summary, Pre-Dibs, and Characters.

**Independent Test**: Verify the balance and season summary, all Pre-Dibs groups, and character management remain available in their categories with drafts preserved.

### Tests for User Story 3

- [x] T010 [US3] Add My Dibs category visibility, request/probation-status, draft-retention, and no-write-on-navigation regressions in `tests/integration/b11_player_ui_spec.lua`.

### Implementation for User Story 3

- [x] T011 [US3] Render only the selected My Dibs category while preserving account context, request actions, and frame-local drafts in `src/ui/PlayerUI.lua`.
- [x] T012 [US3] Run the focused Player UI and shared navigation suites from `specs/030-nested-ui-tabs/quickstart.md`.

**Checkpoint**: My Dibs remains within its current main route and all existing player actions remain available.

## Phase 6: User Story 4 - Separate Officer eligibility workspaces (Priority: P2)

**Goal**: Split Officer Loot Eligibility into Loot Policy, Main/Alt Review, and Balance Review.

**Independent Test**: Verify each category's existing access gate, review reason, preview, confirmation, and correction behavior.

### Tests for User Story 4

- [x] T013 [US4] Add eligibility category isolation, draft/reason retention, access-gate, and guarded balance-review regressions in `tests/integration/b11_request_eligibility_ui_spec.lua`.

### Implementation for User Story 4

- [x] T014 [US4] Render the three Officer Loot Eligibility categories independently while retaining all existing authorization and correction safeguards in `src/ui/OfficerUI.lua`.
- [x] T015 [US4] Run the focused eligibility and shared navigation suites from `specs/030-nested-ui-tabs/quickstart.md`.

**Checkpoint**: Eligibility category changes remain presentation-only and cannot apply policy or balance changes.

## Phase 7: User Story 5 - Separate announcement configuration categories (Priority: P2)

**Goal**: Split Officer Announcements into Templates, Delivery Channels, and Preview.

**Independent Test**: Verify category changes preserve current values and cause no send or setting update beyond existing control behavior.

### Tests for User Story 5

- [x] T016 [US5] Add announcement category, template/channel retention, preview, and no-send-on-navigation regressions in `tests/integration/predibs_announcements_spec.lua`.

### Implementation for User Story 5

- [x] T017 [US5] Render the Officer Announcements categories independently and preserve existing explicit test-send/reset actions in `src/ui/OfficerUI.lua`.
- [x] T018 [US5] Run the focused announcements and shared navigation suites from `specs/030-nested-ui-tabs/quickstart.md`.

**Checkpoint**: Announcement categories preserve explicit send actions, error feedback, and setting ownership.

## Phase 8: Polish and Cross-Cutting Validation

**Purpose**: Update user guidance and verify the combined feature.

- [x] T019 Update the affected English and French Player and GM/Officer guides in `docs/player/PLAYER_GUIDE_EN.md`, `docs/player/MODE_EMPLOI_JOUEUR.md`, `docs/officer/GM_OFFICER_GUIDE_EN.md`, and `docs/officer/MODE_EMPLOI_GM_OFFICER.md`; review related screenshot references.
- [x] T020 Add a Retail sub-tab layout scenario and pending screenshot status to `docs/audits/0.8.12-TESTS-RETAIL-FR.md`, and add a dated unreleased-version change note to `CHANGELOG.md`.
- [x] T021 Run all five focused UI suites plus `tests/integration/retail_navigation_spec.lua` using `specs/030-nested-ui-tabs/quickstart.md`, then run `git diff --check`. **2026-12-04:** Fengari 159 passed, 0 failed across nine related suites; `git diff --check` passed.
- [ ] T022 In WoW Retail, validate all five pages in English and French at narrow and wide supported window sizes, capture the screenshots referenced by the affected guides, and record results in `docs/audits/0.8.12-TESTS-RETAIL-FR.md`; keep this task open until performed in-client.

## Phase 9: User Story 6 - Classify Officer navigation

**Purpose**: Put seasonal Officer routes in the appropriate category and localize section headings without changing route behavior.

- [x] T025 [US6] Add regressions for seasonal/setup route grouping, English/French Officer section headings, stable route values, and legacy fallbacks in `tests/integration/retail_navigation_spec.lua`.
- [x] T026 [US6] Move the seasonal workspace and Season calendar to Guild Rules, keep Guided Setup, Guild Setup Checks, and Guild Ledgers under Guild Setup, and localize all Officer section headings in `src/ui/OfficerUI.lua`, `src/locales/enUS.lua`, and `src/locales/frFR.lua`.
- [x] T027 [US6] Update Officer guides, the Retail checklist, changelog, quickstart, and checkpoint; run the focused navigation/UI suites and `git diff --check`, leaving Retail verification pending in `docs/audits/0.8.12-TESTS-RETAIL-FR.md`.

## Dependencies & Execution Order

### Phase Dependencies

- **Setup (Phase 1)**: T001 defines the adapter compatibility boundary.
- **Foundational (Phase 2)**: T002 depends on T001; T003 is independent of T001 and may run in parallel.
- **User Stories (Phases 3-7)**: Depend on T002 and T003. Each story's UI regression task precedes its implementation task, which precedes its focused test run.
- **Polish (Phase 8)**: T019 and T020 follow page implementations; T021 depends on T001-T020; T022 is manual Retail validation and remains pending until performed.
- **Officer navigation (Phase 9)**: T025 follows T024 and must fail before T026; T026 follows T025; T027 follows T026. Retail acceptance remains pending until an in-client check is performed.

### User Story Dependencies

- **US1**: Depends on shared tab support. US1 and US3 both edit `src/ui/PlayerUI.lua`, so their implementation tasks must not run concurrently; US3 follows US1.
- **US2**: Depends on shared tab support. US2, US4, and US5 edit `src/ui/OfficerUI.lua`, so their implementation tasks must run serially in the listed order.
- **US3**: Depends on US1's PlayerUI implementation because both stories share `src/ui/PlayerUI.lua`; otherwise independent of Officer stories.
- **US4 and US5**: Depend on the shared tab support and are serialized after US2 because all three edit `src/ui/OfficerUI.lua`.
- **US6**: Depends on the validated navigation consolidation in T024. Serialize T025/T026 with other `src/ui/OfficerUI.lua` work; T026 changes only section placement/labels, not route or permission behavior.

### Parallel Opportunities

- T003 may run in parallel with T001 because they modify different files.
- After shared support is ready, Player UI and Officer UI test design can proceed independently, but source edits to the same controller file must remain serial.
- Documentation edits in T019 and Retail/changelog documentation in T020 may run in parallel after the UI behavior is stable.

## Implementation Strategy

1. Establish and implement shared nested-tab support without breaking existing top-level TabGroup callers.
2. Deliver US1 as the MVP and validate its state preservation and empty/unavailable states.
3. Implement the remaining four stories in the listed order, serializing edits to shared controller files.
4. Update English/French guides and record a manual Retail acceptance scenario.
5. Run the focused consolidated Fengari slice and diff checks; report the in-client check separately if it remains pending.
6. Apply the approved Officer navigation classification, first proving the grouping/localization regressions fail, then run the targeted suites and leave the new Retail scenario pending.

## Notes

- [x] T023 Consolidate redundant Officer Seasons/Rank Rules navigation under the
  existing seasonal workspace, retain historical links/old routes and disabled
  fallbacks, replace same-season duplicate identity forms with contextual links,
  preserve review actions and remove repeated disclosure headings.
- [x] T024 Validate T023 with navigation, real identity action, disabled/history,
  form-state and no-write regressions; update guides/checkpoint/changelog and
  record pending post-change Retail checks. **2026-12-06:** Fengari passed
  215/215 across 11 files; six calendar write scenarios remain blocked by
  `ROSTER_FRESHNESS_UNAVAILABLE` and are not counted as passes. Retail layout
  validation remains open; `git diff --check` passed.

- Every task uses the required checkbox, sequential ID, optional parallel/story labels, and exact repository paths.
- No domain modules, SavedVariables, sync protocol, permissions, or accounting behavior are in scope.
- T022 and audit N26 require a Retail client and screenshots; Fengari does not satisfy them.
