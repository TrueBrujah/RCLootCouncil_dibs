---
description: "Implementation tasks for the unified seasonal raid lifecycle"
---

# Tasks: Roster saisonnier et inscriptions aux raids

**Inputs**: `spec.md`, `plan.md`, `research.md`, `data-model.md`, `contracts/`, `quickstart.md`.

**Scope**: Implementation is authorized. Check a task only after its behavior and focused validation are complete; pre-existing dirty files alone are not evidence of completion. Preserve all unrelated local changes.

## Phase 1: Setup

**Purpose**: Establish test fixtures and localized UI contract.

- [x] T001 Add reusable canonical season, enrollment, rank and ledger fixtures to `tests/helpers/seasonal_roster_fixtures.lua`.
- [x] T002 [P] Add English and French labels for draft/review/ready/active lifecycle, requested path versus awarded status, and activation blockers to `src/locales/enUS.lua` and `src/locales/frFR.lua`.
- [x] T003 Document the current load order and owners of season, roster, identity, rank allocation, ledger and sync records in `specs/029-seasonal-raid-roster/research.md`.

## Phase 2: Foundational

**Purpose**: Define one stable season identity, migration compatibility, mutation boundary and activation model before story implementation.

- [x] T004 Add additive schema versioning and legacy season-ID aliases without removing existing SavedVariables in `src/Core.lua` and `tests/integration/seasonal_roster_migration_spec.lua`.
- [x] T005 Add shared season transition validation, expected-revision checks, stable operation IDs and audit helpers in `src/modules/SeasonalRoster.lua` and `tests/unit/seasonal_roster_lifecycle_spec.lua`.
- [x] T006 Add verified guild GM/Officer permission actions for season draft, approval, rule publication, allocation, reconciliation and activation in `src/modules/Permissions.lua` and `tests/unit/permissions_spec.lua`.
- [x] T007 Add module-disabled fail-closed behavior for local and received mutations in `src/modules/OperationalPolicy.lua`, `src/modules/FeatureRegistry.lua`, `src/modules/SeasonalRoster.lua`, and `tests/integration/seasonal_roster_feature_gate_spec.lua`.
- [x] T008 Specify and test activation-manifest dependency checks and the persistent visibility commit point in `src/modules/SeasonalRoster.lua`, `src/modules/Seasons.lua` and activation/SyncV2 suites. Commit and remote adoption stay hidden until config, approved roster, immutable identity snapshots, rank allocations and canonical ledger dependencies validate.
- [x] T009 Update the service and sync contracts with exact current schema, authority and conflict behavior in `specs/029-seasonal-raid-roster/contracts/roster-service.md` and `specs/029-seasonal-raid-roster/contracts/roster-sync.md`.

**Checkpoint**: Existing records are preserved; the season identity, authority checks, revision conflicts and manifest commit point have focused tests before UI or sync is changed.

## Phase 3: User Story 1 — Player enrollment (P1)

**Independent test**: In an open synthetic season, a player creates/edits/withdraws only their own registration; closed, stale, duplicate, disabled and other-owner writes fail without ledger mutation.

- [x] T010 [P] [US1] Add service tests for authenticated owner binding, off-guild characters, duplicate replay, closed window and no ledger side effects in `tests/unit/seasonal_roster_enrollment_spec.lua`.
- [x] T011 [P] [US1] Add PlayerUI signup tests for create/edit/withdraw and validation states in `tests/integration/seasonal_roster_signup_ui_spec.lua`.
- [x] T012 [US1] Implement revisioned own-enrollment create/edit/withdraw and immutable audit history in `src/modules/SeasonalRoster.lua`.
- [x] T013 [US1] Add PlayerUI enrollment form bound to the authenticated character and selected canonical season in `src/ui/PlayerUI.lua`.
- [x] T014 [US1] Ensure registration changes do not initialize or adjust Dibs and add regression assertions in `src/modules/SeasonalRoster.lua` and `tests/unit/seasonal_roster_enrollment_spec.lua`.

## Phase 4: User Story 2 — Read-only roster and statistics (P1)

**Independent test**: A normal member sees a paginated, privacy-safe roster; filters and totals agree and linked alts do not inflate the person count.

- [x] T015 [P] [US2] Test public-field allowlist, pagination, filters, off-guild entries, withdrawals and 1,000-row aggregate correctness in `tests/unit/seasonal_roster_projection_spec.lua`.
- [x] T016 [P] [US2] Test PlayerUI read-only access and matching list/statistics filters in `tests/integration/seasonal_roster_public_ui_spec.lua`.
- [x] T017 [US2] Implement bounded deterministic roster projection and cache invalidation keyed by season/revision/filter in `src/modules/SeasonalRoster.lua`.
- [x] T018 [US2] Implement composition statistics from the same eligible Main/person projection in `src/modules/SeasonalRoster.lua`.
- [x] T019 [US2] Add the read-only roster page, empty/stale states and bounded pagination in `src/ui/PlayerUI.lua`.

## Phase 5: User Story 3 — Prepare and manage a season (P1)

**Independent test**: A GM/Officer creates and edits a draft with dates, rules, statuses, Core criteria and rank allocations; no change occurs to the active ledger or previous season.

- [x] T020 [P] [US3] Test legal lifecycle transitions, date validation, revision conflicts, draft isolation and copy-settings-only behavior in `tests/unit/seasonal_roster_lifecycle_spec.lua`.
- [x] T021 [P] [US3] Test officer create/edit/review flows, actor audit and refusal for non-officer/stale roster in `tests/integration/seasonal_roster_officer_ui_spec.lua`.
  - [x] Verify the Officer draft raid-rule editor writes an audited, versioned revision.
  - [x] Cover non-officer denial, current-Officer review, stale enrollment revision and actor attribution in `tests/unit/seasonal_roster_enrollment_spec.lua`.
- [x] T022 [US3] Implement draft creation/editing, registration open/close and explicit completion/archive transitions in `src/modules/SeasonalRoster.lua`.
- [x] T023 [US3] Implement season-scoped versioned rules, participation definitions, promotion policy and rank-allocation configuration, including copying settings only from a prior season in `src/modules/SeasonalRoster.lua`.
  - [x] Persist bounded raid-rule text in immutable season revisions; expose the current text in the public season summary; copy it to a draft without copying participants, dates, identity, or ledger.
  - [x] Add versioned editable status/promotion policy and per-season rank allocation configuration; active-season allocation updates are audited and create a new revision without rewriting the committed activation baseline.
- [x] T024 [US3] Implement officer enrollment review, correction, withdrawal/removal and reasoned audit events in `src/modules/SeasonalRoster.lua`.
- [x] T025 [US3] Add the officer season editor, calendar/time controls, registration management and version history in `src/ui/OfficerUI.lua`.
  - [x] Add the season raid-rule editor to draft creation and the existing draft editor.
  - [x] Add a bounded, officer-only season revision history with actor, reason, action and lifecycle metadata.
  - [x] Test calendar date/time creation and Officer open/close registration controls without activating the season or mutating the active ledger in `tests/integration/seasonal_roster_officer_ui_spec.lua`.
  - [x] Add broader officer season lifecycle, status policy and per-season rank allocation controls, including authorized active-season rank publication for the separate drift workflow.
- [x] T026 [US3] Add tests for seven-day post-completion archive behavior and registration close not archiving in `tests/unit/seasonal_roster_lifecycle_spec.lua`.

## Phase 6: User Story 4 — Main/Alt declaration and person balance (P2)

**Independent test**: A reviewed Main/Alt relationship follows the same person identity; balance preview shows every legacy balance and retains the selected Main balance without summing or rewriting old transactions.

- [x] T027 [P] [US4] Add identity and 14-day Main-change probation regression cases in `tests/unit/character_eligibility_spec.lua`.
- [x] T028 [P] [US4] Add focused tests for selected-Main-balance retention, audited correction and stale-replay safety in `tests/unit/seasonal_roster_balance_spec.lua`.
- [x] T029 [US4] Integrate immutable seasonal Main snapshots and revisioned, audited relationship/Main-change wrappers with `CharacterEligibility` in `src/modules/SeasonalRoster.lua`.
- [x] T030 [US4] Implement explicit legacy person-balance preview/review using append-only correction events in `src/modules/Ledger.lua`.
  - Each Alt correction is a separate protected `ledger.adjust` transaction with a required reason and confirmation; refresh the preview before correcting another character. The Main balance is never changed by this workflow.
- [x] T031 [US4] Add player declaration and officer review UI for seasonal Main/Alt and legacy-balance review in `src/ui/PlayerUI.lua` and `src/ui/OfficerUI.lua`.

## Phase 7: User Story 5 — Optional module gating and preservation (P2)

**Independent test**: Disable the module, reject every local/remote write, preserve history; re-enable and read the same records with no reset.

- [x] T032 [P] [US5] Cover service, UI and incoming-sync denial while disabled in `tests/integration/seasonal_roster_feature_gate_spec.lua` (the feature has no dedicated slash command).
- [x] T033 [US5] Implement optional module registration/status and preserved bounded read-only history in `src/modules/OperationalPolicy.lua`, `src/modules/FeatureRegistry.lua`, `src/modules/SeasonalRoster.lua`, and `src/ui/OfficerUI.lua`.

## Phase 8: User Story 6 — Requested path, Core decision and season rules (P1)

**Independent test**: A signup requests the guild-configured progression path but remains a candidate until a manual audited promotion; edits to published rules/policy preserve prior versions and impose no universal raid weekday.

- [x] T034 [P] [US6] Test AotC-to-Raider mapping, requested-path separation, policy revision snapshots and manual-only promotion in `tests/unit/seasonal_roster_status_spec.lua`.
- [x] T035 [P] [US6] Test public rules visibility and officer-only editing/version history in `tests/integration/seasonal_roster_officer_ui_spec.lua` and `tests/integration/seasonal_roster_public_ui_spec.lua`.
  - [x] Verify published raid rules render in PlayerUI and Officer revision history is bounded and renders.
- [x] T036 [US6] Implement status catalog, rules publication, requested path and manual Core promotion records in `src/modules/SeasonalRoster.lua`.
- [x] T037 [US6] Render requested path separately from awarded status and show the exact published rule revision in `src/ui/PlayerUI.lua`.
- [x] T038 [US6] Add versioned rules/status editor and manual Core review controls with audit reasons in `src/ui/OfficerUI.lua`.
- [x] T039 [P] [US6] Add English/French explanations for Raider, Core Raider, Officer and other statuses in `src/locales/enUS.lua` and `src/locales/frFR.lua`.

## Phase 9: User Story 7 — Preview and activate (P1)

**Independent test**: Incomplete dependencies or identity/balance blockers prevent activation; valid activation atomically publishes one manifest and initializes only approved people for the new season.

- [x] T040 [P] [US7] Test activation blockers, previous-season preservation, precommit failure injection and idempotent retry in `tests/unit/season_activation_spec.lua`.
- [x] T041 [P] [US7] Test approved cohort filtering, Main/Alt deduplication and explicit no-rank handling in `tests/unit/seasonal_roster_activation_spec.lua`.
- [x] T042 [US7] Implement read-only allocation preview from approved participants and the current guild rank snapshot, with a versioned explicit no-rank policy, in `src/modules/SeasonalRoster.lua`.
- [x] T043 [US7] Implement activation manifest prepare/commit, operation replay protection and prior-season retention in `src/modules/SeasonalRoster.lua` and `src/modules/Seasons.lua`.
- [x] T044 [US7] Add officer preview, blockers, preview-bound reason/confirmation and activation state in `src/ui/OfficerUI.lua`.

## Phase 10: User Story 8 — Seasonal allocation reconciliation (P1)

**Independent test**: For an active season with 30 approved participants and 900 unrelated/inactive guild characters, preview contains only the approved cohort; apply appends audited events and replay does not duplicate them.

- [x] T045 [P] [US8] Test cohort-scoped preview, rank changes, stale preview refusal and idempotent append-only apply in `tests/unit/season_reconciliation_spec.lua` and `tests/integration/seasonal_roster_cohort_spec.lua`.
- [x] T046 [US8] Implement separate operations for legacy balance merge, new-season initialization and active-season allocation drift in `src/modules/SeasonalRoster.lua` and `src/modules/Ledger.lua`.
- [x] T047 [US8] Add officer reconciliation preview/apply UI with affected-person counts and reasons in `src/ui/OfficerUI.lua`.

## Phase 11: Cross-cutting sync, migration and release validation

- [x] T048 [P] Add bounded manifest/config/enrollment/identity sync tests for partial chunks, wrong guild, unauthorized/noncanonical sender, conflict, replay, dependency recovery, and module disabled in `tests/integration/seasonal_roster_sync_spec.lua`.
  - [x] Activation coverage uses real serialized bytes and the production OnAddonMessage path for manifest-first and manifest-last adoption, canonical ledger dependency transfer, missing-detail recovery, rank dependency mismatch, author verification, replay, quotas and module gates.
  - [x] Cover wrong-guild authority rejection, missing parent, idempotent replay, unauthorized member, and module-disabled receive.
  - [x] Add transport-level partial chunk/size quota and forged conflict cases.
- [x] T049 Implement canonical season dependency descriptors and manifest-gated activation over existing SyncV2 quotas in `src/modules/SyncV2.lua`.
- [x] T050 Add repeated additive migration tests preserving legacy IDs, aliases, revisions and ledger transactions in `tests/integration/seasonal_roster_migration_spec.lua`.
- [x] T051 Add performance fixtures and operation-count/timing checks for 20/60/500/1,000 roster records in `tests/performance/seasonal_roster_perf_spec.lua`.
  - Four passing scenarios check matching aggregates, bounded/deduplicated pagination, isolated cached results and one identity lookup per eligible row on a cold or invalidated projection, with no identity lookup on cached pagination. Timings are offline measurements; Retail CPU/heap evidence remains part of T053.
- [x] T052 Update player/Officer usage documentation and the dated unreleased changelog with actual behavior, preservation and validation limits. The existing 0.8.12 release notes remain historical; no version or release is changed in this work.
- [ ] T053 Complete the full release validation gate in `specs/029-seasonal-raid-roster/quickstart.md`.
  - [x] Run the focused service/UI/sync/performance suites under Fengari and native Lua 5.1.5; record exact selections and results in the quickstart.
  - [x] Compile all addon Lua sources with Lua 5.1.5 and record local validation limitations.
  - [ ] Run and record the two-client Retail matrix with the actual WoW build ID. No Retail clients are available in this workspace, so this release-only check remains open.

## Dependencies and order

- Setup → Foundation.
- US1 enrollment and US3 season management establish the base data; US2 read-only projections depend on US1.
- US4 Main/Alt uses the existing CharacterEligibility boundary and may proceed after foundation, but must be complete before balance-dependent activation.
- US5 module gating is a cross-cutting gate and must be verified before release.
- US6 season rules/path may proceed after US3 and US1.
- US7 activation depends on US1, US3, US4 and US6.
- US8 reconciliation depends on US7's season identity/allocation model and the Ledger boundary.
- Sync, migration, performance and Retail evidence gate release.

```text
Setup -> Foundation -> US1 -> US2
                    -> US3 -> US6
US1 + Foundation -> US4
Foundation -> US5
US1 + US3 + US4 + US6 -> US7 -> US8
all selected stories -> Sync/Migration/Performance/Retail release gate
```

## Parallel opportunities

- T001 and T002 touch separate fixture/locale files.
- T010/T011 can be written independently before US1 implementation.
- T015/T016, T020/T021, and T040/T041 can be authored in parallel on disjoint test files.
- Do not parallelize edits to shared `SeasonalRoster.lua`, `OfficerUI.lua`, `PlayerUI.lua`, `SyncV2.lua`, or SavedVariables migration without explicit ownership.

## Implementation strategy

Deliver an end-to-end MVP with draft season, signup, officer approval, read-only roster, versioned rules/statuses, preview, explicit activation and a single-season ledger identity. Keep Main/Alt balance merge and active-season drift as gated follow-up increments if the legacy data model cannot be safely migrated in the same release. Do not ship partial activation, guessed identity links, or silent previous-season balance carry-over.

## Phase 12: Convergence — activation safety gaps

- [x] T054 [US7] Implement and failure-inject a detached, idempotent batch for initial season allocations so no subset is persisted when any allocation fails; publish the staged ledger only after all rows and the activation manifest validate.
- [x] T055 [US7] Bind the activation manifest to the exact per-season rank-rule snapshot and reject activation/sync adoption when any client has a different or missing rank-rule dependency.
  - [x] Publish local rank-rule values as a validated, immutable `SEASON_ALLOCATION_PUBLISHED` revision; require this snapshot for preview and transfer it through SyncV2.
  - [x] Advertise a separate snapshot capability and refuse the revision when a peer lacks or misrepresents support.
  - [x] Add activation-manifest references and refuse activation on missing or mismatched roster, immutable identity, portable guild-rank snapshot, or allocation revision/hash dependencies. Local generation counters are not compared cross-client.

## Phase 13: Convergence — draft selection safety

- [x] T056 [P] Add local, received-catalog and legacy-selection regression cases proving a roster season in DRAFT never becomes the current active ledger season through catalog publication, archive fallback, `GetCurrent`, or `season.set`. **Validated 2026-11-15:** six safety cases plus the SyncV2 transfer edge pass; independent QA confirms the archive-pointer fix. See `tests/integration/season_draft_selection_safety_spec.lua`.
- [x] T057 Preserve draft/inactive state through catalog synchronization and refuse explicit or implicit selection of a draft; retain the atomic activation manifest as the only path that makes a roster draft Active. **Validated 2026-11-15:** real bounded SyncV2 `TRANSFER_BEGIN/CHUNK/END` applies an archive-only catalog with `currentSeasonId=nil`; the receiver clears the archived pointer and does not select the included inactive draft. Draft/catalog suites pass 17/17 under Fengari and Lua 5.1.5; independent QA confirms the path. Retail validation remains separate under T053.

## Approved season presentation redesign — 2026-11-16

- [x] T061 Share the organization of Guided Setup, season creation and draft
  editing in `src/ui/OfficerUI.lua`; compact required fields and summarize
  expandable optional sections without dropping inputs or changing contracts.
- [x] T062 Prioritize selected-season actions; make new-season creation, revision
  history and technical catalog explicitly accessible; localize concise labels and
  preserve publication/activation guards in `src/ui/OfficerUI.lua` and locales.
- [x] T063 Validate folding/reopening, hidden-field errors, retained drafts and
  navigation through focused UI regressions; update guides and Retail checks.
  **2026-11-16: five new UI cases; integrated 186/186 on 15 suites under Fengari
  and native Lua 5.4.6; diff-check PASS.** Native 5.1.5 not re-executed in this lot.
  Automated layout doubles do not close T053 or certify actual client rendering.

Dependencies: T061 and T062 share the Officer renderer and must be integrated
serially; T063 depends on both. No schema, rules library or DST engine is added.

## Approved unified registration categories — 2026-11-16

- [x] T064 Replace duplicate signup/difficulty controls with one required
  Normal/Heroic/Mythic selector in shared new/draft forms and Guided Setup;
  map selected IDs to both compatible fields and preserve historical descriptors.
  **2026-11-16: shared forms and player selection implemented; 153/153 across
  15 suites under Fengari and native Lua 5.4.6.**
- [x] T065 Retain published legacy catalogs and registrations; remove the
  competing draft catalog editor and require saving the displayed selection before
  publication. Cover direct creation, edits, empty choices and local reload;
  update FR/EN guides and Retail checks. Depends on T064.
  **2026-11-16: UI publication guard, legacy preservation, player submission and
  local resume regressions pass in the same 153/153 slice. Guides aligned; N13
  documented NON TESTÉ. This completes offline implementation, not T053/Retail.**

## Approved registration date boundaries — 2026-11-16

- [x] T066 Enforce FR-058 chronology on new/draft writes and publication, localize
  shared-form errors and validate Guided Setup before initialization. Preserve
  historical sync and operation receipts; test boundary dates, rejected-write
  atomicity, optional ends and UI/setup preflight. Record an unexecuted Retail check.
  **8/8 dedicated cases on Lua 5.4.6, Lua 5.1.5 and Fengari; source compilation
  112/112. Expanded 21-file selection: 239 passed, 2 failed on all three
  runtimes; the same two failures reproduce with chronology checks disabled
  in memory (nil eligibility revision; disabled-history route expects roster
  instead of wizard). N19 and T053 remain unexecuted/open.**

## Regression fixture repair — 2026-11-17

- [x] T067 Initialize the identity-generation fixture through
  `CharacterEligibility.GetRevision` before increasing it, and give the disabled
  Officer history test real saved history in `seasonal_roster_sync_spec.lua` and
  `seasonal_roster_feature_gate_spec.lua`. Assert that the empty disabled state
  still routes to Guided Setup and browsing preserves stored history. Initial
  reproduction: **22 passed / 2 failed**; repaired roster/navigation slice:
  **42/42**. Consolidated **383/383 on 36 suites under Lua 5.1.5 and Fengari**.
  Production roster/chronology rules unchanged; T053 and N19 remain open.

## Approved guided season editor — 2026-12-01

- [ ] T068 Replace the dense shared season form with four ordered stages for
  direct creation and existing draft edits:
  required basics; optional dates and raid nights; rules/additional settings;
  review and explicit draft save. Preserve entered values when moving backward
  or forward, route validation errors to the relevant stage, and keep service
  writes behind the final explicit save. Keep Guided Setup's existing outer
  stages, using the same field order without nesting another stepper. Add
  focused Officer UI regressions, update EN/FR guides, and record a pending
  Retail screenshot/layout check.
  No lifecycle, authority, publication, registration, activation, schema, or
  synchronization semantics may change.
  **2026-12-02:** implementation and five targeted Fengari suites pass
  (77/77 in the worktree; 75/75 in an isolated candidate without unrelated
  changes); Retail S09 and screenshots remain untested, so this task stays open.

## Automated completion checkpoint — 2026-11-15

### Approved interface simplification — 2026-11-15

- [x] T058 Replace numeric schedule strings in create/edit forms with a shared day/time row editor, preserving the service schema and per-entry metadata; add behavioral UI tests. **Five schedule cases and combined UI/service regressions pass on three runtimes.**
- [x] T059 Use published guild category labels/descriptions in PlayerUI and neutral progression labels in both UIs; remove universal Thursday/Officer-Core assertions without changing approval semantics; test custom guild catalogs. **Eight player language/navigation cases pass on three runtimes.**
- [x] T060 Run focused multi-runtime suites and independent QA; document new Retail checks without closing T053. **262/262 combined tests on Fengari/Lua 5.4.6/native 5.1.5; independent new-slice QA 30/30 on each; source compilation 111/111. N01–N06 remain NON TESTÉ, T053 remains open.**

- Focused Lua/Fengari and native Lua 5.1.5 selection: **87 passed, 0 failed (13 files) in each runtime**, including activation failure injection/replay, compact-manifest round-trip under the unchanged wire quota, oversized-identity precommit refusal, reconciliation/stale preview/spent balance, 30- and 60-person cohorts plus 900 unrelated guild characters, real-byte SyncV2 convergence/recovery, UI, module gating and 20/60/500/1,000 projection budgets. Exact commands and timing evidence are in `quickstart.md`.
- Offline Lua 5.1.5 compilation: **108 addon source files passed**, using the project compilation script and an explicit compiler path. Retail two-client validation remains unchecked under T053.
- The native Lua 5.1.5 focused rerun also passed **85 tests across the same 13 files**, including owner-bound enrollment history and all activation, reconciliation, convergence, UI, gating, cohort and performance cases.
- An earlier all-tests native Lua 5.1 run had **1,589 passed and 266 failed (244 files)**, largely due pre-existing gaps in unrelated canonical-dispute fixtures/APIs and Lua harness compatibility. It is recorded in `quickstart.md` and is not represented as a passing full-suite run.

## User Story 9: Seasonal calendar and scoped delegation

**Independent test**: Multiple groups share an instance and overlap without
blocking; a delegate manages only authorized groups; recurrence exceptions and
concurrent revisions preserve history and never mutate the ledger.

- [x] T069 [US9] Implement and test bounded Gregorian month/weekly civil-date projections in `src/modules/RaidCalendar.lua` and `tests/unit/raid_calendar_spec.lua`. **2026-12-01: 12/12 Fengari; TOC integration is recorded in T075.**
- [ ] T070 [US9] Implement and test season-scoped groups, instances, punctual events, weekly series, exceptions and assignments in `src/modules/SeasonCalendar.lua` and `tests/unit/season_calendar_spec.lua`. The model exists, but local writes remain blocked until current guild authority can be verified.
  **2026-12-09:** No service implementation changed. A regression now verifies every calendar write type is refused without fresh authority and leaves calendar, roster, and ledger state unchanged. T070 remains open.
- [ ] T071 [US9] Add GM-only grant/revoke and actual-sender scope validation for local and received calendar operations in `src/modules/SeasonCalendar.lua`, `src/modules/Permissions.lua`, and `tests/unit/season_calendar_spec.lua`.
- [ ] T072 [US9] Implement this-occurrence, future-series and whole-series edits with explicit exception conflicts in `src/modules/SeasonCalendar.lua` and `tests/unit/season_calendar_spec.lua`. The edit logic exists, but local writes are blocked pending verifiable authority. Future splits with later exceptions are refused rather than silently reassigned.
  **2026-12-09:** Occurrence/future/whole-series writes remain unverified and guarded; the new refusal regression does not satisfy the edit acceptance criteria.
- [ ] T073 [US9] Add versioned persistence and non-destructive legacy/future-schema handling in `src/Core.lua`, `src/modules/SeasonCalendar.lua`, and `tests/integration/season_calendar_migration_spec.lua`.
- [ ] T074 [US9] Add capability-negotiated bounded synchronization, verified receiver authority, revision conflicts and replay tests in `src/modules/SyncV2.lua` and `tests/integration/season_calendar_sync_spec.lua`.
- [x] T075 [US9] Integrate the calendar modules into `src/RCLootCouncil_dibs.toc` and add loading coverage in `tests/integration/toc_load_spec.lua`. **2026-12-02:** TOC and local route tests passed under Fengari; this does not establish delegation, sync or Retail readiness.
- [ ] T076 [US9] Build localized month navigation, day details, group/instance and session editors in `src/ui/OfficerUI.lua`, `src/ui/PlayerUI.lua`, `src/locales/enUS.lua`, and `src/locales/frFR.lua`; add `tests/integration/season_calendar_ui_spec.lua`.
- [ ] T077 [US9] Update the Officer and Player guides, `docs/developer/saved-variables.md`, `docs/developer/sync-protocol.md`, `CHANGELOG.md`, and Retail scenarios in `specs/029-seasonal-raid-roster/quickstart.md`.
- [ ] T078 [US9] Run targeted recurrence, security, migration, sync, UI and existing seasonal regressions, plus `git diff --check`; record exact evidence in `specs/029-seasonal-raid-roster/quickstart.md`.
- [ ] T079 [US9] Complete the multiclient Retail calendar, delegation, sync and layout scenarios in `specs/029-seasonal-raid-roster/quickstart.md`; retain this task open until actually performed.
- [ ] T080 [US9] Implement direct current-GM attestation, pending delegated proposals and safe catch-up without third-party author impersonation in `src/modules/SyncV2.lua`, `src/modules/SeasonCalendar.lua`, and `tests/integration/season_calendar_sync_spec.lua`.
- [x] T081 [US9] Measure bounded 42-day projection work and memory, verify historical schedule display, and record results in `tests/performance/season_calendar_perf_spec.lua` and `specs/029-seasonal-raid-roster/quickstart.md`. **2026-12-06:** native Lua 5.4.6 performance suite passed 3/3 with 9,990 series; historical schedule display passed in the 12-file Fengari selection. Retail performance remains unverified.
- [ ] T082 [US9] Integrate the novice-friendly season preparation workflow without nesting a stepper inside Guided Setup in `src/ui/OfficerUI.lua` and `tests/integration/seasonal_roster_completion_ui_spec.lua`. **2026-12-02:** the existing season form and no-nested-stepper regressions pass; US9 dependencies T070–T074 and Retail S09 remain open.
- [ ] T083 [US9] Establish server-confirmed roster freshness before accepting grants, revocations and GM attestations; reject cache-only, unavailable, invalidated and ambiguous refreshes in `src/modules/Identity.lua`, `src/modules/SyncV2.lua`, and `tests/integration/season_calendar_sync_spec.lua`.
  **2026-12-06 investigation:** the Retail roster request can be ignored while
  throttled, and `GUILD_ROSTER_UPDATE` is not uniquely correlated with a request.
  See the calendar offline status in `quickstart.md`; do not enable writes based
  on a cached roster or an uncorrelated event.
  **2026-12-09:** Re-investigation found no documented request ID or freshness guarantee. A sync regression verifies an invalidated-roster operation stays pending and unapplied. No production code changed; T083 remains blocked until a verifiable current-request result exists.
- [x] T084 [US9] **2026-12-04: implemented and Fengari-tested (265 passed across calendar, navigation and Player UI suites); Retail scenario N24 remains NOT TESTED.** Project registration boundaries from the selected roster season into the calendar independently of local session availability; display actual lifecycle and time basis and navigate Player/Officer to the same season without writes. Preserve drafts and guards; add focused FR/EN, missing-data, navigation and boundary tests, guides and pending Retail checks.

## Retail feedback follow-up — 2026-12-04

### Approved follow-up — 2026-12-06

- [x] T090 Implement preview-bound pre-activation timing revisions and receiving
  validation in `src/modules/SeasonalRoster.lua`; add focused service regressions.
- [x] T091 Negotiate timing revision support in `src/modules/SyncV2.lua`, with
  unsupported-peer and tampered-record regression tests. Depends on T090.
- [x] T092 Restore date/time and per-night controls before activation, with reason,
  preview/confirmation and stale guards in `src/ui/OfficerUI.lua`; localize controls.
  Depends on T090.
- [x] T093 Clarify published rich-text revisions and expose policy publication
  before the editor in Player/Officer UI; verify unpublished edits stay local.
- [x] T094 Run focused timing, transport, UI and rich-text regressions, update the
  changelog and `quickstart.md`; leave Retail confirmation pending. Depends on T091–T093.
  **2026-12-06: 159/159 Fengari tests across 12 suites; Retail rendering and
  two-client checks remain NOT EXECUTED. No calendar-write gate is lifted.**

### Approved revision history, restore and shared drafts — 2026-12-06

- [x] T095 Add `GetSeasonRevisionDetail`, restore preview/commit (`RULES`,
  `TIMING`) reusing existing publish/timing paths in `src/modules/SeasonalRoster.lua`;
  add service regressions (FR-070, FR-071, SC-017, SC-018).
- [x] T096 Add the shared policy draft store, save/discard/publish operations and
  received-draft adoption in `src/modules/SeasonalRoster.lua` (FR-072, FR-073).
  Depends on T095.
- [x] T097 Add `SEASON_POLICY_DRAFT` OFFICER-channel transport with
  `seasonalPolicyDraft` capability and sender/local role validation in
  `src/modules/SyncV2.lua`; add transport regressions (SC-019). Depends on T096.
- [x] T098 Add revision detail/compare/restore and shared-draft controls to the
  Officer Revision History and rules pages in `src/ui/OfficerUI.lua`; localize.
  Depends on T095–T096.
- [x] T099 Update changelog, `quickstart.md` and SavedVariables documentation; run
  focused regressions and leave Retail two-client checks open. Depends on T095–T098.

### Approved Player rules refresh — 2026-12-06

- [x] T100 [US6] Refresh an open Player rules view after a verified
  `SEASON_POLICY_PUBLISHED` revision is adopted, show a localized update notice,
  preserve in-progress enrollment fields, and add sync/UI regression checks in
  `src/modules/SyncV2.lua`,
  `src/ui/PlayerUI.lua`, `src/locales/enUS.lua`,
  `src/locales/frFR.lua`, `tests/integration/seasonal_roster_sync_spec.lua`,
  `tests/integration/seasonal_roster_guild_language_spec.lua`, and
  `specs/029-seasonal-raid-roster/quickstart.md`. Draft saves must not trigger it.
  **2026-12-06: 95 passed, 0 failed across 4 focused Fengari suites; six
  calendar-write scenarios remain blocked; Retail two-client validation pending.**

- [x] T085 Fix registration marker clicks and explicit destination categories;
  route Guided Setup ranks to the selected/current/unique editable season and
  expand the existing rank controls. Preserve active accounting and fail-closed gates.
- [x] T086 Explain the Mythic Core Raider request and officer-only promotion with
  configured criteria; fill My Dibs Summary and seasonal Operations with existing
  status, dates and navigation. No new promotion criteria or grants.
- [x] T087 Replace pipe-delimited published catalog editing with named fields,
  preserving every ID, entry, draft and CAS revision. Save only explicitly.
- [x] T088 Add plain-text list/URL insertion and selectable preview to season
  rules/criteria editors; document that true inline bold/italic WYSIWYG remains
  unsupported. No third-party changes or persisted markup.
- [x] T089 Validate T085–T088 through focused UI/service suites, run required
  regressions, update guides/checkpoint and retain unexecuted Retail checks open.
  **2026-12-04:** Fengari **168 passed, 0 failed (9 suites)**; native Lua full
  **2405 passed, 0 failed (286 suites)**. Blocked calendar writes are not passes.
  The first targeted run exposed one unnecessary roster read in Operations,
  removed without weakening its regression. A later selector referenced a
  nonexistent suite and was corrected before recording the final result.
  True inline bold/italic WYSIWYG is not delivered by T088; see the explicit
  limitation in the approved Retail clarification. Post-fix Retail remains open.

Dependencies: T085–T088 share PlayerUI/OfficerUI and are integrated serially.
T089 depends on all four. These follow-ups do not close blocked calendar writes.

**Dependencies**: T069 and initial T070 are independent. T071–T074 depend on a
reviewed domain contract; T072 and T073 depend on T070. T074 depends on T071 and
T073. T080 and T083 are part of the T074 sync acceptance gate. T075 follows stable module APIs.
T076 and T082 depend on T070–T075; T077, T078 and T081 follow implementation;
T079 requires actual Retail clients. Only mark completed tasks after their
focused validation succeeds.

## Approved class-aware specialization choices — 2026-12-06

- [x] T101 [US1] Add focused enrollment regressions for Priest/Shaman role-to-
  specialization filtering, role-change cleanup, required compatible primary
  selection, and manual class choice when WoW cannot identify the character.
- [x] T102 [US1] Replace free-text specialization IDs with WoW-backed class and
  specialization selectors in `src/ui/PlayerUI.lua`; show only class-supported
  roles and role-compatible specs, persist the optional manual `classFileName`
  through the enrollment revision and sync validation, and localize the new
  guidance/errors.
- [x] T103 [US1] Update enrollment data/service contracts, Player guides,
  changelog and quickstart with the class-selection behavior and focused
  validation results. Retail UI verification remains a separate check.
- [x] T104 [US1] Show localized class and specialization names in the Officer
  enrollment roster, provide class/specification dropdowns for corrections,
  and cover the display and saved correction patch with an integration test.
- [x] T105 [US1] Display localized requested-path labels in the Officer roster,
  identify Mythic `CORE_PROGRESSION` as a Core Raider request, and keep it
  distinct from awarded status and guild rank in the UI and regression tests.

Dependencies: T101 precedes T102; T103 follows the passing implementation tests.
T104 depends on T102's shared WoW class/specialization data; T105 follows T104.

**Validated 2026-12-06:** 152 passed, 0 failed across 9 Fengari suites; see
`specs/029-seasonal-raid-roster/quickstart.md`. Retail verification remains open.

## Approved Heroic request-path availability — 2026-12-06

- [x] T106 [US1] Hide new `CORE_PROGRESSION` choices for Heroic in Player and
  Officer forms; reset an unsaved path to standard with a localized notice when
  changing to Heroic, and preserve existing Heroic requests as labeled legacy
  values. Update the requirement, focused UI regressions, quickstart and
  changelog.

**Validated 2026-12-06:** 54 passed, 0 failed across the two focused Fengari
UI suites and 159 passed, 0 failed across the established 10-suite seasonal
selection. Retail rendering remains open; see `quickstart.md`.

## Approved visual week calendar — 2026-12-23

- [x] T107 [US9] Extend the PlayerUI occurrence projection with structured
  `startMinutes`/`durationMinutes` and support bounded partial ranges (the
  ISO week, at most two civil month projections, deduplicated and filtered to
  the requested range) without changing the month-grid path (FR-075).
- [x] T108 [US9] Add `SeasonCalendarWeekView`: seven-column hourly grid,
  proportionally positioned session blocks, deterministic simultaneous-event
  width sharing, minimum block height, unknown-time rows listed below the
  grid, week navigation, statuses identical to the month view (FR-075).
- [x] T109 [US9] Wire the Week/Month toggle in the season calendar controller
  with coherent anchors, character-local persistence of the choice through
  local settings, and unchanged projection authority (FR-076).
- [x] T110 [US9] Wire click-to-create: an empty week slot opens the existing
  creation editor pre-filled with date and snapped time behind the existing
  write gate; clicking a block selects its day and opens the existing events
  flow. No new write path, no drag-and-drop (FR-077).
- [x] T111 [US9] Audit date-input consistency (FR-078): the wizard reuses the
  Officer season form with the visual month-picker, so form inputs were
  already homogeneous; enUS/frFR locales added for the week view.

## Calendrier-hub type Outlook — FR-079 à FR-081 (2026-12-23)

- [x] Révision de spec FR-079 (popup de configuration depuis la grille), FR-080
  (saison depuis le calendrier — cible subordonnée à D1/D3), FR-081 (événements
  de guilde — extension métier à spécifier séparément)
- [x] Passage d'identité display-only (eventId/seriesId/originalDate) dans la
  projection PlayerUI
- [x] Popup de configuration : détails de séance, édition ponctuelle directe avec
  preuve fraîche paginée, annulation confirmée avec révision fraîche, routage
  récurrent vers le parcours de portée, mode lecture seule sans actions
- [x] Locales enUS/frFR du popup
- [x] Tests FR-079 : édition directe, annulation confirmée, routage récurrent,
  lecture seule
- [x] Parité vue mois : lignes de séances cliquables → même popup (FR-079)
- [x] En-têtes de jours fixes hors viewport défilant (alignement type Reservio)
- [x] Analyse D3 documentée dans la spec (options A/B/C) — décision utilisateur
- [ ] Validation en client WoW réel du popup (non couvrable par les tests Lua)
- [ ] FR-080/FR-081 : en attente des décisions D1/D3 et d'une révision de spec
  dédiée pour le modèle d'événements de guilde

## Programme calendrier-hub — FR-082/FR-083/FR-084 + alignements (2026-12-24)

Décisions utilisateur consignées dans spec.md (vision affinée du test en jeu) :
RSVP lié à l'inscription saison, raisons obligatoires, présentation raid simple,
absorption complète de la page Seasons. Push autorisé; PR #27 vers dev à jour.

### FR-083 — présentation raid simplifiée : TERMINÉ (commit d3dfb79)

- [x] Renommage de présentation Instance → Raid (enUS/frFR + fallbacks)
- [x] Groupe unique masqué et présélectionné; multi-groupes visible
- [x] Création inline de raid et de première équipe dans l'éditeur (opérations
  visibles individuellement réconciliées, auto-sélection si nom unique)
- [x] Bootstrap initial : création séances/séries permise sur magasin absent
- [x] Tests end-to-end + suite complète 2636/0 + compilation zéro avertissement

### FR-082 — RSVP joueur (spec détaillée consignée 2026-12-24, commit 5b5fbb8)

État d'avancement (2026-12-24) : T112-T115 livrés avec la fusion distante
complète — entité réponse + validation propriétaire non privilégiée, action
protégée `season.calendar.respond` (première action de guilde non privilégiée),
application distante partageant le commit validé local, diffusion directe à
commit, digest anti-entropie heartbeat avec rattrapage par DETAIL_FETCH,
balayage des candidats différés. Projection de lecture
`GetOccurrenceResponses` pour T116-T118.

- [x] T112 Entité AttendanceResponse dans SeasonCalendar : stockage par saison,
  identité déterministe `(seasonId, occurrenceRef, enrollmentId)`, états
  CONFIRMED/ABSENT/TENTATIVE, raison bornée obligatoire pour ABSENT/TENTATIVE,
  chaîne de révisions CAS, rejeu idempotent
- [x] T113 Validation d'autorité non privilégiée liée au propriétaire : acteur
  résolu unique au roster rafraîchi, inscription APPROVED liée, écriture de sa
  seule réponse, revérification à chaque écriture y compris rejeux; écritures
  privilégiées inchangées
- [x] T114 Chemin d'écriture local ProtectedActions pour les réponses
- [x] T115 Fusion distante : application réelle des opérations validées à
  réception — réponses (rédacteur unique) et séances/séries/groupes/instances;
  branches concurrentes en conflit visible, jamais last-write-wins; tests de
  partition, rejeu, duplication, réordonnancement
- [x] T116 Popup joueur : module partagé `src/ui/SeasonCalendarRSVP.lua` —
  popup autonome avec son propre cycle de rendu (revalidation à chaque
  interaction, jamais d'évidence inventée); résolution de l'inscription par
  ownerCharacterKey; écriture via la route protégée season.calendar.respond
  avec CAS; raison inline obligatoire pour ABSENT/TENTATIVE (borne 200);
  câblage du clic occurrence dans la surface joueur lecture seule (vue mois)
  et bouton RSVP dans le popup de configuration officier. Couverture
  `tests/integration/season_calendar_rsvp_spec.lua` : 12 scénarios dont le
  parcours complet clic-en-table → popup → écriture CAS réelle
- [x] T117 Projection officier : comptes par état + sans-réponse inscrits
  approuvés, liste nominative des absences/incertitudes avec raisons; rendue
  dans le popup RSVP et en lecture seule dans le popup officier; jamais
  visible pour les joueurs non privilégiés (GetOfficerEnrollments fail-closed)
- [x] T118 Projection joueur : réponse courante affichée dans le popup avec
  raison; présence implicite explicitement libellée quand aucune réponse;
  révision avec précondition CAS correcte
- [ ] Validation client WoW réel du parcours complet multi-clients si possible

### FR-087 — Fenêtre événement unifiée à onglets, style Outlook (à implémenter)

Décisions validées en jeu (2026-12-25) — spécification détaillée dans spec.md
section FR-087. À implémenter en priorité à la prochaine session :

- [ ] Refonte de l'éditeur : suppression des étapes 1-2-3 du modèle utilisateur,
  onglets internes à la fenêtre (Général / Horaire / Récurrence / Avancé),
  changement d'onglet sans validation ni perte de saisie
- [ ] Onglet Général : type (raid/guilde), titre + description (guilde),
  groupe/instance/difficulté (raid) avec création inline de groupe/raid dans
  la fenêtre
- [ ] Onglet Horaire : date, heure, base de temps, durée — pour tous les types
- [ ] Onglet Récurrence : aucune (ponctuel) ou hebdomadaire (jour de semaine,
  date de fin optionnelle) — une seule forme pour EVENT et SERIES, shape wire
  déduite du choix, contrats de service inchangés
- [ ] Validation à la sauvegarde : toutes les règles existantes réutilisées,
  premier champ fautif surfacé avec son onglet activé ; rien n'est écrit tant
  qu'une validation échoue
- [ ] Contrats préservés : routes protégées, CAS, confirmation d'édition,
  portées récurrentes (occurrence/future/series) en édition, immutabilité du
  kind, shapes de sortie kind-aware — tests de non-régression adaptés onglets
- [ ] Migration des tests contrôleur/routes : mêmes scénarios pilotés par
  onglets au lieu d'étapes

## Correctif visibilité popups — cause racine en jeu (2026-12-25)

- [x] Diagnostic confirmé par retour en jeu : clic jour vide sans aucun effet
  visible. Cause racine : `CreateWindow` cache délibérément toute fenêtre à la
  création (`call(window, "Hide")` — contrat documenté de l'adaptateur pour
  éviter l'interception de clics au chargement) et les popups création,
  éditeur et RSVP n'appelaient jamais `Show`. Tout fonctionnait — invisible.
- [x] Correctif : affichage explicite des trois popups (choix de création,
  fenêtre d'assistant, RSVP). Le popup de séance était déjà conforme.
- [x] Couverture de régression : assertions `IsShown` dans les specs contrôleur
  (popup création + fenêtre wizard) et RSVP — le mock reproduit fidèlement le
  contrat caché-à-création, donc ces tests échoueraient sans le correctif.

## FR-086 — Assistant en fenêtre modale réelle (révision 2026-12-25)

- [x] Révision de spécification consignée (spec.md, section FR-086)
- [x] L'assistant de création/édition rend dans une fenêtre de premier niveau
  redimensionnable (620×640, contenu scrollable) au lieu de remplacer la page
  calendrier — création ponctuelle, séries hebdomadaires, éditions récurrentes
- [x] Cycle de vie : création paresseuse au premier rendu du brouillon, réutilisation
  pendant sa vie, fermeture à toute sortie (sauvegarde, abandon, navigation) —
  les widgets du wizard sont libérés à la fermeture pour qu'aucun contrôle
  périmé ne puisse agir (vérifié par les tests de contrôles stale existants)
- [x] Harnais de tests étendu : les recherches de widgets couvrent les fenêtres
  popup comme l'utilisateur les voit (contrôleur + routes) — 30/30 contrôleur,
  32/32 routes, zéro régression sur les autres specs calendrier

## FR-085 — Interactions de création directes calendaires (révision 2026-12-25)

- [x] Révision de spécification consignée (spec.md, section FR-085) : modèle de
  manipulation directe à la Outlook — clic jour vide → popup de choix du type,
  clic créneau semaine → même popup, clic occurrence → popup de séance (contrat
  existant documenté comme chemin canonique de modification)
- [x] Popup de choix raid/événement : pure entrée de présentation, aucune
  écriture ; le choix préselectionne le kind du brouillon et préremplit date
  (mois) ou date+heure (semaine) ; le type reste modifiable dans l'assistant
- [x] Correctif racine en jeu (2026-12-25) : le garde-fou de génération de
  rendu tuait les boutons des popups après tout rafraîchissement de la grille —
  les fenêtres popup survivent aux re-rendus qui recyclent les widgets
  embarqués ; elles utilisent désormais une vivacité sans génération
  (pending/busy uniquement). Correctif appliqué aux deux popups (création et
  séance) — le popup de séance avait le même bug latent lors de rafraîchissements
  de synchronisation pendant son ouverture
- [x] Vue mensuelle : le compte d'occurrences et le statut de projection
  voyagent avec la notification de sélection — le popup ne s'ouvre que sur jour
  réellement vide, projection « ready » ou « missing » (amorçage), surface
  éditable ; jamais en lecture seule, jamais sur état illisible
- [x] Couverture : 5 scénarios contrôleur (ouverture popup, préselection guild
  + date, raid sans kind, aucun popup jour occupé ni lecture seule, aucun popup
  projection illisible) — 30/30 contrôleur, routes/RSVP/week-view verts

## FR-084 — absorption Seasons dans le calendrier-hub

Inventaire consigné (2026-12-24) — la surface Seasons vit dans OfficerUI.lua
(~13 000 lignes, dont plusieurs milliers pour les panneaux saison), organisée
en 5 onglets par saison sélectionnée :

1. **operations** — vue d'ensemble, ouverture/fermeture d'inscription
   (SetRegistrationState), fin de saison en deux clics (CompleteSeason),
   archivage en deux clics (ArchiveSeason), publication des allocations de
   rang (PublishRankAllocations), aperçu d'activation, soldes legacy
   (RenderSeasonLegacyBalance), commit/réconciliation
2. **configuration** — formulaire de saison (nom, dates, horaires, règles,
   catégories, difficultés), configuration des rangs, catalogue de catégories,
   brouillon et politique publiée (RenderSeasonPolicyDraft/PublishedPolicy)
3. **roster** — inscriptions, revue d'inscription, gestion des membres
4. **identity** — revue des relations personnage/alt/main
5. **history** — historique des révisions de saison

Côté joueur : inscription propre (PlayerUI, parcours enrollment), navigation
vers ses personnages.

Observations de migration :
- Chaque panneau utilise déjà des routes protégées et des services — la
  migration est un déplacement de SURFACE, pas un nouveau chemin d'autorité.
- Le point d'entrée naturel : le sélecteur de saison du calendrier + un
  bouton de gestion ouvrant des popups par domaine (cycle de vie,
  configuration, roster, identité, historique), inspiré du pattern RSVP.
- La taille impose une migration par phases avec la route Seasons maintenue
  en repli jusqu'à parité, puis retrait de la navigation.

Phases proposées :
- [ ] P0 — attendre le retour en jeu du pattern popup (RSVP FR-082) avant de
  migrer 5 onglets sur un pattern non validé en client réel
- [ ] P1 — inventaire détaillé par panneau + révision de spec FR-084 (ordre
  des popups, parité, critères de retrait de route)
- [ ] P2 — popup cycle de vie de saison (operations : états, fin, archivage)
  — le plus borné, valeur immédiate
- [ ] P3 — popup configuration de saison (formulaire + rangs + catégories)
- [ ] P4 — popup roster/inscriptions + revue d'identité
- [ ] P5 — historique des révisions + retrait de la route Seasons

### FR-081 — événements de guilde non-raid

- [x] Révision de spec dédiée consignée (2026-12-24) : entité unique EVENT/
  SERIES discriminée par `kind` (RAID par défaut, GUILD additif), validation
  conditionnelle jamais affaiblie, même chemin privilégié, réponses FR-082
  réutilisées sans présence implicite pour GUILD, restriction v1 du lien
  propriétaire aux inscrits documentée, compatibilité de version honnête
- [x] Couche service implémentée (2026-12-24) : validation conditionnelle
  structurelle et contextuelle, immutabilité du kind, miroir d'occurrence,
  résolution de références raid conditionnelle, projection kind/titre/
  description avec fusion du titre série sur occurrences déplacées —
  6 scénarios de couverture, 73/73 unitaire vert, zéro régression
- [x] Présentation éditeur (2026-12-24) : choix du type raid/guild en première
  discrimination des parcours de création (dropdown, ré-affichage au changement),
  formulaire titre/description pour GUILD, difficulté masquée, validation et
  résumé kind-aware, forme filaire discriminée — nil vaut RAID partout, kind
  n'est écrit que GUILD, titres jamais sur les occurrences (hérités de la série),
  choix jamais offert en édition (immutabilité). Couverture : 3 scénarios
  éditeur, 15/15 vert
- [x] Projection calendaire distincte en surface (2026-12-24) : displayOccurrence
  kind-aware (titre en colonne raid, tag type en colonne groupe, difficulté
  vide honnête plutôt que Unknown), cellules mois compactes au titre seul,
  blocs semaine au titre seul, popups RSVP/contrôleur au titre + description.
  Validation de page kind-aware jamais affaiblie. Correction bootstrap cohérente
  FR-083 : le verrou « missing » amont court-circuitait la création du tout
  premier événement — la création est offerte sur magasin absent comme la spec
  l'exige, les tests obsolètes contraires à la spec corrigés. Couverture :
  end-to-end routes (création guild sur calendrier vierge par la vraie route
  protégée, projection, libellés surface), 25/25 contrôleur, routes vertes
- [x] Résumé officier adapté (2026-12-24) : pas de compte « sans réponse » pour
  GUILD, pas de ligne de présence implicite — couverture 3 scénarios RSVP,
  15/15 vert
- [x] Chaîne récurrente guild complète (2026-12-24) : GetSeriesDetails résout
  les références raid conditionnellement (service), validation récurrente
  contrôleur kind-aware, fournisseurs eventPage/recurringPage/recurringDetail
  discriminent les libellés titre, assemblage filaire d'occurrence transportant
  le miroir de kind. Couverture end-to-end : série hebdomadaire guild créée et
  projetée, occurrence de série guild éditée par la vraie chaîne récurrente
  (miroir GUILD, pas de difficulté ni titre sur l'exception), 32/32 routes vert

### Alignement assistant Configure

- [ ] Création de saison dans la surface visuelle de travail quotidienne

### Validation continue

- [ ] Retour test client D3/FR-083 du mainteneur (build d3dfb79 déployé)
