# Quickstart: Player Notifications

This guide describes validation after Feature 016 Ready Check tasks are
implemented. The extension is currently specified only; this procedure is not
evidence of implementation or Retail validation.

## Focused Automated Validation

The Ready Check test paths below are introduced by tasks T008, T009, and T011;
run this selection after those suites exist:

```powershell
$previousTestFiles = $env:DIBS_TEST_FILES
try {
    $env:DIBS_TEST_FILES = 'tests\contract\notifications_contract_spec.lua;tests\integration\notifications_wiring_spec.lua;tests\integration\ready_check_notifications_spec.lua;tests\contract\ready_check_notifications_contract_spec.lua;tests\unit\notification_scope_precedence_spec.lua'
    npx.cmd --yes --package=fengari-node-cli fengari tests\run.lua
    if ($LASTEXITCODE -ne 0) { throw "Fengari failed (exit $LASTEXITCODE)." }
} finally {
    $env:DIBS_TEST_FILES = $previousTestFiles
}
```

The automated checks cover existing event-notification behavior and the
Ready Check acceptance criteria. Passing Fengari tests does not establish
Retail API behavior or Retail certification.

## Retail Validation

Use two test clients and test characters with synthetic Pre-Dib data. Record the
supported Retail client version. Do not copy secret/protected event fields into
logs or evidence.

1. Leave both clients at their character defaults and trigger a Ready Check.
   Verify each Personal presentation shows only that client's own active
   Pre-Dibs.
2. Select Authorized details on a verified GM/Officer client with independently
   valid current data. Verify the existing permission and data checks are
   required. Use an ordinary player or an unavailable/stale check to verify
   fallback to Personal without suppressing the local reminder.
3. Select Raid (generic) for the applicable profile and trigger a Ready Check.
   Verify each receiving client displays only the generic local reminder, with
   no individual detail and no raid-chat, addon-message, or other broadcast.
4. Configure character default, season, and raid-group profiles with
   distinguishable settings. Verify precedence is raid group, then season,
   then character default, with no merging. Repeat with unresolved
   season/group context and verify character default is used.
5. Exercise visual-only, Dibs-sound-only, both, and neither settings. Verify
   the sound preference controls only Dibs-specific playback and does not mute
   or alter Blizzard's native Ready Check sound. Disable a reminder and verify
   the other character and guild policy are unaffected.
6. Deliver a burst of duplicate callbacks for one Ready Check and verify one
   local reminder. Trigger a distinct Ready Check during or after the short
   local cooldown and verify it is not suppressed by the earlier occurrence.
7. Verify that no Pre-Dib, ledger, Great Vault, synchronization, or
   RCLootCouncil state changes. Confirm the feature never starts or
   auto-confirms a Ready Check.
8. Review the implementation path to ensure the possibly secret initiator field
   is not inspected, compared, stringified, serialized, logged, or used for
   authority or roster freshness. Confirm anti-repeat uses only local
   same-occurrence deduplication and a short local cooldown; do not attempt to
   expose the field's value.

Record pass/fail for each step, the client version, and any API or data-freshness
limitations. Keep personal or guild-identifying data out of committed evidence.
