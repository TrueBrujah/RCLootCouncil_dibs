# Implementation Plan: Player Notifications

**Feature Branch**: `016-player-notifications` | **Spec**: [spec.md](spec.md) | **Status**: Design artifacts updated; implementation and Retail validation pending

## Summary

Extend the existing local notification service with a Ready Check reminder,
character-local scoped preferences, permission-bounded details, and generic
local presentation.

## Technical Context

- **Language/Platform**: WoW Retail Lua addon.
- **Storage**: Existing per-character Dibs SavedVariables; no sync or migration
  contract is introduced.
- **Testing**: Focused Fengari contract/integration/unit suites plus separate
  two-client Retail validation.
- **Constraints**: `READY_CHECK` is a trigger only; its initiator may be secret.
  Authority, current-data validity, and a safe deduplication boundary must be
  established independently.

## Scope

Extend Feature 016 through its existing local notification boundary. The Ready
Check reminder is not a new numbered feature, authority surface, synchronized
policy, or accounting workflow.

## Constitution Check

- **Pass**: Local character/guild isolation is preserved; no private data is
  broadcast; existing verified permissions are required for detail access.
- **Pass**: Reminders do not mutate the ledger, Pre-Dibs, Great Vault,
  synchronization, or RCLootCouncil state and grant no authority.
- **Pass**: The Ready Check initiator is not used as identity, permission, or
  freshness evidence; no protected action is started or confirmed.

## Architecture

- Add Ready Check local-summary handling within Feature 016 while preserving the
  existing `Notify` event contract: ordinary events for another player remain
  ignored and must not be repackaged as officer notifications.
- Use existing Pre-Dib data and permission services; do not broaden the
  existing event-notification API.
- Treat `READY_CHECK` only as a trigger. The initiator field may be secret or
  protected; do not inspect, compare, stringify, serialize, log, or use it for
  identity, authority, or roster freshness. Do not start or auto-confirm checks.
- Personal visibility is the default. Authorized details require both the
  existing verified permission and independently valid current Pre-Dib data;
  failure of either check falls back to Personal without suppressing the local
  reminder.
- Raid (generic) mode renders locally on each client receiving the game event.
  It does not broadcast a generic message or individual data.
- Resolve a complete local profile by raid group, then season, then character
  default. Do not merge profiles. This precedence is a reversible assumption.
- Sound preference controls only Dibs-specific playback; it cannot mute or
  alter Blizzard's native Ready Check sound.

## State and Integration

- Store profiles and bounded Ready Check deduplication state in the existing
  per-character SavedVariables boundary. Partition any guild-scoped local
  profiles by guild identity; never synchronize or publish them.
- Read active Pre-Dibs through existing domain services. Do not add a new
  lifecycle status, permission, or mutation path.
- Use only a non-secret Ready Check occurrence identity for deduplication. Task
  T010 must verify a supported same-check boundary before implementation claims
  this behavior; never derive it from the initiator field.
- Limit anti-repeat to local same-occurrence deduplication and a short
  in-memory cooldown for duplicate callbacks of that occurrence. Do not
  introduce a broad rate limit or cross-client/character suppression.
- Keep visual and Dibs-specific sound preferences independent and local. Use
  localized presentation; do not send raid-chat, addon-message, or other
  outbound content.

## Project Structure

- Existing notification service: `src/modules/Notifications.lua`.
- Existing domain/permission inputs: `src/modules/PreDibs.lua` and
  `src/modules/Permissions.lua`.
- Planned tests: `tests/integration/ready_check_notifications_spec.lua`,
  `tests/contract/ready_check_notifications_contract_spec.lua`, and
  `tests/unit/notification_scope_precedence_spec.lua`.
- No new module or transport is planned.

## Delivery Gates

1. Verify the supported Retail event/capabilities, safe deduplication boundary,
   and minimal same-occurrence cooldown (T010); record limitations without
   inferring a boss mapping or suppressing a distinct check.
2. Add focused privacy, settings-precedence, idempotency, and no-mutation tests
   (T008, T009, T011).
3. Implement local settings, event handling, visibility fallback, and controls
   (T012-T015); run the focused automated suites (T016).
4. Perform actual two-client Retail validation (T017). Automated tests do not
   satisfy this gate.

Implementation tasks remain open. No source implementation or Retail
validation is claimed by this plan.
