# DIBS Retail Manual Validation Checklist

Status: Execution checklist for in-game World of Warcraft Retail validation. This document does not change addon behavior. Run against the exact Retail package under review and record its addon version/build, client version, test date, tester, guild, realm, client/account labels, and whether RCLootCouncil, BugSack, and BugGrabber are installed.

## Safe Test Setup

- Use a dedicated test account/character and disposable test guild wherever possible. Do not initialize, alter, or delete SavedVariables for a production guild as part of these tests.
- For Test 1, fully exit WoW. Back up the test account's DIBS SavedVariables, then remove or rename only the DIBS files for that test environment: `RCLootCouncil_dibsDB.lua`, `RCLootCouncil_dibsSandboxDB.lua`, and the per-character `RCLootCouncil_dibsLocalDB.lua` (including their matching `.bak` files if present). Preserve all unrelated addon files. Start WoW only after the backup/removal. Restore the backup after the test if the environment is reused.
- For Tests 6-7, use a separate copy of SavedVariables with real historical DIBS data. Keep the source copy untouched and prevent the test client from saving back to the source. Guild data is keyed by guild identity; verify the copied data is loaded for the intended test guild before acting. If that cannot be done safely, mark the test BLOCKED rather than testing against live data.
- Do not use hidden Lua/API calls to make a UI-only test pass. Record controls/data that the current UI does not expose as `NOT TESTABLE THROUGH UI` or `NOT EXPOSED`; do not treat those gaps as a successful observation.
- Automated baseline note: the reported full regression suite has one known pre-existing Pre-Dib heartbeat timer failure. This does not waive any Retail check below; record any new Retail errors independently.

## Test 1 Snapshot Worksheet

Take a before snapshot after the clean client has logged into the test guild and Guild Setup is open, but before selecting Initialize DIBS. Take the after snapshot immediately after initialization and verify it again after `/reload`. Record literal UI values; use `NOT EXPOSED` where the current UI has no field. Current UI sources: Guild Setup summary and its technical-details disclosure; the Modules page's Runtime Diagnostics for governance initialized/active/revision; Guild synchronization for transport/protocol. Governance hash and explicit baseline state are not displayed in the current UI. Guild Setup also does not print a literal `CLEAN`/`UPGRADE` label; record its user-visible `Existing DIBS Data: None detected` state and mark the explicit classification `NOT EXPOSED`.

| Field | Before initialization | After initialization | After `/reload` | UI source / notes |
| --- | --- | --- | --- | --- |
| Installation state / explicit CLEAN classification |  |  |  | Guild Setup status; explicit CLEAN label is not exposed |
| Governance state |  |  |  | Modules Runtime Diagnostics: initialized/active |
| Governance revision |  |  |  | Modules Runtime Diagnostics |
| Governance hash, if available |  |  |  | Not exposed in current UI |
| Baseline state |  |  |  | Not exposed directly; record whether baseline hash is present |
| Baseline hash |  |  |  | Guild Setup > Show technical details |
| Authority state |  |  |  | Guild Setup > Show technical details |
| Coordinator candidate / coordinator |  |  |  | Guild Setup summary and technical details |
| Ledger epoch |  |  |  | Guild Setup > Show technical details |
| Protocol state |  |  |  | Guild Setup technical details / Guild synchronization |
| Sync / transport state |  |  |  | Guild synchronization page |

## Execution Checklist
For reconciliation, the current UI has no control for the `acknowledgeIncompleteEvidence` decision; record it as NOT TESTABLE THROUGH UI and verify incomplete-source evidence fails closed.

For each row, fill Actual Result and Evidence / Screenshot, then select exactly one outcome. Record `NOT TESTABLE THROUGH UI` in Actual Result or Notes for unavailable controls/fields; use BLOCKED when a required scenario cannot safely be staged.

| ID | Scenario | Actor | Prerequisites | Steps | Expected Result | Actual Result | PASS / FAIL / BLOCKED | Evidence / Screenshot | Notes |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 1 | Clean installation | Guild Master | Safe Test Setup complete; fresh DIBS test SavedVariables; clean test guild; record build identity. | 1. Log in as the live Guild Master and open DIBS > System > Guild Setup.<br>2. Verify the page is present, shows no existing DIBS data, and is ready for initialization. Record that explicit CLEAN classification is not shown if still absent.<br>3. Confirm automatic `SEASON_ALLOCATION` records alone are not treated as legacy evidence; the expected visible indication is `Existing DIBS Data: None detected` on this genuinely fresh environment.<br>4. Record the proposed coordinator; confirm it is the logged-in live GM. Check compatibility/readiness and resolve any unexpected blocker before proceeding.<br>5. Complete the Test 1 Snapshot Worksheet before clicking Initialize DIBS.<br>6. Click `Initialize DIBS` once. Record the displayed result and all after-state fields.<br>7. Verify the final state, then run `/reload`; reopen Guild Setup and Guild synchronization and record the after-reload snapshot. | Installation `Ready`; governance `Active`; baseline `Approved`; authority `Active`; protocol `V2_ENFORCED`; Sync `Ready`; coordinator is the GM. Baseline hash is present. After reload, state remains stable with no new immutable records or ledger-epoch change. |  | [ ] PASS [ ] FAIL [ ] BLOCKED |  | Do not infer hidden fields. Hash/revision/status fields absent from UI must be marked NOT EXPOSED. |
| 2 | Initialization idempotency | Guild Master | Test 1 passed; dedicated test guild. | Reopen Guild Setup; if a retry/initialize control remains available, use it once and record whether it is intentionally absent or no-op. Reopen Officer UI; `/reload` several times; logout/login and reopen Officer UI. Compare governance revision/hash, baseline hash/state, authority/coordinator, ledger epoch, protocol, transaction/history count, and any visible audit rows before and after. | No duplicate governance record, baseline, V2 cutover, ledger epoch, or audit record attributable to reopening/retrying setup. Existing state and hashes remain stable. If a retry control is absent after READY, reopening/reloading itself must remain mutation-free. |  | [ ] PASS [ ] FAIL [ ] BLOCKED |  | Mark audit-record comparison NOT EXPOSED if no UI audit view is available. |
| 3 | Non-GM authority isolation | Normal guild member | Use separate ordinary member, not GM or configured Officer; test once before and once after Test 1 initialization. | Before initialization, log in as the member and open DIBS/Guild Setup. Attempt only visible UI actions. Confirm no controls permit governance initialization, baseline finalization, coordinator establishment, or V2 enablement; note the Guild Master setup message. After initialization, reopen DIBS and exercise normal member-facing DIBS use appropriate to the test guild without opening Officer-only controls. | Before initialization, the member cannot initialize governance, finalize baseline, establish coordinator authority, or enable V2; UI clearly says Guild Master setup is required. After initialization, ordinary member experience remains functional and no GM/Officer authority is inferred. |  | [ ] PASS [ ] FAIL [ ] BLOCKED |  | Do not use another character with elevated rank for this row. |
| 4 | Officer authority boundary | Officer (not GM) | Test guild has a current Officer whose rank is configured as Officer and distinct from the GM. | Log in as Officer. Verify Officer UI visibility where appropriate. Open Guild Setup and inspect available controls before and after initialization. Exercise only operational actions explicitly authorized for Officers in the current UI; do not use hidden APIs or GM credentials. Confirm no GM-only initialization action is available and compare displayed role/authority with the roster. | Officer UI opens where authorized. Officer cannot perform GM-only initialization; access is limited to authorized operational actions. Officer rank never grants or implies GM authority. |  | [ ] PASS [ ] FAIL [ ] BLOCKED |  | If a control's authorization is unclear, do not execute it; record and BLOCK the case pending role clarification. |
| 5 | Two-client synchronization | Client A: GM/coordinator; Client B: Officer or normal member | Two Retail clients/accounts on the same test guild; Test 1 initialized; a controlled, low-risk operation and test character agreed in advance. Never use a live loot award for this test. | 1. On both clients record protocol, coordinator, transport/sync status, peer online/addon/compatibility/baseline/revision status, and ledger epoch/revision before the operation.<br>2. Confirm A is the active coordinator and B is a follower; have both open Guild synchronization and note roster scope and last response.<br>3. Perform one agreed supported test operation through the normal UI on the authorized client. Record operation/transaction identity and the affected test character's balance/history on each client.<br>4. Allow sync to complete; record both clients' statuses and compare canonical history/balance and revision/epoch.<br>5. Reconnect B after a network interruption or logout/login; repeat observation after it catches up. If the protocol/UI offers a safe duplicate-delivery/replay exercise, perform it only in the disposable guild and record it; otherwise mark that subcase NOT TESTABLE THROUGH UI. | Both clients report expected V2 protocol/coordinator state; follower converges to coordinator state after reconnect; a duplicate delivery does not create a second canonical ledger commit or duplicate balance/history change. No split coordinator or epoch change occurs. |  | [ ] PASS [ ] FAIL [ ] BLOCKED |  | Record client labels, sender/receiver, operation ID, peer status before/after, ledger revision/epoch, transaction/history count, and resulting balance. |
| 6 | Real legacy data detection and preservation | Guild Master | Separate copy of SavedVariables containing real historical DIBS data; safe matching guild scope verified; untouched source backup retained. | Load the copied historical dataset on the isolated test client. Record existing balances/history, seasons, Pre-Dibs, and any RCLootCouncil-related evidence actually present in DIBS-owned data. Open Guild Setup. Verify whether scan is required; click `Scan existing Dibs data` only on the copy. Attempt `Continue setup` while unresolved findings remain. Compare historical balances/history with the pre-test snapshot. | Installation is not treated as a clean install; Guild Setup requires reconciliation; Initialize DIBS cannot bypass unresolved reconciliation. Historical balances/history remain unchanged. Automatic `SEASON_ALLOCATION` records do not erase or conceal real manual grants, DIB uses, adjustments, refunds, or Pre-Dibs. RCLootCouncil history is not presumed to be imported by local DIBS evidence collection. |  | [ ] PASS [ ] FAIL [ ] BLOCKED |  | If copied state does not load under the target guild identity, stop and mark BLOCKED; never switch to production SavedVariables. |
| 7 | Legacy reconciliation workflow | GM for Guild Setup; Officer only for separately authorized decision check | Test 6 copy; unresolved evidence. For incomplete-source behavior, use a prepared copied fixture whose source is marked incomplete. | 1. In Guild Setup, inspect each visible evidence row and finding. Verify unresolved items remain unresolved; click Include/Exclude only for the planned fixture and record the resulting decision and history/balance effects.<br>2. Verify reload persistence by `/reload`, reopening Guild Setup, and checking decisions/findings.<br>3. With unresolved evidence still present, select `Continue setup` and verify initialization blocks. After resolving all required items, click `Continue setup`; this is the UI path that finalizes/approves the baseline as part of initialization. Record baseline hash and final state.<br>4. Check the audit/reason attribution. Current UI exposes Include/Exclude only and supplies the fixed reason `Reviewed via Guild Setup`; user-entered reason entry is NOT TESTABLE THROUGH UI.<br>5. Baseline preview: `LegacyBaseline.PreviewBaseline` has no Guild Setup control; NOT TESTABLE THROUGH UI.<br>6. Incomplete-evidence acknowledgement: no UI control; NOT TESTABLE THROUGH UI. Verify the prepared incomplete-source case fails closed and does not initialize.<br>7. Compensating adjustment: no UI control; NOT TESTABLE THROUGH UI. Do not substitute Include/Exclude or treat this as a failure of an exposed control. | No evidence is silently accepted. Unresolved evidence blocks initialization. Include/Exclude decisions persist through reload. Baseline finalization through Continue setup succeeds only when UI-visible reconciliation prerequisites are satisfied; finalized baseline/hash stays stable. The UI limitations above are recorded explicitly. |  | [ ] PASS [ ] FAIL [ ] BLOCKED |  | Save before/after evidence IDs, finding status, decision, fixed reason text, balances/history, final hash, and block/result message. |
| 8 | Sync failure states | GM and follower as needed | Disposable test guild; Sync page available; avoid disrupting a live guild. | Observe and record each feasible state in Guild synchronization and Guild Setup: (a) transport available/healthy; (b) transport unavailable; (c) `SYNC_BEHIND`; (d) coordinator unavailable; (e) V2 not initialized on a separate fresh test guild or before Test 1. For unavailable/behind cases, use a controlled test-client disconnect or naturally unavailable peer; do not corrupt production data or force hidden state. Restore connectivity and verify recovery. | UI reports healthy/Ready only on positive `SYNC_READY` evidence with no behind condition. Unavailable transport, behind state, coordinator unavailable, unknown status, and non-initialized V2 remain visibly warning/blocked/not-ready as appropriate; recovery returns to Ready only after positive status. |  | [ ] PASS [ ] FAIL [ ] BLOCKED |  | Per subcase record protocol, transport state, coordinator state, peer last response, Sync status text, and whether/when recovery occurred. |
| 9 | Rank allocation rules | Authorized rank-rule administrator; GM for readiness comparison | Disposable guild with representative roster ranks; active season; record initial rules and reconciliation. | Using the supported Rank Rules controls, test a complete set of allocations, one missing allocation, multiple missing allocations, an incomplete/invalid rule, and a valid zero allocation if supported. Refresh rank reconciliation after each setup. Observe the affected rank status and then open Guided Setup Review/Readiness and Setup Assistant. Restore intended rules after recording. | Missing/incomplete required allocations are not shown as ready. Multiple missing ranks remain actionable. Unknown/incomplete/surplus reconciliation is not silently Ready. A valid zero allocation is OPTIONAL only where supported and reconciled. Wizard and SetupAssistant do not report raid-ready while required rank allocations are missing or incomplete. |  | [ ] PASS [ ] FAIL [ ] BLOCKED |  | If current Retail UI lacks a supported rule editor or a way to stage missing reconciliation, mark that subcase NOT TESTABLE THROUGH UI; do not directly edit SavedVariables. |
| 10 | Setup Assistant / Wizard verdict agreement | Authorized Officer or GM | Guided Setup and Setup Assistant accessible; test guild where a reversible required blocking condition can be staged. | Create one blocking condition through supported UI (a missing required rank allocation from Test 9 is suitable). Refresh/open Setup Assistant and record its overall status and blocking finding. Open Guided Setup Review and Readiness; refresh by navigating/reopening if needed. Compare the Wizard overall verdict with Setup Assistant. Restore the test configuration and confirm recovery. | SetupAssistant = `NOT READY` (or its visible non-ready status such as NEEDS_ATTENTION/UNAVAILABLE for the chosen blocker); Wizard is not `Ready for raid` and shows a corresponding warning/blocked verdict. After restoring the condition, both recompute consistently. |  | [ ] PASS [ ] FAIL [ ] BLOCKED |  | Capture both screens with the same blocker visible and note exact status text. |
| 11 | RCLootCouncil integration and standalone operation | Authorized Officer/GM plus test player | One client with supported RCLootCouncil installed/configured; separate no-RCLootCouncil test profile/client; eligible test item/session and test characters. | With RCLootCouncil installed, record detected profile/capability and DIB response mapping. Run a normal test loot session through its ordinary UI, finalize one controlled award, and verify exactly one DIB consumption/ledger effect. Record V2 governance revision, baseline hash, authority, protocol, epoch, and ledger state before/after. Repeat opening/configuration checks without finalizing a second award. On the profile without RCLootCouncil, verify standalone DIBS pages and normal standalone operation. | Installed RC profile is detected correctly; response mapping and normal/finalized award path work once with no duplicate DIB consumption. Loot workflow does not create a new V2 initialization/cutover or unrelated governance/baseline/epoch side effects. Without RC, standalone DIBS remains operational and RC absence is correctly optional. |  | [ ] PASS [ ] FAIL [ ] BLOCKED |  | Use a disposable test guild and non-production loot. Record RC/DIBS versions, item/session, response, transaction identity, balances, and before/after authority snapshot. |
| 12 | Combat and deferred UI behavior | Authorized Officer/GM in a controlled combat encounter | Test character in a safe instance/encounter; no risky governance or ledger write planned during combat; BugSack/error monitoring enabled if available. | During combat, open/reopen supported DIBS/Officer UI using normal entry points; navigate available pages without executing protected or irreversible actions. Record whether opening/navigation is deferred or available and confirm no taint/protected-action error. Leave combat and wait for `PLAYER_REGEN_ENABLED`; verify deferred UI/refresh completes and current status is refreshed. | Supported UI behavior is stable; protected actions are not attempted in combat; no protected-action Lua error occurs. Any queued/deferred refresh completes after combat ends and does not duplicate actions or ledger records. |  | [ ] PASS [ ] FAIL [ ] BLOCKED |  | Record combat state, exact UI route, deferred message/timing, post-combat refresh result, and error count. |
| 13 | Lua errors and diagnostics (continuous across Tests 1-12) | Tester on every participating client | Enable WoW Lua error display for the test session if permitted; BugSack/BugGrabber installed if available; know how to access DIBS debug/runtime diagnostics. | Monitor continuously during every scenario: BugSack/BugGrabber, WoW Lua error popup, chat diagnostics, and DIBS debug log/runtime diagnostics. For every unexpected error, capture exact text/stack, timestamp, scenario, client, and reproduction steps; classify it before continuing. Re-run the affected scenario only after capture and safe recovery. | Zero new unexpected Lua errors across the complete run. Every unexpected Lua error is FAIL until classified; do not dismiss or clear it before capturing evidence. Previously known automated timer-test failure is not a waiver for Retail Lua errors. |  | [ ] PASS [ ] FAIL [ ] BLOCKED |  | Record tool versions, monitoring availability per client, total unexpected error count, and evidence reference. |

## Supplemental Retail Gates: Features 011, 029, 030, and 031

This section extends this existing canonical checklist; it does not replace the
feature quickstarts or mark their tasks complete. Follow the detailed procedures
in [Feature 011](../../specs/011-midnight-ui-developer-sandbox/quickstart.md),
[Feature 029](../../specs/029-seasonal-raid-roster/quickstart.md),
[Feature 030](../../specs/030-nested-ui-tabs/quickstart.md), and
[Feature 031](../../specs/031-rich-text-editor/quickstart.md), plus the existing
[Retail campaign](0.8.12-TESTS-RETAIL-FR.md). When a gate below is not yet
implemented or cannot safely be staged, record **BLOCKED**; do not infer a pass
from the implementation plan or automated tests.

**Status at checklist update (2026-12-09):** every scenario below is **NOT
RUN**. No actual Retail observation was made for this update. Automated,
simulated, mocked, benchmark, and source/package checks cited by the linked
quickstarts are not Retail observations and cannot satisfy an acceptance item.
Set a scenario to PASS only after its complete acceptance criteria are observed
on the stated Retail client(s); retain FAIL, BLOCKED, or NOT TESTABLE THROUGH UI
as applicable.

### Safe scope and shared run record

- Use only a disposable test guild and invented test characters, policies,
  requests, roster entries, rules, and text. Do not use live guild or raid data,
  live loot, production SavedVariables, private logs, real player names, or
  personal data. If the scenario cannot be staged without them, mark it
  **BLOCKED**.
- Use a separate test account/profile for Developer Mode, sandbox, integration,
  and optional-provider variants. Do not edit SavedVariables by hand or call
  hidden APIs to stage a result. Restore only the test environment after the run.
- Record for each scenario: tester alias/date, addon version and build, WoW
  client build, locale, supported window size, client labels and roles, test
  guild/realm alias, optional addon/provider versions, actual result, and a
  reference to redacted evidence. Keep the evidence synthetic; crop or redact
  account, guild, realm, character, and other identifying details before sharing.
- Useful shared commands, where applicable: `/dibs build` for addon identity;
  `/run print(GetBuildInfo())` for client build; `/console scriptErrors 1` to
  enable Lua error display for the test session (`/console scriptErrors 0` to
  restore it if changed); `/reload` for a controlled reload. Use BugSack or
  BugGrabber only if already installed. Use DIBS Runtime Diagnostics and Guild
  synchronization status where exposed and authorized. Feature-specific
  diagnostics are listed per scenario; if a field/command is not exposed, record
  **NOT EXPOSED** rather than inferring it.

### Feature 011 — Midnight UI and Developer Sandbox

#### 011-R1 — Current-version sandbox isolation and re-entry (T063)

- **Run status:** NOT RUN.
- **Role/client count:** Two Retail clients on the disposable test guild: Client A
  is the authorized test GM/Officer; Client B is an ordinary member. Exercise the
  sandbox locally on A and observe B for any unintended guild traffic.
- **Prerequisites:** Current candidate includes the sandbox and Developer Mode;
  separate test profile with synthetic state; production provider and authority
  available for comparison. If sandbox entry is not present in the candidate,
  mark BLOCKED.
- **Procedure:** Record each client's build and baseline synthetic state. On A,
  use `/dibs dev status`, enable Developer Mode with `/dibs dev on`, and enter
  the sandbox through its supported UI. Exercise the available simulated roles,
  coordinator/provider states, and a bounded fault case; verify the persistent
  sandbox warning. Exit, reload, and confirm the production provider and actual
  role return; explicitly re-enter and verify the sandbox snapshot is retained.
  Check B before/during/after for messages or state changes. Finish with
  `/dibs dev off` and verify normal status.
- **Expected result:** Simulated authority and data remain sandbox-only; no
  production ledger, policy, coordinator, SavedVariables, guild traffic, loot
  event, or RCLootCouncil-owned state is changed. Exit/reload restores actual
  authority; sandbox data remains available only through explicit re-entry.
- **Acceptance criteria:**
  - [ ] One-client sandbox entry, warning, exit, reload, and explicit re-entry
        behave as described.
  - [ ] Both clients retain their pre-test synthetic production snapshots and
        no unintended message/loot/RCLootCouncil write is observed.
  - [ ] Simulated role/provider state is absent after exit/reload; Developer Mode
        is off at the end.
- **Synthetic evidence to collect:** Redacted before/during/after diagnostics;
  hashes or counts from the isolated synthetic test-store snapshots; sandbox
  warning and retained-snapshot screenshots; B's message/sync observation.
- **Diagnostics/commands:** `/dibs dev status`, `/dibs dev on`, `/dibs dev off`,
  `/dibs build`, `/run print(GetBuildInfo())`, `/reload`, shared Lua-error
  monitoring, and the sandbox/provider diagnostics visible in the test build.
- **Actual result / evidence reference:** ______________________________

#### 011-R2 — Dashboard, request/privacy, backup, and recovery observations (T072; N16–N18)

- **Run status:** NOT RUN.
- **Role/client count:** Two clients: authorized test GM/Officer on A and
  ordinary synthetic member on B. Use only synthetic request/history/backup
  content in an isolated test profile.
- **Prerequisites:** Candidate includes the relevant dashboard, request/report,
  and backup/recovery views. Have an optional-RCLootCouncil-absent profile and
  a separate profile with the supported integration if testing that comparison.
  Keep the original synthetic fixture untouched.
- **Procedure:** On A, inspect dashboard service state, next action, status
  ordering, and its shortcut; repeat without RCLootCouncil and do not manufacture
  a degraded state. Open a synthetic member request, review the explanation and
  "close without correction" preview, then cancel; from B, submit a synthetic
  information request and verify the response shortcut opens only B's own
  dossier. Inspect backup/export explanations and selected-backup distinctions
  on the isolated fixture; follow N18/D07–D09 only where their documented
  prerequisites are available. Do not force recovery by changing SavedVariables.
- **Expected result:** Dashboard never reports unknown or blocked recovery as
  healthy; optional RCLootCouncil absence is not a global blocker. Preview and
  cancel do not write accounting data. Player-facing navigation exposes only
  the requesting member's own information. Backup/export language distinguishes
  local copies from authoritative recovery and does not imply a checksum proves
  authenticity.
- **Acceptance criteria:**
  - [ ] N16 status and next action are truthful, navigation causes no business
        write, and the no-RCLootCouncil profile remains usable.
  - [ ] N17 preview/cancel is mutation-free and no private information for
        another character is exposed to B.
  - [ ] N18 explanations match the isolated synthetic copy; each unavailable
        action or field is recorded as NOT EXPOSED/BLOCKED, not passed.
- **Synthetic evidence to collect:** Redacted dashboard and preview screens;
  synthetic request IDs and before/after counts; member-visible own-dossier
  result; synthetic backup metadata and the exact recovery warning/result.
- **Diagnostics/commands:** Shared build/client-build and error-monitoring
  commands; DIBS dashboard/service diagnostics and authorized backup/recovery
  status where exposed; use `/dibs debug <module> 0-5` only on the isolated
  test profile if a trace is needed, and restore its prior setting afterward.
- **Actual result / evidence reference:** ______________________________

#### 011-R3 — Player History, filters, details, and combat deferral (T076)

- **Run status:** NOT RUN.
- **Role/client count:** One ordinary test-player client with synthetic history
  rows; no Officer role is required.
- **Prerequisites:** Candidate includes Player History and report-category help;
  FR and EN locale options and supported wide, medium, and narrow window sizes.
  No live history is to be loaded.
- **Procedure:** In both locales, resize across the supported sizes; visit the
  first/last page; apply and clear a matching filter and an invalid-date filter;
  inspect column/full-value tooltips; open/close details; use the report shortcut
  and inspect report-category help; switch away and back. In a safe combat
  encounter, verify only the documented non-critical refresh/navigation behavior,
  then leave combat and verify deferred refresh completes.
- **Expected result:** Primary controls, header/footer, paging, details and
  tooltips remain usable without clipping or competing scroll owners. Filters
  and route changes do not create or alter history. Combat deferral follows the
  existing protected-frame behavior and refreshes after combat.
- **Acceptance criteria:**
  - [ ] All listed filters, page boundaries, details, tooltip, help, and route
        return work at each size and in FR/EN.
  - [ ] No unauthorized evidence is visible; no unexpected write, protected
        action, taint, or Lua error occurs.
  - [ ] Any unexposed filter or unavailable combat subcase is reported
        NOT EXPOSED/BLOCKED.
- **Synthetic evidence to collect:** Invented history rows and query values;
  redacted screenshots at each size/locale; exact filter/page states and
  before/after synthetic counts; combat/deferred-refresh observation.
- **Diagnostics/commands:** `/dibs build`, `/run print(GetBuildInfo())`,
  `/console scriptErrors 1`, `/reload`, Player History/report help UI, and
  BugSack/BugGrabber if already installed.
- **Actual result / evidence reference:** ______________________________

#### 011-R4 — Concept D route-by-route responsiveness and compatibility (T079–T086)

- **Run status:** NOT RUN; BLOCKED until the approved Concept D implementation
  and its focused automated permission tests are present in the installed
  candidate.
- **Role/client count:** At least three clients in a disposable test guild:
  Player, verified Officer, and GM. Add a fourth client only for an explicitly
  authorized delegate case. Run RCLootCouncil absent, degraded, and available
  as separate isolated profiles.
- **Prerequisites:** All routes under test are implemented; current verified
  access projections and action-boundary checks are in place; old route entry
  points remain available until replacements pass. No Concept D mockup or
  automated geometry result qualifies as implementation or Retail evidence.
- **Procedure:** For each migrated route, compare the old entry and replacement
  at supported narrow/wide sizes. Exercise role-appropriate direct navigation,
  search over already-authorized projections, local pinned views/preferences,
  lazy loading, and route fallback. Re-check permissions after switching roles
  and before any action. Repeat with each provider profile, around combat entry
  and exit, and during representative synthetic raid activity. Record first
  open/reopen responsiveness, CPU timing, FPS, and memory separately under the
  same test conditions; do not stage live raid data or use a route to create
  access.
- **Expected result:** Existing routes remain until each replacement passes.
  Search/pins contain only authorized local views and preferences, re-check
  access when opened, and reveal no other character, guild, live-session, vote,
  or candidate data. Unvisited heavy views are deferred; fallbacks and combat
  guards remain functional. Core navigation remains usable without RCLootCouncil.
- **Acceptance criteria:**
  - [ ] Each route passes its focused behavior, permission, narrow/wide, and
        fallback check for every applicable role.
  - [ ] Player/Officer/GM/delegate access matches the existing verified grants;
        search/pins do not widen access or synchronize private session data.
  - [ ] Combat transitions produce no protected-action error or duplicate
        mutation; provider absence/degradation does not disable core navigation.
  - [ ] Route CPU/FPS/memory observations are recorded separately and compared
        under the same conditions; no mock result is substituted.
- **Synthetic evidence to collect:** Redacted per-role route screenshots and
  navigation outcomes; synthetic search/pin records; before/after authorization
  and state counts; provider/combat matrix; measured values plus test conditions.
- **Diagnostics/commands:** Shared build/client-build and error commands;
  authorized DIBS Runtime Diagnostics and route/service status where exposed.
  The quickstart does not specify a Retail route-profiler command; if no
  supported profiler/measurement is available, mark the performance subcase
  BLOCKED/NOT EXPOSED rather than inventing a command or claiming a pass.
- **Actual result / evidence reference:** ______________________________

### Feature 029 — Seasonal roster, rules, synchronization, and calendar

#### 029-R1 — Class/spec enrollment, request path, and Officer correction (T053)

- **Run status:** NOT RUN.
- **Role/client count:** Two clients in the synthetic test guild: Client A is a
  normal enrolling player; Client B is an authorized Officer. Use test
  characters, including an off-guild character with no class selected.
- **Prerequisites:** Candidate contains the class/spec choices and Officer
  correction view; test season has published criteria and controlled enrollment
  state. No production promotion, rank, DIBS, or ledger action is permitted.
- **Procedure:** In FR and EN, check Priest and Shaman role/spec choices,
  including that Tank is absent and Healer+Damage exposes the supported options.
  Use the off-guild synthetic character to select a class, change role, observe
  incompatible choices clear, and save/reopen. Select Heroic and verify the
  standard request path and notice; select Mythic Core and verify it is a
  request only. On B, inspect localized class/spec/requested-path display and
  exercise the supported correction form without promoting the character.
- **Expected result:** Compatible choices persist; invalid choices cannot be
  saved; localized labels are correct. Heroic does not offer Core progression.
  Mythic Core is shown as a request, never as an awarded status, guild rank, or
  automatic attendance claim. No ledger state changes.
- **Acceptance criteria:**
  - [ ] Player selection, role-change warning, save/reopen, and localization
        behave for each listed case.
  - [ ] Officer display/correction preserves the request identifier and does
        not perform an approval/promotion or ledger write.
  - [ ] An unsupported/unknown class or unavailable option fails closed and is
        recorded, not silently guessed.
- **Synthetic evidence to collect:** Test class/role/spec combinations,
  request-path labels, before/after enrollment revision and approval/ledger
  counts, and redacted Player/Officer screenshots in FR/EN.
- **Diagnostics/commands:** `/dibs build`, `/run print(GetBuildInfo())`,
  `/console scriptErrors 1`, Player enrollment and Officer roster/correction
  UI, plus authorized roster/sync diagnostics if exposed.
- **Actual result / evidence reference:** ______________________________

#### 029-R2 — Published revisions, shared drafts, timing, and Player refresh (T053)

- **Run status:** NOT RUN.
- **Role/client count:** Three upgraded Retail clients in one disposable guild:
  A is verified GM, B is verified Officer, C is a normal Player. A and B must
  have current compatible addon builds.
- **Prerequisites:** Synthetic season with editable pre-activation timing and
  existing test rules; no real roster or player content. Preserve a before
  snapshot and use only visible supported controls.
- **Procedure:** In FR/EN and narrow/wide layouts, verify the four date/hour
  controls in applicable open/review/ready states, and that active/completed/
  archived timing is locked. Edit a draft and confirm review/reason is required;
  change input or revision and verify stale confirmation is rejected without
  discarding the draft. Inspect revision detail/compare and restore as a new
  revision. Save a shared draft on A; observe it on B, create a concurrent
  update, and verify stale handling while local editors remain. Confirm a player
  does not receive draft text. Publish an approved synthetic revision, keep C's
  Player rules view open, and verify it refreshes only on publication while
  preserving an in-progress enrollment. Check the documented oversized-rules
  rejection and the old-client/profile fallback only in isolated test profiles.
- **Expected result:** Only explicit confirmed publication changes the
  published Player revision; saved drafts stay officer-only. Stale/invalid or
  oversized changes fail visibly and retain editable input. Timing, rules,
  enrollment, and ledger boundaries remain separate; no automatic catch-up is
  claimed for an offline client.
- **Acceptance criteria:**
  - [ ] Supported timing controls, locked states, review, reason, stale refusal,
        and draft retention match the expected behavior.
  - [ ] A/B sync only the authorized shared draft/revision; C cannot see draft
        content and refreshes to published content without losing form input.
  - [ ] Rules/timing/restore do not change enrollments or ledger except through
        an explicitly documented, authorized flow; no duplicate revision or
        unintended publication occurs.
- **Synthetic evidence to collect:** Synthetic revision IDs, reasons, timestamps,
  stale/concurrent outcomes, before/after published revision and enrollment/
  ledger counts, role-scoped screenshots, and per-client sync status.
- **Diagnostics/commands:** `/dibs build`, `/run print(GetBuildInfo())`,
  `/console scriptErrors 1`, `/reload`, Guild synchronization status on A/B/C,
  revision history and Player rules revision. If a diagnostic field is absent,
  record NOT EXPOSED.
- **Actual result / evidence reference:** ______________________________

#### 029-R3 — Season form, lifecycle, module gates, and two-client roster release path (T053)

- **Run status:** NOT RUN.
- **Role/client count:** Three clients: verified GM/coordinator A, authorized
  Officer B, normal Player C. Use separate disposable guild/profile variants
  for module-disabled and optional RCLootCouncil-present/absent cases.
- **Prerequisites:** A controlled synthetic season and test characters; current
  supported authorization; no live loot award or real rank/policy changes.
  Any actual activation or allocation must use only this disposable test guild.
- **Procedure:** Create/edit a draft through the four-stage season form in
  English/French; use Back/Next and verify input retention, then save explicitly.
  Confirm save creates/updates only a draft; publication, registration opening,
  activation, and allocation remain distinct explicit actions. Verify a player
  can enroll before accounting activation, an Officer can review only authorized
  requests, and activation/allocation is attributed to the authorized actor.
  Compare A/B/C state before and after bounded sync and a reconnect; inspect
  incomplete dependency status without forcing an incomplete state. In the
  separate disabled-module profile verify writes are blocked while history is
  preserved. Repeat the ordinary season path with RCLootCouncil available and
  absent.
- **Expected result:** Draft navigation is not a write; only explicit supported
  actions advance the season. Player signup, Officer review, activation and
  allocations stay within the selected season and authority. Compatible clients
  converge without duplicate allocation/ledger entries; incomplete sync does
  not activate partial state. Module disablement blocks writes without deleting
  history, and RCLootCouncil remains optional.
- **Acceptance criteria:**
  - [ ] Four-stage form and no-nested-stepper behavior pass in FR/EN and
        narrow/wide windows; only explicit final save writes a draft.
  - [ ] The Player/Officer/GM lifecycle and authority boundaries are observed
        with no cross-season mutation or duplicated allocation.
  - [ ] A/B/C converge after reconnect; incomplete sync and disabled-module
        variants remain visibly non-ready/read-only as specified.
  - [ ] RCLootCouncil presence/absence does not change Dibs authorization or
        core seasonal behavior.
- **Synthetic evidence to collect:** Synthetic season/character IDs, lifecycle
  revisions, consent/approval/activation outcomes, before/after enrollment and
  ledger counts, sync status/revision per client, module state, and redacted
  form/roster screenshots.
- **Diagnostics/commands:** `/dibs build`, `/run print(GetBuildInfo())`,
  `/console scriptErrors 1`, `/reload`, Guild synchronization status and
  authorized seasonal roster/runtime diagnostics. Do not use hidden API calls
  or edit SavedVariables to force a result.
- **Actual result / evidence reference:** ______________________________

#### 029-R4 — Calendar safe read-only behavior and blocked write gate (T079/T083)

- **Run status:** NOT RUN for read-only observation. The positive calendar
  mutation/delegation/sync acceptance remains **BLOCKED** by the documented
  request-correlated roster-freshness gap; this scenario cannot close T079.
- **Role/client count:** Two clients in the disposable test guild: verified
  GM/Officer A and normal Player B. A third explicitly delegated test client
  is needed only if a future approved freshness mechanism allows a delegation
  test.
- **Prerequisites:** Synthetic seasons with known registration bounds and
  synthetic calendar data already available through supported setup; no attempt
  to create, edit, grant, revoke, attest, or synchronize calendar changes while
  freshness is unavailable. Use no production calendar/roster data.
- **Procedure:** In FR/EN, open Season Calendar from Player and Officer
  navigation; select the same season and inspect the two months around known
  registration boundaries, actual lifecycle/time basis, day previews, overflow,
  tooltips and selected-day pages. Use the registration shortcut and verify the
  exact season destination without creating an enrollment or event. Inspect
  historical weekly schedules as read-only and separately from occurrences.
  Verify calendar editing/delegation is unavailable when the current request
  cannot be proven fresh; do not retry writes, manipulate roster state, or
  fabricate freshness through UI/API calls.
- **Expected result:** Read-only calendar displays only supported local
  synthetic data, correct status/time basis and exact season navigation. No
  calendar, enrollment, roster, or ledger write occurs. Stale/unavailable/
  ambiguous freshness remains visibly unavailable and fail-closed.
- **Acceptance criteria:**
  - [ ] Read-only rendering, FR/EN navigation, boundary dates, and no-write
        behavior are observed on both clients.
  - [ ] No calendar editor, grant/revocation, attestation, or remote mutation is
        reported as passing while freshness remains unverifiable.
  - [ ] T079's positive edit/delegation/sync cases remain explicitly BLOCKED
        until an approved verifiable freshness contract exists and a real
        two-client run is completed.
- **Synthetic evidence to collect:** Synthetic season/date identifiers,
  redacted Player/Officer month and destination screenshots, visible time-basis/
  unavailable status, and before/after calendar/enrollment/ledger counts.
- **Diagnostics/commands:** `/dibs build`, `/run print(GetBuildInfo())`,
  `/console scriptErrors 1`, calendar/roster status and Guild synchronization
  diagnostics where exposed. `ROSTER_FRESHNESS_UNAVAILABLE` in automated tests
  is simulation evidence only, not a Retail observation.
- **Actual result / evidence reference:** ______________________________

### Feature 030 — Categorized UI sub-tabs

#### 030-R1 — Five routes, role navigation, locale, and responsive layout (T022/N23/N26)

- **Run status:** NOT RUN.
- **Role/client count:** Two clients on the disposable test guild: normal Player
  A and authorized Officer/GM B. Use test drafts and data; no real corrections,
  announcements, promotions, or accounting writes.
- **Prerequisites:** Candidate includes the five nested-tab routes and updated
  Officer route grouping. English and French clients/locales and supported
  narrow/wide window sizes are available.
- **Procedure:** On A, inspect Player Raid Roster and My Dibs sub-tabs; on B,
  inspect Officer Seasonal Roster, Loot Eligibility, and Announcements. Repeat
  each applicable route in FR/EN at narrow/wide sizes. Enter an unfinished
  synthetic draft, switch categories, return, and verify state. Scroll category
  content and verify the tab bar remains reachable. Check empty, unavailable,
  disabled, and unauthorized views. Confirm a configured seasonal workspace
  has one Seasons entry; verify same-season Player/Officer shortcuts and
  Revision History return links. With empty/disabled workspace, check legacy
  fallbacks. Verify Guild Rules versus Guild Setup route headings. Use only
  explicit preview/confirmation controls for any synthetic action; changing a
  tab must not submit, publish, correct, or announce.
- **Expected result:** All five tab groups are legible, correctly localized and
  usable at both sizes; unsaved values and route/season context persist.
  Role/permission behavior is unchanged, no duplicate season entry appears,
  historic routes remain available in their defined cases, and navigation alone
  causes no write.
- **Acceptance criteria:**
  - [ ] Every applicable route passes FR/EN narrow/wide layout and tab-scroll
        checks; screenshots are captured for the updated guides.
  - [ ] Unsaved data survives tab changes and unauthorized/disabled/empty states
        are correct.
  - [ ] Route grouping, same-season shortcuts and legacy fallbacks are correct;
        no mutation occurs from navigation.
- **Synthetic evidence to collect:** Redacted screenshot set for all five routes,
  locales, widths and role states; invented draft values before/after switching;
  visible route destinations and synthetic before/after action counts.
- **Diagnostics/commands:** `/dibs build`, `/run print(GetBuildInfo())`,
  `/console scriptErrors 1`, `/reload`, Player/Officer navigation and runtime
  access diagnostics where exposed. Use the existing Retail campaign's N23/N26
  observations as trace references, not as evidence for this run.
- **Actual result / evidence reference:** ______________________________

### Feature 031 — LibRichTextEditor-1.0

#### 031-R1 — Editing, preview, formatting, and localization

- **Run status:** NOT RUN.
- **Role/client count:** One Retail client using the isolated demo addon and
  synthetic documents; repeat the appropriate Dibs editor view only with
  invented text.
- **Prerequisites:** Candidate contains the documented editor/viewer and its
  standalone demo; supported English/French locales. Do not install an
  unapproved library or patch a third-party provider.
- **Procedure:** Test ASCII, accented text, emoji, multiline selection, and IME
  input; exercise keyboard/mouse selection and formatting commands. Verify
  existing `**`/`***` delimiters spanning paragraph lines in preview; place the
  caret mid-line and apply heading/list buttons. Check ordered/nested list
  numbering and restart behavior; exercise Color palette placement at screen
  edges, swatch/Close/Escape dismissal, Custom picker dragging, and applying a
  custom color to a selection and caret. Check copy/paste via native EditBox,
  source escaping, scrolling, resize, supported font loading/fallback, and
  FR/EN plus English fallback. Do not expect true inline WYSIWYG editing.
- **Expected result:** Supported source edits and preview remain consistent;
  selection/caret formatting, palette and picker stay usable on-screen; native
  text input behavior is preserved. Unsupported style is explicitly disclosed;
  no WYSIWYG claim is made.
- **Acceptance criteria:**
  - [ ] Each listed input, formatting, list, color, clipboard, font, resize,
        scroll and locale observation matches the documented supported grammar.
  - [ ] Unsupported styling remains disclosed and no text is silently lost,
        corrupted, or presented as WYSIWYG.
  - [ ] Any native behavior that cannot be observed is marked BLOCKED/NOT
        EXPOSED, not inferred from Fengari or a mock.
- **Synthetic evidence to collect:** Invented plain-text test strings and
  before/after source/preview excerpts; redacted palette/picker/locale screenshots;
  observed caret/selection and numbering cases; no real links or player content.
- **Diagnostics/commands:** `/dibs build`, `/run print(GetBuildInfo())`,
  `/console scriptErrors 1`, `/reload`, native EditBox/FontString visual result,
  and BugSack/BugGrabber if already installed. No feature-specific Retail
  command is documented.
- **Actual result / evidence reference:** ______________________________

#### 031-R2 — Verified references and Dibs publish boundary

- **Run status:** NOT RUN.
- **Role/client count:** Two clients in the disposable test guild: authorized
  GM/Officer A editing synthetic rules and ordinary Player B viewing published
  text.
- **Prerequisites:** Dibs RichText integration is present; season rules and
  revision history contain only test text. Use only documented supported
  item/spell/quest/player identifiers and local copy-only URLs.
- **Procedure:** Insert a supported item, spell, quest, and name-realm player
  reference; inspect display, tooltips, URL copy behavior, and Shift-click
  insertion where implemented. Try unsupported textures, atlases, raid markers,
  role icons, and class-color references and confirm they remain inert or
  unsupported. In A's editor, type and preview a synthetic rules change; navigate
  away/back and verify B sees no update until the existing explicit save/
  publication boundary is used. Publish only through the supported confirmation,
  then confirm B sees the same source and new published revision. Never click
  external URLs or use a live loot/reference record.
- **Expected result:** Only allowlisted identifiers behave as documented;
  arbitrary/unsupported links remain inert. Local typing/preview does not
  persist or update Player rules; explicit publication updates the published
  revision once, with no direct persistence or additional ledger effect.
- **Acceptance criteria:**
  - [ ] Supported references render safely and unsupported references are inert;
        URL behavior is copy-only and does not navigate externally.
  - [ ] Before publication, B remains on the last published text; after explicit
        publication, B sees the new revision and same source.
  - [ ] No extra save, announcement, ledger transaction, or mutation results
        from typing, preview, navigation, or reference display.
- **Synthetic evidence to collect:** Invented reference IDs/text, redacted
  tooltips and source/preview, A/B revision numbers, and before/after synthetic
  history/ledger counts.
- **Diagnostics/commands:** `/dibs build`, `/run print(GetBuildInfo())`,
  `/console scriptErrors 1`, `/reload`, revision/publish status and Guild
  synchronization diagnostics if exposed.
- **Actual result / evidence reference:** ______________________________

#### 031-R3 — Combat safety, widget lifecycle, and optional-provider compatibility

- **Run status:** NOT RUN.
- **Role/client count:** One Retail test client; run isolated profiles
  sequentially for the clean standalone demo without RCLootCouncil and for the
  documented newer LibStub/AceGUI provider combination. Use no live session.
- **Prerequisites:** Isolated addon installation with approved dependencies;
  a safe test location for combat entry/exit. If a provider version is not
  available or approved, mark that profile BLOCKED rather than adding it.
- **Procedure:** Open/close, release/reacquire, and pool multiple editor/viewer
  widgets; resize at multiple UI scales; check FontString font loading/fallback,
  scrolling and layout. Open the color picker near screen edges and dismiss it
  by swatch, Close, and Escape; verify strata returns to normal. Enter/leave
  combat while preview work and widgets are open; verify protected-frame behavior
  and deferred non-critical work. Repeat in the isolated no-RCLootCouncil and
  optional-provider profiles.
- **Expected result:** No stale document/selection/color state leaks across
  pooled widgets; palette stays on-screen and restores strata; widgets remain
  usable or defer non-critical preview work safely during combat. Standalone
  behavior does not require RCLootCouncil and optional-provider fallback remains
  functional.
- **Acceptance criteria:**
  - [ ] Repeated lifecycle and resizing reveal no state leakage, visual
        corruption, or protected-frame/taint error.
  - [ ] Combat entry/exit preserves safety and deferred behavior.
  - [ ] Both approved provider profiles pass; unavailable or unapproved profiles
        remain BLOCKED, not silently omitted.
- **Synthetic evidence to collect:** Redacted screenshots at tested scales,
  widget open/release/reacquire counts, synthetic text/color state before/after,
  provider versions and error count.
- **Diagnostics/commands:** `/dibs build`, `/run print(GetBuildInfo())`,
  `/console scriptErrors 1`, `/reload`, BugSack/BugGrabber if already installed,
  and UI error/protected-action messages. No library-specific diagnostic
  command is documented.
- **Actual result / evidence reference:** ______________________________

## Supplemental Gate Result

The scenarios above are independent additions to the original critical gate.
Record each actual status; an unrun, blocked, or simulated-only case is not a
pass. In particular, the Feature 029 calendar write/delegation gate and Feature
011 Concept D route gate cannot be closed until their stated prerequisites and
actual Retail observations are complete.

| Scenario | Status (NOT RUN / PASS / FAIL / BLOCKED / NOT TESTABLE THROUGH UI) | Tester/date | Evidence reference |
| --- | --- | --- | --- |
| 011-R1 | NOT RUN |  |  |
| 011-R2 | NOT RUN |  |  |
| 011-R3 | NOT RUN |  |  |
| 011-R4 | NOT RUN |  |  |
| 029-R1 | NOT RUN |  |  |
| 029-R2 | NOT RUN |  |  |
| 029-R3 | NOT RUN |  |  |
| 029-R4 | NOT RUN |  |  |
| 030-R1 | NOT RUN |  |  |
| 031-R1 | NOT RUN |  |  |
| 031-R2 | NOT RUN |  |  |
| 031-R3 | NOT RUN |  |  |

**Supplemental gate result:** [ ] PASS  [ ] FAIL  [ ] BLOCKED

## Critical Gate

The addon may proceed beyond manual validation only when every item below is PASS. Any FAIL blocks progression; any BLOCKED or NOT TESTABLE critical item means the gate is not passed.

- [ ] Clean initialization passes (Test 1).
- [ ] Reload and idempotency pass (Test 2).
- [ ] Non-GM authority isolation passes (Test 3).
- [ ] Legacy data cannot bypass reconciliation and historical balances/history remain unchanged (Test 6; applicable reconciliation checks in Test 7).
- [ ] Two-client synchronization passes without duplicate ledger commits (Test 5).
- [ ] Wizard and SetupAssistant verdicts agree under a blocking condition (Test 10).
- [ ] No new unexpected Lua errors occur (Test 13).

**Gate result:** [ ] PASS  [ ] FAIL  [ ] BLOCKED

**Tester / date:** ______________________________    **Build:** ______________________________
