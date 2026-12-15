# Ready Check Reminder Contract

This contract extends Feature 016's local notification boundary. It does not
define a new authority, transport, Pre-Dib state, or accounting operation.
The existing ordinary event notification contract is unchanged: an event for
another player is ignored before it is recorded or presented. Authorized
Ready Check details are a separate local summary, not a notification of
another player's event.

## Trigger

- The Retail `READY_CHECK` event is a trigger only.
- Its initiator field may be secret or protected. Do not inspect, compare,
  stringify, serialize, log, or use that field as identity, permission,
  authority, roster freshness, or a deduplication key.
- The event does not prove that guild-roster data is fresh or that its initiator
  has any Dibs permission.
- Never start or automatically confirm a Ready Check.

## Visibility and Data

| Profile | Output |
|---|---|
| `PERSONAL` (default) | Local player's active Pre-Dibs only. |
| `AUTHORIZED_DETAILS` | Player details only when existing verified permission for the current player **and** independently valid current Pre-Dib data are both established. |
| `RAID_GENERIC` | Generic “check your Dibs” reminder, rendered locally on each client receiving the event; no individual Pre-Dibs, identities, or item details. |

If either the permission check or data-validity check is unavailable, stale,
invalid, or inconclusive, authorized details are omitted and the local
presentation falls back to Personal. This fallback does not suppress the local
reminder. No permission is inferred from raid roles, the initiator field, or
the Ready Check event.

Raid-generic output is not a broadcast. This contract adds no raid-chat,
addon-message, or other outbound reminder traffic. No individual data is
transmitted.

## Local Profile Resolution

All settings are character-local. Guild-scoped profile keys remain isolated by
guild identity. Resolve one complete profile in this order:

1. Matching raid-group profile.
2. Matching season profile.
3. Character-default profile.

Do not merge values from multiple profiles. If season/group context cannot be
reliably resolved, use the character default; do not infer a scope or boss.
Raid-group-over-season precedence is a reversible assumption, not guild policy
or a synchronization/migration contract.

The selected profile controls reminder enablement, visibility, visual output,
and Dibs-specific sound output. Visual and Dibs-specific sound are independent.
Disabling Dibs-specific sound does not mute, intercept, or alter Blizzard's
native Ready Check sound. A local disablement has no effect on another
character or guild policy.

## Idempotency and Effects

- Suppression is limited to client-local deduplication of the same Ready Check
  occurrence and a short local cooldown that coalesces duplicate callbacks for
  that occurrence. The cooldown is runtime-local, not a broad reminder rate
  limit, and must not suppress a distinct Ready Check.
- At most one reminder is presented per occurrence on each client. No
  cross-client or cross-character deduplication or coordination is performed.
- Use the existing bounded per-character notification deduplication boundary
  and only a non-secret local occurrence identity. The identity source must be
  validated before implementation; if no safe boundary is available, record
  the limitation rather than using the initiator field.
- Presentation never creates, accepts, cancels, or fulfills a Pre-Dib; mutates
  the ledger, Great Vault, synchronization, or RCLootCouncil state; or
  automatically starts/confirms a Ready Check.
