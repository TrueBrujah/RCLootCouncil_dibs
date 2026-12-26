---

description: "Implementation tasks for the turnkey Guided Setup workflow"
---

# Tasks: Turnkey Guided Setup

**Input**: Design documents from `/specs/021-turnkey-guided-setup/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/, quickstart.md

**Tests**: Focused contract and integration tests are required because the feature changes authorization-sensitive setup orchestration and Officer UI behavior.

**Organization**: Tasks are grouped by user story so each user journey remains independently testable.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel because it affects different files and has no incomplete dependency
- **[Story]**: User story from `spec.md`
- Every task names its affected path

## Phase 1: Setup (Shared Infrastructure)

**Purpose**: Establish localization and test surfaces without adding new dependencies.

- [X] T001 Add English and French turnkey setup locale keys for stages, profiles, guidance, severity, effects, and correction actions in `src/locales/enUS.lua` and `src/locales/frFR.lua`
- [X] T002 [P] Create the Guided Setup contract test scaffold in `tests/contract/turnkey_guided_setup_contract_spec.lua`

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: Define shared profile, preview, stage, and verification projections used by every story.

**⚠️ CRITICAL**: No story UI can be implemented until these projections exist.

- [X] T003 Add static profile definitions and defensive-copy access through `Dibs.Wizard.GetProfiles` in `src/modules/Wizard.lua`
- [X] T004 Add per-character three-stage and selected-profile state accessors in `src/modules/Wizard.lua`
- [X] T005 Add deterministic profile preview projection with preservation, authority, and deferred-action details in `src/modules/Wizard.lua`
- [X] T006 Add grouped verification projection that maps existing checks to blocking, warning, ready, or optional results with correction routes in `src/modules/Wizard.lua`

**Checkpoint**: Profiles and fresh authoritative verification are available without changing guild state.

---

## Phase 3: User Story 1 - Complete a Turnkey Setup (Priority: P1) 🎯 MVP

**Goal**: An authorized administrator can choose, review, apply, and verify a recommended setup through three primary stages.

**Independent Test**: A fresh guild-leader fixture selects Progression, previews and applies it twice, sees no duplicate revisions, and reaches Verify without navigating fourteen pages.

### Tests for User Story 1

- [X] T007 [US1] Add failing contract tests for profile enumeration, preview shape, unknown/custom profiles, partial failures, and idempotent apply behavior in `tests/contract/turnkey_guided_setup_contract_spec.lua`
- [X] T008 [US1] Add failing three-stage first-install and repeated-apply integration tests in `tests/integration/guided_setup_wizard_spec.lua`

### Implementation for User Story 1

- [X] T009 [US1] Implement explicit idempotent `Dibs.Wizard.ApplyProfile` orchestration over existing installation and loot-rule preset services in `src/modules/Wizard.lua`
- [X] T010 [US1] Replace fourteen primary step buttons with Choose, Configure, and Verify stage rendering in `src/ui/OfficerUI.lua`
- [X] T011 [US1] Add profile selection, reviewed change summary, explicit apply confirmation, and per-action result rendering in `src/ui/OfficerUI.lua`

**Checkpoint**: The recommended first-time flow is functional and independently testable.

---

## Phase 4: User Story 2 - Understand Every Setup Decision (Priority: P1)

**Goal**: Users understand purpose, effects, preserved data, authority, and expected outcome without external documentation.

**Independent Test**: A tester can identify what each profile changes and preserves from the Choose and Configure stages alone.

### Tests for User Story 2

- [X] T012 [US2] Add failing documentation-content and English-fallback assertions to `tests/contract/turnkey_guided_setup_contract_spec.lua`

### Implementation for User Story 2

- [X] T013 [US2] Render concise stage guidance plus structured profile benefits, changes, preserved data, and deferred work in `src/ui/OfficerUI.lua`
- [X] T014 [US2] Wire all new setup text through localized English and French strings in `src/ui/OfficerUI.lua`, `src/locales/enUS.lua`, and `src/locales/frFR.lua`

**Checkpoint**: The workflow is self-documenting without obscuring its primary actions.

---

## Phase 5: User Story 3 - Find and Correct Missing Work (Priority: P1)

**Goal**: True blockers are red, explained, prioritized, and linked directly to correction; warnings remain non-red.

**Independent Test**: A missing required rank rule appears as a red Blocking result with an Open Rank Rules action while absent RCLootCouncil and inactive raid context remain warning/optional.

### Tests for User Story 3

- [X] T015 [US3] Add failing severity, primary-blocker precedence, warning classification, and correction-route contract tests in `tests/contract/turnkey_guided_setup_contract_spec.lua`
- [X] T016 [US3] Add failing Officer UI tests for red blocker badges, non-red warnings, correction navigation, and preserved setup progress in `tests/integration/guided_setup_wizard_spec.lua`

### Implementation for User Story 3

- [X] T017 [US3] Render verification results with Midnight semantic badges, explicit severity text, cause, impact, next action, and direct correction buttons in `src/ui/OfficerUI.lua`
- [X] T018 [US3] Implement primary unresolved-issue navigation and return-state preservation in `src/ui/OfficerUI.lua` and `src/modules/Wizard.lua`

**Checkpoint**: Every true blocker is visible and actionable without misclassifying optional context.

---

## Phase 6: User Story 4 - Retain Advanced Control (Priority: P2)

**Goal**: Experienced administrators retain access to authoritative advanced configuration without automatic overwrite.

**Independent Test**: Custom mode performs no mutation, opens advanced pages, and reflects subsequent authoritative changes on return.

### Tests for User Story 4

- [X] T019 [US4] Add failing custom-mode no-mutation and advanced-route refresh tests in `tests/integration/guided_setup_wizard_spec.lua`

### Implementation for User Story 4

- [X] T020 [US4] Add custom-profile advanced configuration actions and fresh-state return behavior in `src/ui/OfficerUI.lua`

**Checkpoint**: Simplification coexists with existing specialized pages.

---

## Phase 7: Polish & Cross-Cutting Concerns

**Purpose**: Validate compatibility, documentation, performance, and release notes.

- [X] T021 Update the Unreleased changelog and officer setup guides in `CHANGELOG.md`, `docs/officer/GM_OFFICER_GUIDE_EN.md`, and `docs/officer/MODE_EMPLOI_GM_OFFICER.md`
- [X] T022 Run the focused suites from `specs/021-turnkey-guided-setup/quickstart.md` and fix regressions in affected source/test files
- [X] T023 Run existing Officer navigation, readiness, policy, and UI cleanup suites covering `src/modules/Wizard.lua` and `src/ui/OfficerUI.lua`
- [X] T024 Run `git diff --check` and verify serialized identifiers, ledger transactions, and unrelated worktree changes remain untouched

---

## Dependencies & Execution Order

### Phase Dependencies

- **Phase 1** has no dependency.
- **Phase 2** depends on Phase 1 locale/test scaffolding and blocks all stories.
- **US1** depends on Phase 2 and provides the MVP workflow.
- **US2** depends on the US1 stage UI.
- **US3** depends on the foundational verification projection and US1 Verify stage.
- **US4** depends on US1 navigation but not on US2 copy completion.
- **Polish** depends on all selected stories.

### User Story Dependencies

- **US1**: Foundational only.
- **US2**: US1 UI structure.
- **US3**: Foundational verification plus US1 Verify stage.
- **US4**: US1 stage navigation.

### Parallel Opportunities

- T002 can run in parallel with T001.
- Contract-test additions and integration-test additions for the same story can be prepared in parallel when they touch separate files.
- US2 localization review can run in parallel with US3 verification rendering after the shared stage UI is stable.
- Documentation updates can be prepared independently after behavior is final.

---

## Parallel Example: User Story 3

```text
Task: "Add severity and route contract tests in tests/contract/turnkey_guided_setup_contract_spec.lua"
Task: "Add semantic UI and correction-navigation tests in tests/integration/guided_setup_wizard_spec.lua"
```

---

## Implementation Strategy

### MVP First

1. Complete locale/test scaffolding.
2. Build profiles, previews, stage state, and grouped verification.
3. Add failing US1 tests.
4. Implement idempotent apply orchestration.
5. Replace fourteen primary steps with the three-stage UI.
6. Validate first-time and existing-guild behavior.

### Incremental Delivery

1. **MVP**: Choose → Configure → Verify works safely.
2. **Documentation**: Effects and preserved state are understandable in context.
3. **Correction UX**: True blockers are red and directly actionable.
4. **Advanced mode**: Existing specialized controls remain reachable.
5. **Polish**: Guides, compatibility suites, and Retail checklist.

## Approved progressive setup — 2026-11-15

- [x] T025 Add read-only navigation prerequisites in `Wizard.GetNavigationAccess`, preserving migration/history and optional integrations; test fresh, partial, ready and legacy states.
- [x] T026 Apply the route set to Officer menus, default/stale/direct routes and refresh after setup changes; only Guided Setup on a fresh installation.
- [x] T027 Show safe setup waiting in PlayerUI without exposing administrative reports or mutations; preserve applicable personal history on upgrade.
- [x] T028 Run focused multi-runtime regressions and independent QA for visibility, permissions, existing installations and configuration reachability. **262/262 on 16 suites under Fengari, Lua 5.4.6 and native 5.1.5; independent main-slice QA 30/30 under each.**
- [x] T029 Update guides/checkpoint and add Retail tests; keep real-client layout/navigation validation explicitly open until reported. **N01–N06 added; N01 later partially observed through user screenshots, remaining live checks open.**
- [x] T030 Preserve contextual help in the current configuration viewport after rebuild/resize and route allocation guidance to Seasonal Roster without global readiness/Wizard scans. **Focused 15/15, independent QA 15/15 and combined 262/262 on all three runtimes.**

## Approved inline season preparation — 2026-11-15

- [x] T031 Extend profile preview/apply with optional validated season-draft orchestration through existing SeasonalRoster service; preserve disabled/existing/custom states, foundation gates and retry safety. **18 new service cases, all three runtimes.**
- [x] T032 Add the optional inline form to Configure using shared date/time and raid-night controls, accurate foundation copy and retained validation errors; no guild rules inferred. **10 new UI cases, all three runtimes.**
- [x] T033 Run focused behavior/regression tests on Fengari, Lua 5.4.6 and native Lua 5.1.5, compile and obtain independent QA; update guides/checkpoint and Retail tests without closing live gates. **290/290 on 18 suites and independent QA 80/80 per runtime (28 new, 8 additional QA, 44 regressions); compilation 111/111; doc and load-file preflight PASS. Retail N07 NON TESTÉ.**

## Approved resumable guided completion — 2026-11-15

- [x] T034 Add ordered next-action projection, truthful successful action results and bounded guild-isolated local resume data with regression tests. **Existing implementation verified on 2026-11-16: ordered/guild-isolated service and reload/error tests pass in the 186-case slice on Fengari and native Lua 5.4.6.**
- [x] T035 Render one next action by default, explicit technical details, return-to-setup correction flow, saved form values and in-addon colored feedback; retain all service gates. **Verified with actual window/reload/correction tests; season redesign preserves these paths and fixes adoption success feedback.**
- [x] T036 Refresh already-open PlayerUI after prerequisite changes and silence redundant guided preset notices without affecting direct options callers; add targeted behavior tests. **Visible/throttled access refresh and silent/direct-call regressions pass in the same slice.**
- [ ] T037 Run multi-runtime regression and independent QA, update guides/checkpoint and record new Retail observations and remaining checks. **Partial on 2026-11-16: 186/186 on 15 suites under Fengari and native Lua 5.4.6; docs aligned. Native Lua 5.1.5 not re-executed (retained tooling absent), no new independent QA or Retail observation; N08–N12 remain NON TESTÉS.**

## Approved season presentation redesign — 2026-11-16

- [x] T038 Use the common essential-first season form in Configure, summarized
  optional sections with retained input/error disclosure, compact profile details
  and localized result labels. **Five new UI regressions across inline preparation
  and season management; integrated 186/186 slice on Fengari and Lua 5.4.6.**
  Retail layout and actual combat/protection checks remain open under T037/T053.
  No new persisted business flags, Markdown library or timezone conversion.

## Approved standalone setup window — 2026-12-23

Decisions approved by the maintainer: the standalone window completely replaces the
embedded Officer wizard tab; correction links close the wizard and open the Officer
window on the authoritative page; a genuinely fresh guild installation auto-opens the
window once per guild. Requirements FR-038 to FR-042 in spec.md.

- [x] T054 Extract the wizard rendering surface (steps, draft persistence, season
  preparation, correction flow) into `src/ui/SetupWizardUI.lua` as a singleton
  standalone window; register it in the manifest and test loader after OfficerUI.
- [x] T055 Replace the embedded wizard route with a launcher that opens or focuses
  the standalone window, keeping FR-025 navigation gating resolution unchanged;
  dashboard next-action, SetupAssistant and correction-return entry points funnel
  through the same launcher without duplication.
- [x] T056 Implement FR-040 correction handoff: persist draft and correction
  context, close the wizard, carry seasonal rank targeting onto the Officer frame,
  open the authoritative page; stage-only navigation stays inside the wizard.
- [x] T057 Implement FR-041 once-per-guild auto-open on fresh installations through
  the guild-isolated character-local progress scope, without completion semantics;
  preserve FR-042 gates including the combat deferral shared with the Officer window.
- [x] T058 Migrate the guided-setup UI regression suites to the standalone surface
  and add `guided_setup_standalone_window_spec.lua` coverage for FR-038 to FR-041.
