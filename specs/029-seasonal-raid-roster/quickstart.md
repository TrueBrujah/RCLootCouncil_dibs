# Feature 029 Validation Quickstart

Validation scenarios for implementation. Automated results below are limited to the named suites; they do not claim Retail validation. Keep tests on synthetic SavedVariables and preserve the user's current data.

## Class-aware Player enrollment choices — 2026-12-06

Automated coverage verifies WoW-backed role/spec choices for Priests and
Shamans, omission of Tank for both classes, combining Healer and Damage choices,
clearing only incompatible selections after a role change, blocking save until
a compatible primary spec is selected, manual class selection when the class is
unknown, persistence of that class token through enrollment sync, and localized
class names in the public roster when a class was selected manually.

**Automated validation (2026-12-06):** Fengari: **152 passed, 0 failed (9 files)**
using `npx.cmd --yes --package=fengari-node-cli fengari tests\run.lua` with
`DIBS_TEST_FILES` set to:

```text
tests\unit\seasonal_roster_enrollment_spec.lua;tests\unit\seasonal_roster_projection_spec.lua;tests\unit\seasonal_roster_activation_spec.lua;tests\unit\seasonal_roster_status_spec.lua;tests\integration\seasonal_roster_guild_language_spec.lua;tests\integration\seasonal_roster_sync_spec.lua;tests\integration\seasonal_roster_completion_ui_spec.lua;tests\integration\b11_player_ui_spec.lua;tests\integration\seasonal_roster_feature_gate_spec.lua
```

**Retail checks: NOT EXECUTED.** In a controlled test guild, verify:

1. Priest Healer offers Holy/Discipline, Damage offers Shadow, and both roles
   offer all three; Tank is absent.
2. Shaman Healer offers Restoration, Damage offers Elemental/Enhancement, and
   both roles offer all three; Tank is absent.
3. Enter an off-guild character whose class is unknown; select a class and verify
   the localized specialization list. Change roles and confirm incompatible
   choices clear, the warning appears, and saving requires a compatible primary.
4. Save and reopen the registration; verify the manual class and selected specs
   remain. No ledger or approval state changes.

## Officer class and specialization display — 2026-12-06

The Officer enrollment roster displays localized class, specialization and
requested-path names. A Mythic `CORE_PROGRESSION` request is shown as
Core Raider (request); it does not change awarded status or guild rank. The
correction form provides class and specialization selectors and preserves the
requested-path identifier.

**Automated validation (2026-12-06):** Fengari: **158 passed, 0 failed (10 files)**
using `npx.cmd --yes --package=fengari-node-cli fengari tests\run.lua` with
`DIBS_TEST_FILES` set to:

```text
tests\unit\seasonal_roster_enrollment_spec.lua;tests\unit\seasonal_roster_projection_spec.lua;tests\unit\seasonal_roster_activation_spec.lua;tests\unit\seasonal_roster_status_spec.lua;tests\integration\seasonal_roster_guild_language_spec.lua;tests\integration\seasonal_roster_sync_spec.lua;tests\integration\seasonal_roster_completion_ui_spec.lua;tests\integration\b11_player_ui_spec.lua;tests\integration\seasonal_roster_feature_gate_spec.lua;tests\integration\toc_load_spec.lua
```

Retail rendering and correction workflow: **NOT EXECUTED**.

## Heroic request-path availability — 2026-12-06

Player signup and Officer correction do not offer `CORE_PROGRESSION` for Heroic.
If an unsaved Mythic Core request is changed to Heroic, the draft selects the
standard path and displays a localized notice; only the normal explicit save
can persist that choice. Existing Heroic `CORE_PROGRESSION` records remain
visible as existing requests and are not rewritten.

**Automated validation (2026-12-06):** Fengari: **54 passed, 0 failed (2 files)**
(`seasonal_roster_guild_language_spec.lua` and
`seasonal_roster_completion_ui_spec.lua`). Retail rendering remains
**NOT EXECUTED**.

The established seasonal regression selection also passes: **159 passed,
0 failed (10 files)**. It includes the two focused UI suites plus enrollment,
projection, activation, status, synchronization, Player UI, feature-gate and
TOC-load coverage. Retail rendering remains **NOT EXECUTED**.

## Revision history, restore and shared drafts — 2026-12-06

Fengari: **171 passed, 0 failed (13 suites)** with the suite list below plus
`tests\integration\toc_load_spec.lua`, and **43 passed** for
`retail_navigation_spec.lua` and `officer_ui_independent_raid_button_spec.lua`.
Coverage: revision detail and comparison, RULES/TIMING restore as revision N+1
with reason, preview-bound confirmation and stale rejection, draft save/stale/
discard/publish, OFFICER-only transport with sender/receiver role, capability and
channel rejection, and the Officer UI draft-publish and restore flow.

**Retail checks: NOT EXECUTED.** With two upgraded GM/Officer clients:

1. Revision History: click a row; author, date, reason and differences appear;
   restore rules/Core and, before activation, dates; Player UI shows the new
   published revision only after confirmation.
2. Save a shared draft (optionally with dates) on client A; client B receives it
   on the officer channel, loads it, and a concurrent save reports a newer draft
   while keeping local editors. Players and non-officers never receive it.
3. Publish and discard drafts with a reason; a rules text near 8 KiB must fail
   with a visible error and keep the draft local.
4. Known limits: no automatic draft catch-up for offline officers; publishing a
   draft with rules and dates applies rules then dates (a dates failure leaves
   the rules revision published and is reported).

## Pre-activation timing and published rules — 2026-12-06

Fengari: **159 passed, 0 failed (12 suites)**, using
`npx.cmd --yes --package=fengari-node-cli fengari tests\run.lua` with
`DIBS_TEST_FILES` set to:

```text
tests\unit\seasonal_roster_status_spec.lua;tests\integration\seasonal_roster_sync_spec.lua;tests\integration\seasonal_roster_completion_ui_spec.lua;tests\integration\rich_text_dibs_integration_spec.lua;tests\integration\seasonal_roster_date_boundaries_spec.lua;tests\integration\seasonal_roster_schedule_editor_spec.lua;tests\integration\seasonal_roster_feature_gate_spec.lua;tests\integration\seasonal_roster_guild_language_spec.lua;tests\unit\seasonal_roster_lifecycle_spec.lua;tests\unit\seasonal_roster_activation_spec.lua;tests\integration\guided_setup_season_draft_ui_spec.lua;tests\integration\guided_setup_season_draft_spec.lua
```

Coverage includes read-only timing preview, reason and confirmation binding,
time-dependent status invalidation, allowed/locked lifecycle states, original
revision conflicts, stable operation replay, unchanged rules/enrollments/ledger,
preserved per-night metadata, real-byte transfer and detail-fetch capability
gates, tampered non-timing content and unauthorized/activated-parent rejection.
Player rendering stays on published rules during local Officer edits, updates
after publication, and stale publication retains the Officer draft. Publication
precedes the rich-text editor. The Guided Setup folding regression now exercises
the rich editor's actual EditBox event instead of the old multiline-widget callback.

**Retail checks: NOT EXECUTED.** No installation or publication was performed.
On controlled synthetic data, verify:

1. In FR/EN, narrow/wide windows, Configuration exposes all four season and
   registration date/hour controls in registration-open, review and ready states;
   active/completed/archived timing stays locked.
2. Edit weekday/start time, add/remove a night, and verify duration/time zone/
   expected difficulty are retained. No per-night civil start/end date support
   is enabled by this change.
3. Enter a reason, review the resulting registration status, then explicitly
   confirm. Changing input/reason or receiving a new revision must require review
   again; stale inputs remain available until explicit reload.
4. Expand rules and locate publication before the editor. Local typing/preview
   must not update Player rules; explicit publication and receipt show the same
   rich-text source and new published revision on both clients. Check ElvUI AceGUI
   resizing and actual FontString typography separately.
5. With two upgraded clients, confirm timing revision catch-up, unchanged
   enrollments and ledger. An older client must retain its last valid state,
   not accept unsupported timing or silently strip fields; upgrade it before
   relying on subsequent revisions.

## Automatic Player rules refresh after publication — 2026-12-06

With two upgraded clients, leave the Player rules view open on one client and
publish a changed season policy from a verified GM/Officer on the other. Verify
the Player view refreshes after the valid revision is adopted, shows the new
published text/revision and localized update notice without navigating or
reopening, and keeps any in-progress enrollment fields. Repeat from the Season
calendar rules view. Saving or receiving an Officer draft must not refresh or
expose its text. A closed view must show the latest local revision when opened;
an offline client catches up only on its next valid synchronization exchange.
Retail two-client validation remains pending.

**Automated check (2026-12-06):** focused Fengari selection
(`seasonal_roster_sync_spec.lua`, `seasonal_roster_guild_language_spec.lua`,
`b11_player_ui_spec.lua`, `season_calendar_routes_spec.lua`): **95 passed,
0 failed across 4 files**. Six calendar-write scenarios remained blocked by
`ROSTER_FRESHNESS_UNAVAILABLE`. Native Lua, live Retail rendering and two-client
synchronization were not run in this follow-up; existing calendar-write gates
remain unchanged.

## Retail feedback follow-up — 2026-12-04

Fengari selection: **168 passed, 0 failed (9 suites)** with `DIBS_TEST_FILES`:
`tests\integration\guided_setup_resume_ui_spec.lua;tests\integration\seasonal_roster_guild_language_spec.lua;tests\integration\season_calendar_routes_spec.lua;tests\integration\seasonal_roster_completion_ui_spec.lua;tests\integration\b11_player_ui_spec.lua;tests\integration\retail_navigation_spec.lua;tests\integration\season_calendar_ui_spec.lua;tests\unit\seasonal_roster_status_spec.lua;tests\integration\seasonal_roster_feature_gate_spec.lua`.
Command: `npx.cmd --yes --package=fengari-node-cli fengari tests\run.lua`.
Native full suite: `lua tests\run.lua` with `DIBS_TEST_FILES` unset:
**2405 passed, 0 failed (286 suites)**. Calendar write scenarios remain blocked
by the existing freshness gate, not passed. Diff check passed.

The user's pre-fix Retail screenshots reported non-navigating registration
markers and the wrong Guided Setup rank destination. Re-run after installing
the corrected source; no post-fix client result has been observed:

1. Choose Mythic signup: Core Raider is a request, with GM/Officer authority and
   published criteria (or a missing-criteria notice); no promotion or grant.
2. Click both registration bounds as Player/Officer: same season, respectively
   Enrollment/Operations, even after selecting another category.
3. Keep accounting season 1 and select a different editable raid season:
   Guided Setup rank correction opens its Configuration with rank rows expanded,
   without changing the accounting season or ledger.
4. Check Summary availability explanation and Operations dates/approved count.
5. Edit published category names/descriptions/active flags through named fields;
   preserve historical IDs, unsaved page/season drafts and original CAS revision.
6. Insert list/numbered-list/URL text, preview, navigate away/back, and verify
   publication requires its existing explicit action. URLs are copyable text.
   True inline bold/italic WYSIWYG remains unsupported, not certified.

## Automated validation matrix

1. **Lifecycle**: create draft, edit settings, open/close registration, ready, activate, complete, archive; invalid transitions fail without changing active season.
2. **Enrollment**: player self-signup/edit/withdraw; reject another player's identity, closed registration, stale revision, duplicate replay, and disabled module.
3. **Season isolation**: create two seasons; verify rules, status choices, signup approvals, allocations, and ledger events never cross season IDs.
4. **Core path**: request Thursday Core progression, show Raider/candidate, manually promote/decline with a policy revision and actor/reason; verify no automatic attendance claim and no native guild-rank mutation.
5. **Rules versioning**: publish a rule edit; prior season and historical signup/decision snapshots retain the original revision.
6. **Roster scale**: use 20, 60, 500, and 1,000 synthetic characters, including 900 inactive/non-enrolled guild members; compare expected allocation and reconciliation work to only the approved seasonal cohort.
7. **Rank handling**: GM/Officer publishes the reviewed per-season rank allocation snapshot after closing registration; the snapshot is synchronized with the season revision. Approved guild members map through that snapshot; external/no-rank participants require an explicit policy or are blocked. Local rank-rule edits do not affect the preview until republished; publishing creates a new revision and invalidates the old preview. Guild-roster changes also invalidate it.
8. **Three reconciliations**: historical Main/Alt balances require review and retain selected Main balance; new-season allocation starts independently; active-season drift is a separate preview/apply.
9. **Atomic activation**: inject failure before each activation stage and verify no partial active state, no duplicate starting allocation, and previous season/ledger remains visible.
10. **Sync**: two clients, authorized and unauthorized senders, partial/missing chunks, late dependency, replay, conflict, guild switch, offline catch-up, module disabled, max-size payload; incomplete data never becomes active.
11. **Migration**: old Dibs and roster season IDs, aliases, enrollment revisions, and ledgers survive repeat migration; ambiguous associations request review and are not guessed.
12. **UI/performance**: cold and warm page rendering, bounded pagination, narrow/wide window, repeated navigation, rule editor, roster review, activation preview. Separate measured CPU time and Lua heap snapshots from static estimates.
13. **Guided season form**: direct creation and existing draft edits use four ordered stages; Guided Setup keeps its existing outer stages and the same field order without a nested stepper. Previous/next retains input and does not write; invalid data routes to its stage; the form creates or updates a draft only on explicit final save. Existing separate copy-settings and rank-save actions remain explicit writes; saving the form does not publish or activate.
14. **Calendar**: use two groups at the same time, a shared instance, punctual
    and weekly sessions, leap-day/month boundaries, this/future/all edits,
    exceptions, no end date and invalid input. Check bounded month projections.
15. **Delegation and sync**: synthetic GM grant/revoke, delegated in-scope and
    out-of-scope writes, spoofed actor, missing roster, replay, stale revision,
    concurrent branches, incompatible capability and old season preservation.
    Verify no enrollment, lifecycle, policy or ledger mutation.

### Calendar offline status — 2026-12-06

Fengari, with `DIBS_TEST_FILES` set to:

```text
tests\unit\raid_calendar_spec.lua;tests\unit\season_calendar_spec.lua;tests\unit\season_calendar_legacy_spec.lua;tests\unit\season_calendar_grants_spec.lua;tests\integration\season_calendar_sync_spec.lua;tests\integration\season_calendar_migration_spec.lua;tests\integration\season_calendar_ui_spec.lua;tests\integration\season_calendar_editor_spec.lua;tests\integration\season_calendar_controller_spec.lua;tests\integration\season_calendar_assignments_spec.lua;tests\integration\season_calendar_routes_spec.lua;tests\performance\season_calendar_perf_spec.lua
```

using `npx.cmd --yes --package=fengari-node-cli fengari tests\run.lua`:
**171 passed, 0 failed (12 files)**. **44 write-dependent scenarios were
blocked** by `ROSTER_FRESHNESS_UNAVAILABLE`; these passes do not validate local
calendar commits, edits, or remote application. `git diff --check` passed.

The current fail-closed gate is intentional. The
[GuildRoster API](https://warcraft.wiki.gg/wiki/API:C_GuildInfo.GuildRoster)
may ignore a request made within ten seconds of the previous request, and
[`GUILD_ROSTER_UPDATE`](https://warcraft.wiki.gg/wiki/Event:GUILD_ROSTER_UPDATE)
can also result from unrelated guild-data changes. The API exposes no request
identifier to prove that a particular event completed a particular refresh.
Therefore an event observed after a request alone cannot satisfy the approved
request-correlated freshness contract; calendar mutations remain disabled
pending a verifiable Retail mechanism or an approved contract revision.
Retail two-client checks remain NOT EXECUTED.

**T081 verification (2026-12-06):** The 12-file Fengari run above also passed
the historical schedule display case in `season_calendar_routes_spec.lua`: the
weekly pattern is shown separately as read-only, no calendar occurrence is
derived, and malformed schedule data is reported unavailable.

On Lua 5.4.6, with `DIBS_TEST_FILES` set to
`tests\performance\season_calendar_perf_spec.lua`,
`DIBS_CALENDAR_MEASURE_HEAP=1`, and `DIBS_CALENDAR_PAGE_SERIES=9990`,
`lua tests\run.lua` passed **3/3**. The synthetic 42-day page projected 59,939
rows while retaining 137 reachable page tables; page/full projection took
0.171/0.291 seconds. Heap deltas were 1,546.49/29,054.43 KiB transient and
47.54/26,779.09 KiB retained for page/full projection respectively. These are
offline synthetic measurements, not Retail CPU or heap guarantees.

## Suggested focused test commands

Discover exact test names and the repository's PowerShell test convention during implementation. Run only focused suites first, for example service/lifecycle, permissions, CharacterEligibility, ledger, SyncV2, PlayerUI and OfficerUI tests. Record exact commands and observed results in this file; do not mark any test complete before running it.

**2026-12-02 — season editor:** Fengari, with `DIBS_TEST_FILES` set to
`tests\integration\seasonal_roster_completion_ui_spec.lua;tests\integration\guided_setup_season_draft_ui_spec.lua;tests\integration\guided_setup_season_draft_spec.lua;tests\integration\seasonal_roster_guild_language_spec.lua;tests\integration\guided_setup_navigation_access_spec.lua`,
using `npx.cmd --yes --package=fengari-node-cli fengari tests\run.lua`: 77 passed,
0 failed. S09 and Retail layout/screenshots remain untested.
An isolated HEAD-based candidate without unrelated worktree changes passed the
same five suites: **75 passed, 0 failed** (two additional navigation tests belong
to the uncommitted performance work).

## Retail two-client validation (release gate)

- Use a controlled guild/season and two clients: verified GM/Officer and normal member.
- Confirm member signup and read-only roster, GM/Officer approval, rule/status revision, explicit activation, active-season allocation, rank change preview invalidation, and later sync catch-up.
- Confirm a client with partial dependencies keeps the prior season active and indicates incomplete sync.
- Confirm disabling the module blocks player/officer writes and received mutations without deleting season history.
- Confirm out-of-guild character handling follows configured no-rank policy.
- Test with RCLootCouncil installed and absent; Dibs authorization and core season workflow must remain available.
- Inspect the four direct season-form stages in FR/EN at narrow and wide Retail window sizes. Capture the updated creation/edit flow for the Officer guides; confirm Back/Next preserves input and only the final save writes a draft. Verify Guided Setup remains a single Configure stage without nested navigation.
- Capture UI timings and responsiveness on representative roster sizes. These checks require actual Retail clients and cannot be inferred from Fengari/static code.
- Exercise the calendar with a GM, an explicitly delegated non-officer and a
  normal member; verify scope, revocation, simultaneous sessions, narrow/wide
  layouts, offline catch-up and visible time basis. Do not use a production guild.
- For the current read-only local trial, use synthetic data in a controlled
  guild: open **Season calendar**, select a raid season and inspect existing
  local data and historical raid nights. Confirm that calendar editing is
  unavailable and the interface warns that data is not synchronized. Do not
  treat this trial as validation of delegation or multi-client sync.
- Inspect the month cells at narrow and wide window sizes. For existing dated
  calendar sessions, check the day previews, overflow count, tooltips and
  selected-day pagination; verify historical weekly schedules remain separate.
  The current read-only trial cannot create test sessions.

## Evidence log

- 2026-12-03 — An isolated 0.9.1-dev.5 candidate passed **2,368 tests**
  across 286 files under Lua 5.4.6; 44 calendar-write scenarios were blocked
  and not run. Nine focused season, rank and synchronization suites passed
  **144/144** under both Lua 5.4.6 and Fengari. Raid-night date bounds remain
  unavailable for editing or synchronization; Retail validation is pending.
- 2026-12-03 — Calendar month previews and pooled widget restoration passed
  **55/55** across five focused suites under Fengari and Lua 5.4.6; 41
  write-dependent cases in those suites remained blocked and were not run.
  Synthetic tests do not validate actual Retail layout or client performance.
- 2026-12-03 — An isolated snapshot of commit `68641ee` passed the full Lua
  5.4.6 suite: **2,357 passed, 0 failed across 286 files; 44 calendar-write
  scenarios blocked and not executed**. The earlier bounded-paging candidate
  `586ecb4` passed the full Fengari suite: **2,356 passed, 0 failed across
  286 files; the same 44 scenarios blocked**. These runs do not establish Retail
  behavior or delegated synchronization.
- 2026-12-02 — After bounded paging, the staged 17-file calendar and backup
  selection passed **197/197** in Lua 5.4.6 and Fengari; **44 write-dependent
  scenarios remained blocked and were not executed**. The projection review
  reported no major defect. Retail rendering and performance remain unverified.
- 2026-12-02 — The staged bounded-paging candidate passed the complete Lua
  5.4.6 suite: **2,356 passed, 0 failed across 286 files; 44 write-dependent
  scenarios blocked and not executed**.
- 2026-12-02 — Before the later full-import fix, a 16-file calendar
  and backup selection ran in Fengari and Lua 5.4.6: **177 passed, 0 failed;
  44 write-dependent scenarios blocked and not executed**. The blocked scenarios
  remain in the test sources until local writes become safely available. The
  staged snapshot separately passed the 12-file calendar selection (134 tests)
  and four restore suites (43 tests) in Lua 5.4.6.
- 2026-12-02 — After the full-import fix, the migration and backup UI selections
  passed **33/33** in Lua 5.4.6 and Fengari, including French and English import
  and restore messages at preview and confirmation. An earlier staged snapshot
  passed 31/31 before the final two message tests were added.
- 2026-12-02 — The staged candidate passed **191/191** across 17 calendar,
  backup, UI and loading suites in Lua 5.4.6; **44 write-dependent scenarios
  remained blocked and were not executed**. Documentation check passed with ten
  existing orphan-help-key warnings; 71 staged first-party Lua sources passed
  syntax compilation with Lua 5.4.6.
- 2026-12-02 — A preceding staged snapshot passed the full Lua 5.4.6 and Fengari suites:
  **2,348 passed, 0 failed across 286 files; 44 write-dependent scenarios
  blocked**. Two later UI message tests were validated in the targeted run above.
  An earlier working-tree run was stopped after concurrent edits caused transient
  source-loading errors; it is not release evidence.
- 2026-12-02 — Before the authority-freshness safety gate, the 13-suite calendar
  selection passed **179/179** in Fengari and Lua 5.4.6, including protected local
  routes for recurrence scopes and assignment editing. These results do not
  validate the later read-only behavior. An earlier run reported 168/177 because the new
  English unknown-outcome translation differed from the tested fallback; the
  translation was aligned and the selection rerun. These are offline tests.
- 2026-12-02 — SavedVariables recovery, calendar migration, backup/import and
  import atomicity passed **45/45** across four Fengari suites. A preceding
  invocation referenced a nonexistent `import_export_spec.lua` and did not
  complete; the corrected run used existing suites.
- 2026-12-02 — The assignment view, protected integration route and TOC
  integrity selection passed **25/25** under Fengari. The first run exposed
  an incomplete synthetic roster fixture (24/25); after supplying its required
  schema fields, the same selection passed. Actual Retail behavior remains
  unverified.
- 2026-12-02 — Before bounded paging, a synthetic 42-day recurrence projection
  retained approximately **36 MiB** in offline Lua. After the change, a separate
  9,990-series fixture (59,939 rows) retained 26,779 KiB with full projection
  versus 6.28 KiB with the bounded page; transient heap was 29,133 versus 1,394
  KiB. These are Lua 5.4.6 test measurements, not Retail memory measurements.
- 2026-12-02 — After local route integration, an 11-file Fengari selection
  reported **162 passed / 1 failed**. The French weekly-editor assertion still
  expected its English fallback after the French label was added; the assertion
  was corrected, and a final rerun remains required.
- 2026-12-02 — Version-family synchronization status and guild Loot Rules
  suites passed **31/31** in Fengari with candidate `0.9.1-dev.1`. No Retail
  compatibility or network behavior is inferred.
- 2026-12-02 — Ten calendar date, domain, grant-scope, legacy, UI, editor,
  controller, migration, transport and performance suites passed **117/117**
  under Fengari. Transport tests verify rejection of remote commits, not
  functional replication. French controller labels were rendered using the
  actual locale. The UI was not yet mounted during this run.
- 2026-12-02 — Calendar migration, existing backup/restore, backup/import and
  import atomicity suites passed **29/29** under Fengari. Full restore preserves
  an existing local calendar and reports it; a full import containing calendar
  data is explicitly rejected pending safe conflict handling. Retail backup
  and recovery have not been tested.
- 2026-12-01 — Civil-date calendar projection only: `DIBS_TEST_FILES=tests\unit\raid_calendar_spec.lua`
  with `npx.cmd --yes --package=fengari-node-cli fengari tests\run.lua` passed
  **12/12** after enforcing the 42-day projection bound. This isolated module is
  not loaded by the addon and does not validate scheduling, delegation or Retail.
- 2026-12-01 — `tests\unit\raid_calendar_spec.lua` and
  `tests\integration\season_calendar_ui_spec.lua` passed **23/23** under Fengari,
  including a render through the existing AceGUI/Midnight helpers and WoW
  doubles. The view remains unmounted and Retail layout is not validated.
- A subsequent focused rerun passed **24/24**, including 1,000 synthetic
  same-day sessions with 42 day selectors and at most ten displayed rows.
  This bounds mounted controls, not Retail CPU or heap consumption.
- 2026-12-01 — `tests\unit\raid_calendar_spec.lua`,
  `tests\unit\season_calendar_spec.lua` and
  `tests\integration\season_calendar_ui_spec.lua` passed **50/50** with
  Fengari and **50/50** with Lua 5.4.6.
  The domain and view are prototypes not loaded by the addon; remote operations
  remain rejected, and history-copy costs have not been measured.
- A follow-up removed full-store copying on each mutation; **52/52** passed
  under both Fengari and Lua 5.4.6. Tests verify prior audit entries and replay
  survive and that a read-only transition before commit leaves an existing
  store unchanged. End-to-end timing and heap costs remain unmeasured.
- The French calendar labels and English fallback are covered in a subsequent
  run of those same three suites: **53/53** under each runtime. This does not
  establish that the unfinished view is usable in Retail.
- 2026-12-02 — Six isolated date, domain, legacy, calendar view, event editor
  and performance suites passed **74/74** under Fengari and Lua 5.4.6.
  `tests\performance\season_calendar_perf_spec.lua` then passed **2/2** in
  native Lua 5.4.6 with `DIBS_CALENDAR_MEASURE_HEAP=1`: for 20 and 1,000
  synthetic events, respectively, measured projection times were 0.001 and
  0.004 seconds, transient heap deltas 58.76 and 732.63 KiB, and retained heap
  deltas 8.13 and 445.74 KiB. These are local offline measurements, not Retail
  timings or peak-memory guarantees. The new components remain unmounted.
- 2026-12-01 — The existing permissions, seasonal roster sync and persistence
  recovery suites passed **51/51** under Fengari. An earlier attempt referenced
  a non-existent `seasonal_roster_migration_spec.lua` and failed to load; the
  rerun used the existing `persistence_recovery_spec.lua` instead.
- 2026-11-15 — Initial focused service/UI/sync/performance pass before adding the oversized-identity transport regression: **85 passed, 0 failed (13 files)** under both Fengari and native Lua 5.1.5. The cohort integration covered 30 and 60 approved participants plus 900 unrelated guild characters, canonical initial allocations, previous-season preservation, a canonical spend, active rank drift, append-only apply and replay. The Lua 5.1.5 run exposed a test assertion relying on Lua's multiple-return behavior from `next`; the assertion was changed to compare deterministic ledger content hashes.
- 2026-11-15 — Focused 13-file selection after adding precommit size validation for each immutable Main/Alt identity entity: **86 passed, 0 failed** with Fengari and native Lua 5.1.5. The 8,193-byte identity injection is refused without publishing any guild-bucket change. The compact activation-manifest wire representation fits the unchanged 8,192-byte limit for 30 and 60 approved participants; a focused sync test confirms the receiver expands it before validating and adopting the canonical manifest. Final native Lua 5.1.5 projection cold/warm-all-pages timings (seconds) were 20: 0.000/0.000; 60: 0.001/0.000; 500: 0.006/0.001; 1,000: 0.013/0.004. Timing values are local offline measurements and do not represent Retail CPU or heap usage.
- 2026-11-15 — Activation transport and audit follow-up: SyncV2 suite **18 passed, 0 failed**; runtime audit **16 passed, 0 failed**; combined runtime/UI/EncounterJournal audit regressions **27 passed, 0 failed**. Coverage includes canonical author provenance, separate identity snapshot entity validation, manifest-first/last adoption, missing dependency retries, capability negotiation, wrong-guild/non-officer/module-disabled refusal, partial chunks and replay.
- 2026-11-15 — Native Lua 5.1.5 compilation, using `tests/powershell/Test-DibsLua51Compilation.ps1 -LuacPath <verified luac51.exe>`: **108 source files passed**, including the final service, UI and SyncV2 sources. `git diff --check` reported no whitespace errors; only existing LF/CRLF normalization warnings were printed.
- 2026-11-15 — UI validation on stable files: **15 dedicated seasonal completion/module-gate tests passed** (13 UI completion tests and 2 module-gate tests), plus **65 related PlayerUI/OfficerUI/FeatureRegistry/responsive regressions passed**. The UI additions cover lifecycle/config editing, disabled read-only history, owner-bound Main/Alt review with stale-revision refusal, balance correction confirmation, activation confirmation, and reconciliation preview/apply. Retail rendering remains unobserved.
- 2026-11-15 — Final wire-quota alignment: activation manifests now use a compact tuple wire schema and expand before service validation; transfer limits are unchanged. The compact round-trip test and the 30/60-person cohort tests pass under both runtimes. Updated final focused 13-file selection: **87 passed, 0 failed** in Fengari and **87 passed, 0 failed** in native Lua 5.1.5; the native source compilation script passes all **108** addon source files. `git diff --check` has no whitespace errors (Git reports only LF/CRLF normalization warnings).
- 2026-11-14 — Intermediate extended run, native Lua 5.1.5: enumerate `rg --files tests -g '*_spec.lua' | Sort-Object`, join paths with `;` into `DIBS_TEST_FILES`, then run `lua51.exe tests/run.lua`: **1,589 passed, 266 failed (244 files)**. This is a failed run, not release evidence. Of the failures, 121 call the absent `dispute_fixtures.newFailureInjector`; 14 use a string form of `load` unsupported by this interpreter; other families reference absent canonical-correction APIs. Feature-relevant failures included lifecycle activation fixtures, manifest dependency convergence and an EncounterJournal test using a different callback shape from the actual AceEvent entry point. These failures were returned to the owning workstreams; subsequent focused results supersede only their named cases. The full suite must not be described as green.
- 2026-11-14 — Projection work budgets: `DIBS_TEST_FILES=tests/performance/seasonal_roster_perf_spec.lua`, run with `./node_modules/.bin/fengari.cmd tests/run.lua`: **4 passed, 0 failed**. Representative cold/warm-all-pages times in seconds were 20: 0.0082/0.0025; 60: 0.0142/0.0029; 500: 0.0962/0.0142; 1,000: 0.1745/0.0286. Deterministic identity lookup budgets, aggregates, cache isolation, full pagination and revision invalidation passed. These are Fengari measurements, not Retail timings or heap measurements.
- 2026-11-14 — Audit runtime/UI regressions, runtime audit and Blizzard encounter tuple: `DIBS_TEST_FILES=tests/integration/audit_runtime_ui_safety_spec.lua;tests/integration/runtime_audit_20261028_spec.lua;tests/unit/encounter_journal_api_tuple_spec.lua`, run with `./node_modules/.bin/fengari.cmd tests/run.lua`: **22 passed, 0 failed**. Covers missing/failed AceEvent embedding, shared listener delivery, event arguments, stable sorting, fluid widths, import/restore isolation and network input guards.
- 2026-11-14 — A Lua 5.1.5 compiler/interpreter was built in the local temporary directory with the installed Visual C++ Build Tools. The [official source archive](https://www.lua.org/ftp/) SHA-256 matched `2640fc56a795f29d28ef15e13c34a47e223960b0240e8cb0a82d9b0738695333`. The initial 108-file compilation passed. A later SyncV2 edit exceeded 60 upvalues and was returned to its owner for correction; a final compilation is required after all edits. The compiler script without an explicit path initially skipped because the installed default Lua is 5.4.6.
- 2026-11-09 — Focused seasonal roster and eligibility suites: 66 passed, 0 failed (14 files), using Fengari. Covered activation preview/manifest freshness (read-only only), lifecycle, enrollment, status/rules, migrations, Player/Officer UI, feature gating, SyncV2 roster/config transfer, and existing Main/Alt security/eligibility checks. The activation commit, starting-allocation batch, and activation-manifest SyncV2 protocol are not implemented or covered by this run. No Retail client or two-client network test was run.
