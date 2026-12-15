# Data Model: Player Notifications

## Existing Local Notification State

```lua
RCLootCouncil_dibsLocalDB = {
  notifications = {
    enabled = true,
    seen = {
      [eventId] = timestamp,
    },
  },
}
```

The existing state is per character, and the `seen` map is bounded to 128
identities. Existing event kinds and their public notification contract remain
unchanged: an ordinary event for another player is ignored. Ready Check detail
presentation is a separate local summary and does not relax that event-target
filter. See [ready_check_reminder.md](contracts/ready_check_reminder.md) for
the extension's trigger, visibility, authority, and output contract.

## Ready Check Preference Profiles

Illustrative local shape for the extension:

```text
notifications = {
  readyCheck = {
    characterDefault = {
      enabled: boolean,
      visibility: PERSONAL,
      visual: boolean,
      sound: boolean,
    },
    guildProfiles = {
      [guildIdentity] = {
        seasons = {
          [seasonId] = {
            enabled: boolean,
            visibility: PERSONAL | AUTHORIZED_DETAILS | RAID_GENERIC,
            visual: boolean,
            sound: boolean,
          },
        },
        raidGroups = {
          [raidGroupId] = {
            enabled: boolean,
            visibility: PERSONAL | AUTHORIZED_DETAILS | RAID_GENERIC,
            visual: boolean,
            sound: boolean,
          },
        },
      },
    },
  },
}
```

This is a proposed local preference model, not an implemented schema or a
SavedVariables migration decision. Character default visibility is Personal.
Other initial values must preserve established notification defaults or be
explicitly configured; this document does not invent a default sound setting.
Guild-scoped profiles are isolated by the existing guild identity (realm and
guild name) while remaining local to the character.

Resolve a complete profile as a whole: matching raid-group profile, then
matching season profile, then character default. Do not merge values between
profiles. This is a reversible assumption. If no reliable season/group context
is available, use character default without inferring an encounter.

`enabled`, `visual`, and `sound` are independent profile values. `sound`
controls only Dibs-specific playback and cannot mute or alter Blizzard's native
Ready Check sound. The existing `notifications.enabled` remains the existing
overall local notification switch; it does not change guild policy or another
profile.

## Ready Check Deduplication

Ready Check reminders use the existing bounded per-character `seen` map with a
Ready Check namespace and a non-secret local occurrence identity. The identity
source must be validated before implementation. A short in-memory cooldown may
coalesce duplicate callbacks for that same occurrence only; it is local to the
client, does not suppress a distinct check, and is not a broad rate limit or a
cross-client/character mechanism. Never derive identity from, inspect, compare,
stringify, serialize, or log the possibly secret initiator field. Do not persist
the initiator, an authority result, a roster-freshness claim, or a copy of
another player's Pre-Dib data.

## Read-Only Domain Inputs

- Personal presentation reads the current player's active Pre-Dibs using the
  existing lifecycle definition.
- Authorized details require both existing verified permissions and
  independently valid current Pre-Dib data at presentation time. Neither check
  is replaced by the Ready Check event.
- Raid (generic) presentation does not read or render individual player data.

Reminder profiles and deduplication metadata are local-only. They are never
synchronized, announced, or included in officer projections. The reminder does
not create or mutate Pre-Dibs, ledger entries, Great Vault records, sync state,
or RCLootCouncil state.
