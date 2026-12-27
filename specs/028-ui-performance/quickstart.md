# Quickstart: UI Performance Validation

## Periodic navigation continuation — 2026-11-19

T204–T206: **145 passed / 0 failed across nine suites on each of Lua 5.4.6,
native Lua 5.1.5 (WSL) and Fengari**. The navigation suite was strengthened and
rerun separately on all three (15/15). Both new cases failed before implementation.
Covered suites: `guided_setup_navigation_access`, `installation_wizard`,
`setup_live_refresh`, `guided_setup_wizard`, `guided_setup_officer_navigation`,
`b11_player_ui`, `seasonal_roster_guild_language`, `turnkey_guided_setup_contract`
and `b11_refresh_combat` (existing `_spec.lua` files).

Navigation skips `Sync.CanEnforceV2`, `Sync.IsSyncBehind` and diagnostic actor
snapshots; the full Installation status still executes them. Full/compact route
decisions match across seven foundation/legacy/authority scenarios and GM/member
actors, with unchanged DB content. Rank publication drift/restoration remains
immediate. Existing live-refresh tests retain visible-only polling, throttling,
form preservation, remote unlock/relock and shell-release behavior. No cache or
polling-interval change was added. Baseline/source checks and rank hashes remain;
the whole navigation cost is not claimed constant or eliminated.

Lua 5.1 compilation: **112/112 sources**; addon preflight: **121 files**.
Documentation Generate/Check passes (29 concepts, zero errors, ten inherited
warnings); four generated files update source-location metadata. Whitespace
passes. Existing IDE dynamic-field/annotation/return-count diagnostics remain.
Native 5.1 uses the temporary extracted Ubuntu runtime recorded in the B11
[quickstart](../011-midnight-ui-developer-sandbox/quickstart.md).

T207 remains **PENDING RETAIL**: compare idle visible Player polling before/after
with otherwise identical conditions, then exercise remote setup completion,
module changes, rank publication drift, recovery/handoff, in-progress forms,
hidden/reopened windows and combat deferral. Record CPU separately from FPS and
GC-sensitive memory changes. Startup recovery and historical report costs remain
separate work; no in-game gain is inferred from skipped call counts.

## Automated checks

Run the smallest relevant slices from the repository root:

```powershell
$env:DIBS_TEST_FILES='tests/integration/officer_dibs_admin_roster_fallback_spec.lua;tests/integration/automatic_dibs_log_spec.lua;tests/unit/ledger_recent_transactions_spec.lua'
lua tests/run.lua
```

Then run the focused Wizard, PlayerUI, Sync, and integration slices for any
files changed in those areas. Record unrelated known failures separately.

## In-game comparison

1. Deploy the same working tree to the test AddOns folder and `/reload`.
2. Keep character, location, group size, addons, and SavedVariables unchanged.
3. Run `/dibs perf clear`, then `/dibs perf enable`.
4. Open Dibs Administration, Guided Setup, Integration, and the selected
   Player pages once each; then close/reopen each page once.
5. Run `/dibs perf report` and record first-open versus reopen timings, cache
   hits/misses, and FPS separately.
6. Repeat after `/reload` under the same conditions. Do not compare runs with
   materially different roster size or addon configuration.

The `Lua heap ΔKB` field is global net change with GC noise. Do not interpret
it as bytes allocated or as addon-retained memory.
