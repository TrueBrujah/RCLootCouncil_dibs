# Quickstart: Categorized UI Sub-Tabs

**Feature**: [spec.md](./spec.md)

## Automated validation

Run the focused navigation and UI suites from the repository root in PowerShell:

```powershell
$previousTestFiles = $env:DIBS_TEST_FILES
try {
    $env:DIBS_TEST_FILES = 'tests\integration\retail_navigation_spec.lua;tests\integration\b11_player_ui_spec.lua;tests\integration\seasonal_roster_completion_ui_spec.lua;tests\integration\b11_request_eligibility_ui_spec.lua;tests\integration\predibs_announcements_spec.lua'
    npx.cmd --yes --package=fengari-node-cli fengari tests\run.lua
    if ($LASTEXITCODE -ne 0) { throw "Fengari failed (exit $LASTEXITCODE)." }
} finally {
    $env:DIBS_TEST_FILES = $previousTestFiles
}
git diff --check
```

Expected: all selected suites pass; tab switching renders only the selected category, preserves applicable unfinished values, keeps current route/season context and causes no domain action.

2026-12-04: Fengari passed **159 tests across 9 suites**, including the above
selection and four related historical UI regression suites. `git diff --check`
passed. A separate complete native Lua run reported **2,383 passed, 0 failed
across 286 suites**, plus 44 calendar scenarios blocked by
`ROSTER_FRESHNESS_UNAVAILABLE`; the final unavailable-character UI state was
changed during that run and verified separately in the focused selection.

## Manual Retail validation

Duplicate-removal slice (2026-12-04): Fengari **193 passed, 0 failed across
11 suites**, including navigation, seasonal completion, Player UI, Guided Setup,
calendar routing, module gates and both legacy identity regressions. Six calendar
write scenarios remain blocked by `ROSTER_FRESHNESS_UNAVAILABLE`, not passed.
The first run found two navigation regressions (tree-path test observation and
the Player category identifier), corrected before the successful rerun.

Navigation consolidation revalidation (2026-12-06), from PowerShell:

```powershell
$previousTestFiles = $env:DIBS_TEST_FILES
try {
    $env:DIBS_TEST_FILES = 'tests\integration\retail_navigation_spec.lua;tests\integration\b11_player_ui_spec.lua;tests\integration\seasonal_roster_completion_ui_spec.lua;tests\integration\b11_request_eligibility_ui_spec.lua;tests\integration\predibs_announcements_spec.lua;tests\integration\guided_setup_navigation_access_spec.lua;tests\integration\guided_setup_officer_navigation_spec.lua;tests\integration\season_calendar_routes_spec.lua;tests\integration\seasonal_roster_feature_gate_spec.lua;tests\integration\seasonal_roster_guild_language_spec.lua;tests\integration\b11_officer_dashboard_spec.lua'
    npx.cmd --yes --package=fengari-node-cli fengari tests\run.lua
    if ($LASTEXITCODE -ne 0) { throw "Fengari failed (exit $LASTEXITCODE)." }
} finally {
    $env:DIBS_TEST_FILES = $previousTestFiles
}
```

Result: **215 passed, 0 failed (11 files)**. The tests verify one Officer
Seasons entry when the seasonal workspace is available, legacy routes and
disabled fallbacks, the same-season identity link, preserved form state, and no
write from navigation. Six calendar write-dependent scenarios were blocked by
`ROSTER_FRESHNESS_UNAVAILABLE`; they are not passes. Run `git diff --check`
after any documentation changes; it passed for this update (Git reported only
LF/CRLF normalization warnings in the already-dirty worktree). WoW Retail layout
and screenshots remain unverified.

Officer navigation category revalidation (2026-12-06): reran the same 11-file
selection above after adding route-placement and localization regressions.
Fengari passed **217 tests, 0 failed**. The added cases cover seasonal and setup
route grouping in configured/empty/disabled states, all eight section labels in
English and French, unchanged internal section and route values, and English
fallback labels when locale strings are unavailable. No additional blocked
calendar scenarios were encountered in this selection. Retail check N26 remains
pending.

On a test guild, verify all five routes in English and French:

1. Change category and return after entering unfinished data; confirm the values remain and nothing was submitted.
2. Verify empty, unavailable, disabled and unauthorized states where applicable.
3. Check tab labels and tooltips at narrow and wide supported window sizes; confirm the tab row remains visible while category content scrolls.
4. Verify Officer lifecycle, review, balance correction, and announcement controls retain their existing reason, preview, permission, and confirmation behavior.
5. Capture screenshots for the affected English and French guides. Record the Retail results in the test checklist; Fengari does not certify in-client layout.
6. With a configured seasonal workspace, verify the single Seasons entry and
   historical accounting/rank links under Revision History, including return
   navigation. With an empty or disabled workspace, verify legacy routes remain.
7. For the same season, verify Player/Officer identity shortcuts open the exact
   seasonal page without submission. For a different native-only accounting
   season, verify its legacy form remains; do not promote, suspend or change a
   real character merely to check navigation.
8. Verify the Officer menu headings are localized, the seasonal workspace and
   Season calendar are under **Guild Rules**, and Guided Setup, Guild Setup
   Checks, and Guild Ledgers remain under **Guild Setup**. Repeat with an empty
   or disabled seasonal workspace and confirm the legacy routes remain under
   **Guild Rules**; route access and actions must not change.
