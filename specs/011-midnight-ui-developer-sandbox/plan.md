# Implementation Plan: Midnight UI and Safe Developer Sandbox

**Branch**: `011-midnight-ui-developer-sandbox` | **Date**: 2026-09-13 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/011-midnight-ui-developer-sandbox/spec.md`

## Summary

Deliver a Dibs-owned Midnight UI foundation and an explicitly entered, provider-isolated
developer sandbox. The approved 2026-12-09 architecture decision selects Concept D's
modular, responsive, role-adaptive shell with a central workspace and persistent,
collapsible contextual inspector; Concept C contributes global search and pinned views
only. Reuse shared Midnight components and progressively migrate routes after each
replacement is verified. Reuse existing AceGUI controllers, AceConfig projection,
MSA-DropDownMenu, LibSharedMedia, and LibWindow boundaries. Add local presentation
adapters and a versioned developer store without changing production ledger, permissions,
governance, coordinator, SyncV2, RCLootCouncil evidence, or combat-safety semantics.

## Technical Context

**Language/Version**: Lua 5.1-compatible World of Warcraft Retail addon runtime.

**Primary Dependencies**: WoW Retail API; AceAddon-3.0, AceConfig-3.0, AceGUI-3.0,
AceEvent-3.0, AceHook-3.0, LibSharedMedia-3.0, LibWindow-1.1,
MSA-DropDownMenu-1.0, LibDialog-1.0, and optional external UI presentation probes.

**Storage**: Existing versioned `RCLootCouncil_dibsDB` for production; separate,
versioned developer root such as `RCLootCouncilDibsDevDB` for sandbox data; local
presentation profile, non-authoritative pinned-view and inspector-collapse preferences,
and window-position state only. Contextual/domain records are not copied into presentation
preferences.

**Testing**: Fengari Lua harness through `tests/run.lua`, focused unit/contract/integration
fixtures, static `git diff --check`, and manual one/two-client Retail validation.

**Target Platform**: World of Warcraft Retail client, standalone and with optional
RCLootCouncil or external UI environments absent, late-loaded, degraded, or unsupported.

**Project Type**: Single modular World of Warcraft addon with Dibs-owned UI controllers,
optional integration adapters, and deterministic test doubles.

**Performance Goals**: Coalesce bursts of UI invalidations into one bounded refresh;
avoid full-screen rebuilds on every event; defer heavy route content until selected;
keep global search, inspector projections, sandbox scenarios, and list projections
bounded for normal guild and reconciliation sizes; release inactive route context and
avoid unbounded timers, buffers, or addon traffic. Compare Retail UI CPU timings, FPS,
and addon memory separately under comparable conditions; do not infer FPS or memory
gains from mocks, timing counters, or global heap deltas.

**Constraints**: No protected automation; no production authority from Developer Mode;
no sandbox-to-production write path; no production SavedVariables migration; no
RCLootCouncil source/history/candidate/vote writes; no SyncV2/governance/ledger changes;
combat-sensitive UI remains deferred through B08 readiness and post-combat paths.
Role-adaptive routes and inspector context use existing verified permissions, including
only the exact scope of an authorized delegate; presentation cannot grant access.
Search, pinned views, and inspector-collapse state remain in permitted projections and
local presentation state. Optional RCLootCouncil remains optional, and the shared B12
Midnight shell has no per-page theme exception.

**Scale/Scope**: Seven original B11 batches plus the approved cross-cutting Concept D
architecture follow-on, across existing player, Officer/GM, request, eligibility, history
reconciliation, and diagnostic windows; guild-scale data with bounded tables and local
sandbox scenarios.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

- **WoW API and combat safety**: PASS. UI creation, movement, visibility, refresh, and
  protected controls preserve existing B08 deferral and readiness checks.
- **Authority and trust**: PASS. Production GM/Officer authority remains verified by
  existing services; sandbox roles are provider-scoped and cannot authorize production.
- **Ledger and Dibs semantics**: PASS. B11 reads/projections only; no balance, season,
  allocation, transaction, or award-cost semantics change.
- **RCLootCouncil ownership**: PASS. RC remains optional and owns history, candidates,
  votes, sessions, and awards; B11 consumes normalized state only.
- **Persistence and synchronization**: PASS. Production SavedVariables and SyncV2 remain
  unchanged; sandbox and presentation data are local, separate, versioned, and unsynced.
- **Privacy and public repository quality**: PASS. Player/officer scopes remain enforced;
  no private identifiers or logs are added to planning artifacts.

No constitution violations are identified. Planning may proceed.

## Project Structure

### Documentation (this feature)

```text
specs/[###-feature]/
├── plan.md              # This file ($speckit-plan command output)
├── research.md          # Phase 0 output ($speckit-plan command)
├── data-model.md        # Phase 1 output ($speckit-plan command)
├── quickstart.md        # Phase 1 output ($speckit-plan command)
├── contracts/           # Phase 1 output ($speckit-plan command)
└── tasks.md             # Phase 2 output ($speckit-tasks command - NOT created by $speckit-plan)
```

### Source Code (repository root)
```text
src/
├── Core.lua                         composition, SavedVariables, slash routing
├── modules/
│   ├── ProtectedActions.lua          production mutation boundary
│   ├── Permissions.lua               verified production authority
│   ├── Readiness.lua                 combat/integration readiness
│   └── ...                           existing domain and distributed modules
├── integrations/
│   ├── DeveloperMode.lua             local developer gate and commands
│   ├── RCLootCouncil.lua             normalized capability/history state
│   ├── RCLootCouncilOptions.lua      simple options projection
│   └── ...                           optional adapters/media
└── ui/
    ├── AceGUI.lua                    Dibs-owned component/window adapter
    ├── PlayerUI.lua                  player projections
    ├── OfficerUI.lua                 grouped dashboard/workflows
    ├── LogsUI.lua                    history/reconciliation projections
    ├── DataUI.lua                    data/persistence presentation
    └── ...                           diagnostics and shared Midnight components

tests/
├── unit/                            tokens, adapters, refresh, sandbox state
├── contract/                         provider, authority, combat, UI contracts
└── integration/                      sandbox isolation and workflow projections
```

**Structure Decision**: Extend the existing single-addon modular structure. New B11
services remain adjacent to the current DeveloperMode, UI, persistence, readiness, and
integration boundaries. Compose routes from the existing shared Midnight primitives;
do not replace the UI wholesale or introduce a second widget framework. Migrate
incrementally, keeping each current route target active until its replacement passes
focused automated checks and the required narrow/wide Retail check. Tests use the
existing loader and deterministic doubles; no new application or storage project is
introduced.

## Delivery Phases

### Phase 0: Research and boundary contracts

Complete the decisions recorded in [research.md](research.md), document entity ownership
in [data-model.md](data-model.md), and treat [contracts/midnight-ui-sandbox.md](contracts/midnight-ui-sandbox.md)
as the provider, command, UI projection, reconciliation, and refresh boundary.

### Phase 1: Midnight foundation and local persistence

Add shared Midnight tokens/components, modular navigation, the central workspace and
collapsible adaptive inspector, optional presentation probes, native media fallback,
LibWindow restoration, local presentation persistence including the built-in palette and
inspector-collapse choices, and dirty/coalesced refresh behavior. Keep AceConfig simple
and route complex views through Dibs-owned components.

### Phase 2: Provider-isolated sandbox

Add the separate versioned developer store, lifecycle state machine, provider selection,
clone/refresh/reset/exit operations, role/coordinator simulation, scenario fixtures,
fault injection, persistent warning, reload cleanup, and fail-closed mixed-provider guards.
Update DeveloperMode command routing without changing production permission services.

### Phase 3: Player and Officer/GM projections

Rework PlayerUI and OfficerUI information architecture around My Dibs, Requests, History,
Dashboard, grouped administrative workflows, normalized status summaries, privacy scopes,
and secondary context-menu actions. Preserve all existing mutation delegation.

### Phase 4: Request, eligibility, and reconciliation workflows

Apply progressive disclosure to requests/Pre-Dibs/eligibility. Project RCLootCouncil
history through Search -> Review -> Confirm/Reject -> Complete using existing protected
confirmation and immutable evidence contracts.

### Phase 5: Responsive/accessibility verification

Define supported dimensions, column/row sizing, tooltips, semantic states, high-contrast
Midnight adjustments, scroll ownership, long-content behavior, and combat deferral checks.
Run focused tests, full regression, and one/two-client Retail validation. Record UI CPU
timings, FPS, and memory separately, including repeated route/inspector use; hold all
performance claims and route cutovers to the documented Retail evidence gates.

### Phase 6: Release traceability

Confirm no production migration or protocol change, update developer/operator documentation
as needed, record a dated changelog entry, increment addon version only at implementation
release, and retain the B00-B10 regression baseline.

## Complexity Tracking

No constitution violations or complexity exceptions are required. The separate sandbox
provider/store is a deliberate safety boundary, not a new application or authority
system; it prevents production/sandbox mixing and keeps all existing production services
unchanged.

## Post-Design Constitution Check

- **WoW API and combat safety**: PASS. The contract requires existing protected-frame
  deferral and does not introduce automation.
- **Authority and trust**: PASS. Simulated roles are valid only for sandbox projections;
  production protected actions reject simulated authority and mixed providers.
- **Ledger, governance, and synchronization**: PASS. No B11 contract writes ledger,
  governance, coordinator, recovery, or SyncV2 state.
- **RCLootCouncil ownership**: PASS. Reconciliation confirmation delegates to existing
  protected services and never writes RC history, candidates, votes, or sessions.
- **Persistence and privacy**: PASS. Production and developer roots are separate and
  versioned; local presentation state is not synchronized; role-scoped projections remain.
- **Release quality**: PASS. Quickstart includes automated, Retail, isolation, and
  regression gates; implementation will require documentation and changelog/version work.

## Approved consolidation implementation — 2026-11-16

Use the existing dashboard/shared Midnight controls for P01–P09/P11/P13–P15 of the approved proposal. First repair search fixtures and add discriminating dashboard/decision tests. Then extract the dashboard renderer to `src/ui/OfficerDashboard.lua`, loaded immediately before OfficerUI and passed an authorized read-only projection; retain the OfficerUI facade and profiler phases. Show service state and contextual navigation actions first, then activity and statistics. Reuse persistence status, existing delivery ACKs and current backup scope controls without polling full readiness or adding another writer. Extend FR/EN strings and the existing Retail campaign. Canonical recovery work remains in Feature 026 and external recovery in Feature 007; their gates and dependencies are not closed by presentation changes.

## 0.9.0 continuation — Player History and report help — 2026-11-18

Continue US3/US7 within the authorized roadmap. History already reads bounded
20-row pages; mount it directly in the shared Midnight table page, with heading
and filters in the header, column headings outside the sole scrolling viewport,
and the shared pagination footer. Preserve own-player scope, filters, row detail,
context menu and the existing report shortcut. Use localized column/detail text
and attach contextual help to all History columns and the report-category column.
Keep report creation/review composition and domain services unchanged. Cover page
boundaries, filter reset/empty/error states, detail/report navigation, FR/EN and
width budgets with focused regressions. Visual/combat checks remain Retail work;
this slice does not complete other routes or approve unspecified business rules.

## Approved Concept D architecture — implementation sequence — 2026-12-09

The user selected Concept D as the shared architecture direction for Feature 011.
Concept D's prototype is a structural reference only; reuse its modular route
composition and responsive/role-adaptive principles inside the existing B12
Midnight shell. Concept C contributes global search and pinned views, not a second
shell or visual language. Neither prototype's synthetic data or sample business
actions become requirements. Begin from the existing
[UI normalization audit](../../docs/audits/DIBS_UI_Design_System_Normalization.md)
as a route/primitive inventory, not a global completion claim; preserve lifecycle and
widget-ownership lessons in the
[B11 UI-004 evidence](../../docs/audits/B11_Retail_UI_004_Runtime_Evidence.md)
and keep the pending Retail gate in
[B12 release evidence](../../docs/audits/B12_Release_UI_Hardening_Evidence.md).

Implementation dependencies are:

1. Capture the existing route destinations and verified Player/Officer/GM/delegate
   access scopes, then collect live Retail UI CPU timing and FPS observations under
   comparable conditions before B11h test or implementation work begins. Record addon
   memory separately. The static inventory is preparatory evidence only; it does not
   complete T077 or unblock T078 and its dependent tasks. Work outside this dependency
   chain may proceed only when its existing prerequisites are satisfied.
2. Extend the shared Midnight shell and reusable component boundary for supported
   narrow/wide layouts, including modular navigation, the central workspace, and the
   persistent collapsible contextual inspector. Preserve existing route entry points
   as working bridges. Defer heavy route content until selected and keep the existing
   combat/readiness gates.
3. Apply existing verified authorization to route visibility and direct route entry
   before adding search. A delegate receives only the explicitly granted existing
   scope; no role inheritance or new permission is introduced.
4. Add bounded global search over already-authorized projections, then local pinned
   views and remembered display preferences, including the inspector's collapse state.
   Revalidate access on every search result, pin, and inspector context change; persist
   no authoritative records.
5. Migrate routes incrementally from the current route inventory, leaving each old
   target in place until its replacement passes that route's focused tests and
   required narrow/wide Retail check. No task dependent on T077 may proceed while its
   live baseline measurements are pending; a failed or unverified route remains on the
   existing path.
6. Verify optional-RCLootCouncil and standalone behavior, then run the integrated
   narrow/wide, role, combat, and performance matrix. Record UI CPU timing, FPS, and
   memory observations separately and make no gain claim without comparable Retail
   evidence. No absolute memory/latency target is established by this decision; record
   that as an open threshold decision rather than inventing a budget.

The ordered work and acceptance gates are tracked as open tasks
[T077–T087](tasks.md). T077 remains open until its live Retail baseline timing/FPS
observations are collected; the recorded static route/access inventory is useful
preparatory evidence but does not complete the task. T078 and every task dependent on
it remain blocked until T077 is complete. Other Feature 011 work may proceed only when
it is outside this dependency chain and its existing prerequisites are satisfied. No
implementation or Retail task is complete from this documentation update.
