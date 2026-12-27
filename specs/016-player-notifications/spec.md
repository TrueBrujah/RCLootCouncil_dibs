# Feature Specification: Player Notifications

**Feature Branch**: `016-player-notifications`
**Status**: Ready Check scope and precedence assumption documented; implementation and Retail validation pending
**Source**: Etape 3 in `docs/PUBLIC-ROADMAP.md`

## Goal

Provide discreet, localized notifications for relevant local Dibs events and a
non-accounting Ready Check reminder, without disclosing player-specific data
outside existing permissions or changing Dibs state.

## User Scenarios & Testing

### User Story 1 — Personal Ready Check reminder (Priority: P1)

As a raider, I want my Ready Check reminder to show only my own active Pre-Dibs
by default, so I can check my Dibs without exposing another player's choices.

**Independent Test**: Deliver a Ready Check to two clients with distinct active
Pre-Dibs and verify each client's Personal presentation contains only its local
player's data (AC-RC-001).

### User Story 2 — Permission-bounded detail view (Priority: P1)

As a GM or authorized Officer, I want player-specific details only when my
existing permission and the current data are both independently valid, so the
reminder does not weaken existing privacy or authority checks.

**Independent Test**: Exercise valid, denied, unavailable, and stale permission
or data cases; details appear only when both checks pass, and the local Personal
reminder still appears in every fallback case (AC-RC-002).

### User Story 3 — Generic Raid reminder (Priority: P2)

As a raid participant, I want a generic local reminder to check my Dibs without
sharing any individual's Pre-Dibs with the raid.

**Independent Test**: Trigger a Ready Check on multiple clients in Raid
(generic) mode and verify each client presents the generic reminder locally,
with no individual details or outbound reminder message (AC-RC-003).

### User Story 4 — Local scoped preferences (Priority: P2)

As a player, I want to configure and disable reminders for a season or raid
group, with separate visual and sound choices, without changing another
character's or the guild's settings.

**Independent Test**: Configure competing season and raid-group profiles,
verify the documented precedence, and exercise each visual/sound combination
and local disablement (AC-RC-004, AC-RC-005).

## Requirements

### Functional Requirements

- Existing event notifications MUST remain local to the character and MUST
  ignore events belonging to another player. The Ready Check Authorized details
  view is separate and MUST follow its existing-permission and current-data
  requirements below.
- Notifications MUST be localized through the existing locale registry.
- Notifications MUST be disableable per local character/profile without changing guild policy.
- Each notification MUST have a stable event identity and MUST be emitted at most once after reload or replay.
- Existing event notifications MUST use the existing `Dibs.Message`
  presentation path. Ready Check presentation MUST follow the local visual and
  sound settings defined below.
- Notifications MUST NOT mutate Pre-Dibs, ledger, Great Vault, synchronization, or RCLootCouncil state.
- The deduplication store MUST be bounded and use only the existing per-character SavedVariables boundary.
- Missing or unavailable optional integrations MUST not create a notification.

### Ready Check Reminder

The Ready Check reminder is an extension of Feature 016, not a new numbered
feature. It is local presentation triggered by a Ready Check; it does not send a
raid-wide message.

#### Visibility levels

1. **Personal (default; FR-RC-002)**: Each player sees only their own active Pre-Dibs.
   “Active” uses the existing Pre-Dib lifecycle and data; this feature does not
   introduce another status.
2. **Authorized details (FR-RC-003)**: A GM or authorized Officer may see
   player-specific Pre-Dib details only when the existing permission policy
   verifies the current player's authority to access them and the current
   Pre-Dib data is independently valid. Ready Check handling grants no
   additional authority and does not establish data freshness. If permission
   or data validity is missing, stale, unavailable, or otherwise cannot be
   verified, use Personal visibility and still present the local reminder.
3. **Raid (generic; FR-RC-004)**: Present a generic local reminder asking the
   player to check their Dibs. Each client receiving the Ready Check event
   presents this reminder locally. Do not display any player's individual
   Pre-Dibs, names, or item details in this mode, regardless of the current
   player's permissions.

“Raid” describes the selected reminder scope/presentation, not a communication
channel: each client presents the reminder locally. No Ready Check reminder or
player-specific detail is sent through raid chat, addon messages, or another
network path.

**FR-RC-001**: `READY_CHECK` is only a trigger. Its initiator field may be
secret or protected; the Ready Check handler MUST NOT inspect, compare,
stringify, serialize, log, or use that field as identity, permission, authority,
or proof of guild-roster freshness. The feature MUST NOT automatically confirm
or start a Ready Check.

#### Configuration and safety

- **FR-RC-005**: Reminder settings MUST be configurable by season or raid group
  and remain local to the character, not synchronized or published as guild
  policy. A guild-scoped local key MUST remain isolated by guild identity.
- **FR-RC-006**: A Ready Check profile MUST be disableable locally. Visual and
  sound presentation MUST have independent settings; disabling one MUST NOT
  disable the other. The sound preference controls only Dibs-specific playback;
  it MUST NOT mute, intercept, or alter Blizzard's native Ready Check sound.
- **FR-RC-007**: Anti-repeat behavior MUST be limited to client-local
  deduplication of the same Ready Check occurrence and a short local cooldown
  that coalesces duplicate callbacks for that same check. It MUST NOT suppress
  a distinct Ready Check, coordinate across clients/characters, or add a broad
  reminder rate limit. Deduplication MUST NOT use the initiator field.
- **FR-RC-008**: A reminder MUST NOT create, accept, cancel, or fulfill a Pre-Dib;
  mutate the ledger, Great Vault, synchronization, or RCLootCouncil state; grant
  authority; infer a boss/encounter; or automatically act on a Ready Check.

**Reversible precedence assumption**: For a Ready Check, select the most
specific matching reminder profile in this order: raid group, season, then
character default. Select one profile as a whole; do not merge values from
multiple scopes. If no season or raid-group context can be reliably resolved,
use the character default without inferring a scope or boss mapping. This is a
reversible local-settings assumption, not a guild policy; it creates no
synchronization or migration contract.

## Assumptions

- Existing permission checks and Pre-Dib lifecycle definitions remain
  authoritative; no role or permission is added by this extension.
- Player-specific detail requires both existing verified permissions and
  independently valid current Pre-Dib data. The Ready Check event itself proves
  neither.
- Season/raid-group configuration is local preference, not shared policy. Any
  guild-scoped local preference remains partitioned by guild identity.
- Ready Check reminders have no outbound communication or accounting effect.

## Covered Events

- Local Pre-Dib accepted or cancelled.
- Local request resolved.
- Local finalized award and Dib consumption.
- Local Great Vault acquisition recorded.
- Local Ready Check reminder as specified above.

## Acceptance Criteria

### Existing notifications

- **AC-001**: A supported local event produces one localized message.
- **AC-002**: Replaying the same event identity, including after reload, produces
  no second message.
- **AC-003**: An ordinary event notification for another player produces no
  message. The separate Ready Check detail view is governed only by AC-RC-002.
- **AC-004**: Disabling local notifications suppresses presentation without
  changing domain state.

### Ready Check reminder

- **AC-RC-001**: With Personal selected (the default), a player sees only their
  own active Pre-Dibs at Ready Check; another player's details are absent.
- **AC-RC-002**: Authorized details are visible only after the existing
  permission check succeeds for the current player and the current Pre-Dib data
  is independently validated. If either check is unavailable, stale, or cannot
  verify its result, the local reminder still appears in Personal mode and
  contains no other player's details.
- **AC-RC-003**: Raid (generic) mode presents a generic “check your Dibs”
  reminder locally on each client receiving the Ready Check event, with no
  names or individual Pre-Dib/item details, and sends no reminder or individual
  data through raid chat or addon messages.
- **AC-RC-004**: When both a raid-group and season profile match, the raid-group
  profile governs; otherwise the matching season profile governs, falling back
  to the character default if neither matches. Profiles are not merged. Settings
  remain local to the character and can be disabled without changing another
  character's or the guild's settings.
- **AC-RC-005**: The visual/sound toggle matrix is independent: visual-only,
  sound-only, both, and neither produce exactly the configured Dibs
  presentation. The sound toggle does not affect Blizzard's native Ready
  Check sound.
- **AC-RC-006**: On each client, duplicate callbacks for the same Ready Check
  occurrence produce at most one reminder, using only local deduplication and
  a short local cooldown for that occurrence. A distinct Ready Check is not
  suppressed by that cooldown; no cross-client or broad time-window throttle
  applies, and the initiator field is never used as identity.
- **AC-RC-007**: Triggering or suppressing a Ready Check reminder leaves
  Pre-Dibs, ledger, Great Vault, sync, and RCLootCouncil state unchanged and
  does not infer a boss/encounter, auto-confirm, or start a Ready Check.
- **AC-RC-008**: The initiator field is not inspected, compared, stringified,
  serialized, logged, or treated as identity, authority, or guild-roster
  freshness. `READY_CHECK` is used only as a trigger.
- **AC-RC-009**: Automated checks pass. Separate Retail validation records the
  tested client version and verifies the Ready Check flow, visibility fallback,
  repeat suppression, local settings, and independent visual/sound behavior.
  Until that validation is performed, Retail status remains pending.

## Edge Cases

- If the initiator field is secret/protected, the reminder path does not inspect
  or use it; the Ready Check event remains only a trigger.
- If permission succeeds but current Pre-Dib data is stale or invalid, or if
  either check is unavailable, show the local Personal reminder without other
  players' details.
- If both season and raid-group profiles match, the raid-group profile wins;
  if context cannot be reliably resolved, use the character default.
- A player with no active local Pre-Dibs never sees another player's details;
  Raid (generic) mode still presents only its generic reminder.
- Duplicate callbacks for one Ready Check are suppressed, while a distinct
  Ready Check may produce one new reminder; only same-occurrence local
  deduplication and a short local cooldown are used.
- Disabling visual output does not suppress Dibs-specific sound, and disabling
  Dibs-specific sound does not suppress visual output or Blizzard's native
  Ready Check sound.
- Rejection, deduplication, or disablement never changes domain state or starts
  or confirms a Ready Check.

## Key Entities

- **Reminder profile**: Local character preference for enablement, visibility,
  and visual/sound channels, optionally scoped to a season or raid group.
- **Ready Check occurrence**: A local trigger used to deduplicate a reminder;
  it is not an authority or roster-freshness record, and must not depend on a
  secret initiator field.
- **Active Pre-Dib view**: Existing Pre-Dib data read for the local player or,
  only after both existing permission and data-validity checks, an authorized
  detail view. The reminder does not create or alter this data.

## Success Criteria

- **SC-RC-001**: In Personal-mode fixtures containing local and non-local
  active Pre-Dibs, rendered details for each client include zero non-local
  players.
- **SC-RC-002**: Player-specific details appear only when permission and
  current-data validation both pass; every other case still produces the local
  Personal reminder without another player's details.
- **SC-RC-003**: In generic Raid mode, each receiving test client presents the
  generic reminder locally, while outbound Ready Check reminder messages remain
  zero.
- **SC-RC-004**: Scope-resolution cases select raid group over season, season
  over character default, and character default when no scoped match is
  available; no profile values are merged.
- **SC-RC-005**: The four visual/sound combinations produce exactly the enabled
  Dibs-specific local channels without changing Blizzard's native Ready Check
  sound. Same-occurrence callback bursts produce one reminder per client, and
  a distinct check is not suppressed by the short local cooldown.
- **SC-RC-006**: Ready Check handling produces zero Pre-Dib, ledger, Great Vault,
  synchronization, or RCLootCouncil mutations and zero automatic
  confirmations/starts.
- **SC-RC-007**: Retail verification records the client version and results
  for two-client visibility, fallback, settings, and presentation checks; this
  criterion remains unmet until actual Retail validation.
