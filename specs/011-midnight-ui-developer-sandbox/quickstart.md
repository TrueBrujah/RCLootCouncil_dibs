# Quickstart: Midnight UI and Safe Developer Sandbox

## Prerequisites

- Repository root is the current directory.
- Node.js/npm and Fengari are available through `npx.cmd`.
- PowerShell is available.
- For Retail checks, a development WoW client with the addon installed and optional
  RCLootCouncil, LibSharedMedia, LibWindow, and supported external UI environments as
  available.

## Automated verification

0.9.0 continuation (2026-11-18), T073–T075: **177 passed / 0 failed across
12 suites** on each of Lua 5.4.6, Fengari and native Lua 5.1.5 under WSL.
The ten-suite slice (138 tests) covers Player UI, responsive UI, problem reporting,
unified history search, Player actions, combat refresh, history filters, help
content, Ace3 options and Officer dashboard; Automatic Dibs and seasonal roster
completion add 39 tests. The strengthened Player suite was rerun on all three
runtimes (29/29). Both new shared-History cases failed before implementation.
Rendered column width/help checks cover 1000/700/450/320 px in FR/EN; these
are simulated geometry checks. Lua 5.1 compilation passes for all 112 source
files and addon preflight verifies 121 files. Whitespace checks pass; existing
dynamic Dibs field and `@doc` IDE diagnostics remain. No vendor changes.
Documentation Check passes: 29 concepts, zero errors, ten inherited warnings;
generated files remain current.

The Windows 5.1 discovery script initially reported SKIPPED. Native validation
then used Ubuntu's `lua5.1` 5.1.5-9build2 package, extracted without installation
under WSL at `/tmp/dibs-lua51-validation-20261118.0z8UHD/runtime/usr/bin/`.
Compile all files under `src/` with `luac5.1 -p`; run the existing `tests/run.lua`
with explicit `DIBS_TEST_FILES` (Windows discovery is unsuitable under WSL).
This replaces the initial skipped check; it does not validate WoW runtime.

T076 remains **NON TESTÉ**: in Retail, resize Player History at wide/medium/narrow
widths, switch pages through first/last boundaries, apply/clear matching and
invalid-date filters, inspect column and full-value tooltips, open/close details,
follow the report shortcut, inspect report-category help, and switch away/back.
Check FR/EN, empty state, viewport/header/footer bounds with details expanded,
and existing combat deferral. The minimal preset and remaining routes are not
completed by this slice.

Approved consolidation (2026-11-16): the targeted UI/security/recovery slice passes
334/334 across 31 suites under Fengari, native Lua 5.4.6 and native Lua 5.1.5;
112 source files compile under Lua 5.1 and the addon load graph verifies 121 files.
New checks cover truthful dashboard states, service-before-statistics order,
localized no-correction/reply actions and retained authority boundaries. Native
5.1 validation also caught and fixed nil formatting in historical enrollment UI.
These are targeted results, not the full suite below. Retail N16–N18 and the
existing combat/layout/privacy scenarios remain NON TESTÉ.

Run the full Lua suite from the repository root:

```powershell
$files = Get-ChildItem tests -Recurse -File -Filter "*_spec.lua" |
  Sort-Object FullName |
  ForEach-Object { $_.FullName.Replace((Get-Location).Path + "\", "").Replace("\", "/") }
$env:DIBS_TEST_FILES = ($files -join ";")
npx.cmd --yes fengari tests/run.lua
git diff --check
```

Expected result: the existing repository baseline passes, with any known pre-B11 baseline
failure recorded separately from B11 results. B11 tests must identify their own failures
rather than weakening existing production tests.

## Focused B11 automated scenarios

1. Load without RCLootCouncil and without LibStub; verify native Midnight fallback and
   standalone Dibs operation.
2. In Player Preferences, choose each built-in color palette; verify the Player window
   recolors after selection and that the setting remains character-local.
3. Verify Developer Mode is disabled by default; `/dibs dev on`, `/dibs dev status`, and
   `/dibs dev off` change only local developer state.
4. Clone production data into the separate sandbox store, enter with PLAYER, OFFICER, and
   GUILD_MASTER simulations, and assert production ledger, policy, coordinator, recovery,
   and SavedVariables snapshots remain byte-equivalent.
5. Attempt provider mixing, invalid schema, future schema, malformed clone, and sandbox
   mutation after exit; verify fail-closed results and unchanged production state.
6. Reload after sandbox activity; verify production provider and real authority are active,
   simulated authority is absent, and sandbox data is still available for explicit re-entry.
7. Exercise all required scenarios and assert no addon messages, fake global events, live
   loot events, or RCLootCouncil history/evidence writes are emitted.
8. Build player and officer projections for empty, degraded, blocked, large, and normal
   states; verify role-scoped visibility, readable primary status, and secondary menus.
9. Search, review, confirm, reject, stale, and ambiguous reconciliation candidates; verify
   the existing protected service path and immutable evidence behavior.
10. Invalidate a window repeatedly and assert one coalesced refresh; enter combat during
   creation/refresh and verify the existing post-combat deferral.
11. Render long labels and tables at minimum, typical, and wide sizes; assert no overlap,
    clipped primary controls, or competing scroll owners through the UI fixture model.

Relevant design details are in [data-model.md](data-model.md) and
[contracts/midnight-ui-sandbox.md](contracts/midnight-ui-sandbox.md).

## Retail validation

1. Open the player and Officer windows with no external UI environment and confirm the
   complete native Midnight presentation.
2. Repeat with each available supported UI environment. Confirm only presentation hints
   change and disable/throw the adapter to verify native fallback.
3. Move and scale windows, choose a color palette, reload, and confirm the selection and
   LibWindow restoration persist without any guild-policy or sync changes.
4. Enable Developer Mode, enter the sandbox, select simulated role/coordinator states,
   exercise fault scenarios, and confirm the persistent warning identifies sandbox mode.
5. Exit and reload. Confirm production provider, real GM/Officer authority, and production
   ledger are restored; re-enter explicitly to recover the retained sandbox snapshot.
6. As a normal player, verify Officer/Developer/Debug navigation and private diagnostics
   remain hidden. As an Officer/GM, verify grouped dashboard access and action boundaries.
7. Test combat lockdown while opening, moving, refreshing, and closing windows; confirm
   existing B08 deferral and post-combat retry behavior.
8. Exercise Search -> Review -> Confirm/Reject -> Complete with real bounded RC history;
   confirm no RCLootCouncil history writes and no changed B09 evidence semantics.

## Approved Concept D validation gates — pending implementation

The approved Concept D shell and Concept C search/pinned-view ideas are documented
in Feature 011 and the [shared B12 design rules](../../docs/developer/b12-ui-design-rules.md).
The [Concept D](../../reports/design/uiux-nextgen/concepts/concept-d-adaptive-contextual/mockups/dashboard.html)
and [Concept C](../../reports/design/uiux-nextgen/mockups/concept-c/dashboard.html)
prototypes are synthetic design references only. This section records future
acceptance checks; it is not evidence that the architecture is implemented.

### Automated checks to add/run

- Exercise navigation and direct route requests as Player, verified Officer, GM,
  authorized delegate, and unknown/unavailable authority. Assert that delegate routes
  remain within the current verified grant and unauthorized routes/results fail closed.
- Verify global search returns bounded matches only from the active actor's existing
  projections, including zero results from other characters/guilds or live raid-session
  candidates/votes. Confirm that search does not cause a full-window rebuild for every
  keystroke.
- Verify pinned-view and display-preference choices survive refresh/reopen for the same
  character, contain no copied authoritative records, and are re-authorized each time
  they are opened.
- Assert that unvisited heavy route content is not initialized until selected, and that
  repeated invalidations remain coalesced with existing combat deferral.
- Use the existing simulated layout widths of 1000/700/450/320 px where applicable,
  plus the supported narrow and wide window bounds, to assert no overlap, clipped
  primary action, inaccessible navigation, or competing scroll owner.
- Exercise the core shell with RCLootCouncil absent, late, degraded, unsupported, and
  available; assert normalized fallback and zero RCLootCouncil-owned writes.

### Retail checks before route cutover

- On the same installed candidate, run each replacement route at supported narrow and
  wide window sizes. Observe layout, footer, navigation, list/panel behavior, tooltips,
  route switching, and primary-action reachability. Repeat for each applicable role.
- Confirm each existing route entry continues to work until its replacement has passed
  both focused automated tests and its narrow/wide Retail check. A failed check blocks
  that route's cutover; keep the prior route available.
- Repeat shell and unrelated route checks with RCLootCouncil absent and available.
  Verify that role access comes from current verified services, not the visible route,
  pinned view, search result, or remembered preference.
- In comparable representative raid conditions, record first-open/reopen UI CPU
  timings and FPS separately, along with relevant memory observations. Follow the
  [UI performance procedure](../028-ui-performance/quickstart.md); do not infer FPS
  or retained-memory changes from mocks or timing counters.
- Enter combat around route loading, search refresh, navigation, window movement, and
  protected actions. Confirm the existing readiness and post-combat deferral paths
  remain authoritative.

No new automated or Retail evidence is claimed here. T077–T086 and the applicable
Retail checks remain open.

## Current validation status

Maintainer report (2026-10-01): one-client and two-client Retail validation is complete
for UI fallback, combat safety, provider restoration, player privacy, Officer authority,
and reconciliation. The sandbox lifecycle has not been retested since v0.6.x; repeat
the sandbox isolation and re-entry checks on the current build before closing T063.

## Release gates

- All automated tests pass or known baseline failures are documented.
- No production SavedVariables migration is required for appearance or sandbox state.
- Sandbox isolation and provider fail-closed tests pass at 100%.
- No protected UI or production accounting operation is bypassed in combat or sandbox mode.
- B00-B10 regression, one-client Retail, and two-client authority/sync checks remain green.
