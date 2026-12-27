# Seasonal Roster Sync Contract

SyncV2 carries bounded, guild-scoped seasonal state under the existing transfer quotas. `SEASONAL_ROSTER` carries configuration and individual enrollment revisions. Activation manifests and immutable identity snapshots use separate entity types; canonical ledger events remain in the existing ledger transport.

## Entities

- Implemented: season create/edit, registration-state, completion/archive, category-catalog and season-policy revisions; individual enrollment revisions; published immutable rank-allocation snapshots; `SEASON_IDENTITY` snapshots; and capability-negotiated `SEASON_ACTIVATION` manifests.
- Implemented 2026-12-06: `SEASON_TIMING_UPDATED` is served and accepted only with
  `seasonalTimingUpdate`. It preserves every non-timing field and requires the
  actual GM/Officer author, parent revision/hash, strict chronology, a reason and
  a non-activated `REGISTRATION_OPEN`/`REVIEW`/`READY` parent. Unsupported peers
  fail closed; this does not add calendar-write or delegated authority.
  Older clients cannot follow later revisions through this parent chain until
  upgraded. Negotiation does not claim every guild client is online or upgraded;
  unsupported recipients retain their last valid state rather than downgrade it.
- Ledger events remain exclusively owned by the existing authoritative ledger entity path; roster payloads must not carry them.
- Approved 2026-12-06: restored revisions reuse `SEASON_POLICY_PUBLISHED` and
  `SEASON_TIMING_UPDATED` unchanged; no restore marker is added to the record,
  so receivers apply their existing validation and hash rules.
- Approved 2026-12-06: `SEASON_POLICY_DRAFT` carries one full shared-draft
  snapshot per draft revision (`seasonId`, `draftRevision`, parent revision/hash,
  `status` `OPEN`/`PUBLISHED`/`DISCARDED`, `content` with rules, Core criteria and
  optional timing, reason, author, timestamp, `contentHash`). It is broadcast only
  on the OFFICER channel, without per-peer targeting; only receivers that support
  `seasonalPolicyDraft` accept it. Senders (verified at acceptance) and local
  receivers must be GM/Officer and the module enabled. A higher draft
  revision replaces the local snapshot; the same revision with a different hash
  converges on the greater hash and keeps the other locally as a conflict; lower
  revisions are stale. Drafts are never served in roster digests, detail fetches
  or public projections, and the existing 8 KiB detail bound applies.

## Requirements

### Civil schedule bounds compatibility gate — 2026-12-03

No persisted or SyncV2 format change is enabled for `raidSchedule.startDate`
or `raidSchedule.endDate`. Old roster normalizers discard unknown entry fields
and compare the normalized schedule hash with the transmitted schedule, so an
old receiver rejects a bounded revision; it cannot safely follow later parent
revisions. Old writers operating on stale state may independently fork the
chain. Detail transfers use the guild channel even when a requester is targeted;
the existing per-peer capability check does not exclude other guild recipients,
and offline or undiscovered writers cannot be proven upgraded. A new capability
alone is therefore insufficient to guarantee safe mixed-version editing.

The current validator rejects such incoming revisions with
`INVALID_ROSTER_REVISION` without adopting or rewriting them, even if their
content hash is valid. `SendDetail` also rejects a date-bearing schedule with
`RAID_SCHEDULE_DATES_UNSUPPORTED` before serializing or sending it, including
an externally supplied record. Local creation, draft updates and copying are
similarly blocked; historical hashes and unbounded traffic are unchanged. Enabling
storage or wire transport requires a separately established, fail-closed
mixed-version writer/receiver and offline-recovery strategy, not an implicit
downgrade, stripped fields, or a claim that all peers have synchronized.

SyncV2 advertises protocol 2.1, requires the same major on receipt, and compares
addon major/minor versions; an unknown addon version is ordinarily recorded but
not rejected (award proposals are stricter). The existing `seasonalRoster`,
`seasonalAllocationSnapshot`, and `seasonalActivationManifest` capabilities
do not establish support for civil schedule bounds. `CanEnforceV2` checks only
its supplied writer list and `authoritySignals`; it is not a comprehensive,
fresh inventory or a date-specific write gate. Hash/parent checks detect
divergence but do not prevent an offline old writer from creating a branch.
The existing detail-fetch handler does not surface the `SendDetail` return
code; a digest may still advertise a preserved unsupported revision while its
detail is withheld. This is not a successful synchronization or a recovery
mechanism, and should not be presented as one.

1. Current revision records include canonical `seasonId`/`enrollmentId`, schema-2 record hashes and parent revision/hash; SyncV2 transfer metadata supplies entity type, revision, content hash and sender context. Existing season IDs are guild-bucket scoped.
2. Enrollment changes transfer as individual bounded entities or bounded pages; one edit must not resend every guild character or the entire season history.
3. The exact rank-allocation snapshot is included in the published `SEASON_ALLOCATION_PUBLISHED` season revision and covered by its content hash. The snapshot validator checks schema, rank keys, rank values, and its own rules hash. SyncV2 advertises a separate `seasonalAllocationSnapshot` capability and refuses to serve or adopt this action for peers that do not advertise it. This synchronizes allocation inputs; it does not activate a season.
4. Current `ApplySyncRevision` fails closed while the optional module is disabled; validates sender role/ownership, parent revision/hash and content hash; duplicate valid revisions are idempotent, older revisions are ignored as stale, and gaps/conflicts are refused. Rejected messages do not replace the local store.
5. Transfers honor current SyncV2 constants and quotas; current source defines 8 simultaneous transfers, 16 chunks, and 8,192 bytes total. Do not raise these values without separate payload, memory and rate-limit validation.
6. Offline clients catch up when they next exchange valid digests/details. Do not promise immediate delivery or assume all guild members are online.
7. Current season configuration revisions are accepted only from a verified GM/Officer. Enrollment revisions must be authored by the owner or verified GM/Officer; player self-service is owner-bound and cannot assign another identity.
8. Replay of an existing operation/revision is idempotent. Concurrent edits use expected revision and surface conflicts; no last-write-wins for ledger events.
9. Public roster sync exposes only allowlisted player-facing fields; officer-only review notes and balance data are excluded.
10. Compatibility downgrade/migration preserves unknown historical records and does not silently rewrite canonical IDs or aliases.

## Activation coherence

### Implemented coherence contract — 2026-11-15

A separate capability-negotiated `SEASON_ACTIVATION` entity carries a committed manifest, not allocation rows or ledger transactions. Its exact content hashes/revisions reference season configuration, approved cohort/enrollment revisions, canonical identity snapshots, published rank allocations and canonical ledger root/sequence. The service-facing manifest carries an `identities` array of `{entityType, entityId, revision, contentHash}` descriptors and an `enrollments` map from enrollment ID to revision. To fit larger approved cohorts inside the existing per-entity transfer quota, SyncV2 encodes those references as bounded tuples in a `wireSchema=1` representation and expands them before service validation and adoption; the canonical manifest content hash is unchanged. Each `SEASON_IDENTITY` snapshot transfers separately under entity ID `identity:<seasonId>:<personGroupId>`. Existing ledger messages continue to carry canonical events. The compact manifest wire payload and each identity snapshot are checked against the existing 8,192-byte per-entity limit before local commit; transfer/chunk/byte quotas remain unchanged.

Manifest receipt is staging, not activation. The receiver validates guild, current sender authority, canonical coordinator authorship, content, operation replay and all dependencies before changing `currentSeasonId`. A missing dependency leaves the prior season current, records bounded recoverable incomplete state and requests missing details through existing transport. Arrival of a later configuration/identity/ledger dependency retries adoption; manifest-first and manifest-last orders are covered by transport tests. A guild-roster generation is client-local and is never compared as a remote identity; portable content hashes and canonical revisions establish coherence.

Lifecycle/catalog updates cannot bypass this visibility gate or select an uncommitted draft. A lost postcommit announcement is recoverable by digest/detail catch-up and cannot roll back committed history.

`PublishRankAllocations` copies staged local `db.rankRules[seasonId]` into a new immutable `SEASON_ALLOCATION_PUBLISHED` revision, requires a reason and `season.allocation.configure`, and is allowed after registration closes in `REVIEW`, `READY` or `ACTIVE`. The snapshot is part of the season content hash and SyncV2 parent chain. `PreviewActivation` reads only this snapshot; unpublished or invalid snapshots block preview. Changes to local staging values do not affect a preview until republished, at which point a new season revision invalidates it. Active-season updates change reconciliation inputs but leave the committed activation baseline immutable.

Activation dependencies are carried by `manifest.dependencies` and manifest references. Portable descriptors identify approved enrollment revisions and immutable Main/Alt identity entity/content hashes, plus the published rank/rules snapshot and committed canonical ledger root/sequence. Client-local generation values are deliberately excluded. A mismatch or unavailable dependency preserves the prior current season and bounded recoverable sync state.
