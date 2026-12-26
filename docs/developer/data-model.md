# Data model and state machines

The active database is a guild bucket returned by `Dibs.GetDB()`. The guild key uses the guild's home realm from `GetGuildInfo("player")` when available, falling back to the character realm. Members of one cross-realm guild therefore share a bucket. The root SavedVariables wrapper is described in [saved-variables.md](saved-variables.md).

## Core records

- **Season:** `id`, `name`, status, and timestamps. One season may be current; archived seasons remain queryable.
- **Rank rule:** rank index/name, enabled state, and allocation for a season. A
  disabled rank receives no starting allocation and its members are excluded from
  allocation-reconciliation warnings; existing ledger allocations are preserved.
- **Ledger:** guild catalog entry with approval/lifecycle metadata and separate
  transactions/player balances. `guild-primary` is the default; the active
  `ledger` is a projection of `ledgers[activeLedgerId]`.
- **Transaction:** immutable transaction ID, ledger, player, season, signed amount, reason/source, timestamp, and optional rank/award/evidence references. Balance is the sum of valid transactions in that ledger and season.
- **Pre-Dib request:** player, item, season, optional normalized difficulty/mode, status, timestamps, and monotonic revision. Terminal requests are not silently reactivated.
- **Vault acquisition:** player/item/difficulty/timestamp display record. It does not create a ledger transaction (DIBS-RULE-011).
- **Eligibility policy:** family, slot/duplicate outcome, difficulty/matching scope, and enforcement mode.
- **Dispute:** permission-filtered report, evidence, replies, revision, assignment,
  follow-up, pinned delivery authority, lifecycle audit, and correction links.
- **Private delivery:** per-character/per-guild pending operations, receipt/error
  states, retries, and reminder/snooze metadata; not a guild snapshot.
- **Reconciliation session/candidate:** RC history evidence awaiting an explicit officer decision.
- **Backup/profile:** bounded snapshot or named configuration projection.
- **Seasonal roster season (feature 029):** canonical raid-season lifecycle
  (draft → registration open → review → ready → active → completed → archived),
  revisioned configuration, enrollments, activation manifest, and per-person
  `SEASON_IDENTITY` snapshots fixing the accounting owner at activation. The
  legacy `seasons` catalog remains as a compatibility surface: activation
  creates an inactive legacy draft season, and pre-029 seasons stay readable
  through `seasonAliases`. New accounting writes never target a season whose
  roster lifecycle has not been activated.
- **Season policy draft:** GM/Officer shared editing draft (`seasonPolicyDrafts`)
  for rules, Core criteria and optional timing. It is a collaboration surface
  only; published season revisions remain the sole authority.
- **Season calendar:** season-scoped groups, instances, punctual events, weekly
  series and bounded per-occurrence exceptions. Writes are verified per operation
  through the roster-refreshing identity boundary cross-checked with permissions
  (decision D3, feature 029); received remote operations validate through the
  same chain and remain staged as diagnostic candidates — automatic remote
  application is not implemented. Restore/import treat calendar and roster as
  one consistency unit.

## Lifecycle states

Pre-Dibs requests move through `pending -> confirmed -> fulfilled`, with `cancelled` or `invalidated` terminal branches. Sync revisions are monotonic and idempotent.
Disputes move through open, under-review, and need-information states to
resolved/rejected. A reasoned explicit close can then be archived; reopening
never reapplies an existing compensation. Dossiers and timelines are retained,
with explicit capacity failures rather than silent pruning. Shared mutations
require the verified pinned coordinator; a delivery receipt is not a resolution.
Reconciliation candidates remain ambiguous until confirmed or rejected;
confirmation is the only path that records a historical ledger award.

## Rank allocation reconciliation

`SEASON_ALLOCATION` is a positive assigned-allocation event, distinct from a balance adjustment. Manual reconciliation stores its target and requester identity snapshots, current rank, expected and assigned-before values, season catalog revision/hash, governance and operational-policy revisions, coordinator epoch, and deterministic operation key in the transaction content covered by the canonical hash. Non-coordinator requests remain `AWARD_PROPOSAL` records until the coordinator revalidates the live basis and emits the canonical `AWARD_COMMIT`. A negative difference is informational only: assigned allocation is retained and no transaction is written.

## Database tree

```text
guild
├── version
├── currentSeasonId, seasons            (legacy catalog, compatibility surface)
├── rankRules                           (local working values; seasonal snapshots are published in seasonalRoster)
├── ledgers[ledgerId]: transactions, playerStates, awardTransactions, evidenceTransactions
├── activeLedgerId, ledger (active-ledger compatibility projection)
├── governance, operationalPolicy, guildConfiguration
├── seasonalRoster: seasons, seasonAliases, auditLog       (schema 2, feature 029)
├── seasonPolicyDrafts: seasons          (shared GM/Officer editing drafts, never authoritative)
├── seasonCalendar: seasons, operations, audit             (writes currently fail-closed)
├── permissions: adminEvents, activeStandaloneAdmins
├── preDibs: requests, modePolicies, acquisitions
├── disputes: requests, order, corrections
├── reconciliation: sessions, aliases, decisions, evidence, evidenceIndex
├── characterEligibility: policies, acquisitions, relationships, mainChanges, exceptions, decisions
├── profiles: local character buckets, guild profiles, active markers
├── backups, backupRetention, pendingRestores, pendingImports, auditLog
├── sync: seenTransactions, peerStates
└── settings
```

Season-domain synchronization uses separate entities with distinct roles:
`SEASON_CATALOG` (legacy catalog compatibility), `SEASONAL_ROSTER` (season
revisions and enrollments), `SEASON_ACTIVATION` / `SEASON_IDENTITY` (atomic
activation manifest and per-person identity snapshots), and
`SEASON_CALENDAR_OPERATION` (calendar writes, currently relayed but
fail-closed at application). Roster mutations persist through staged store
copies; readers may key derived indexes on inner table references, and the
ledger uses that contract for its seasonal accounting-owner index.

All writes pass through the owning service. UI tables are projections and must never be treated as storage. Corrections append evidence and a new transaction rather than mutating an old accounting entry (DIBS-RULE-007 and DIBS-RULE-008).
