# Data Model: Unified Seasonal Raid

This is a planning contract. Existing persisted objects are migrated additively; field names below describe logical ownership, not a mandatory one-table storage rewrite.

## Calendar extension — planned

- **Group and instance**: independent stable IDs, season ID, display name and
  lifecycle state. A group can use many instances and an instance many groups;
  events refer to both IDs rather than relying on display names.
- **Series**: stable ID, season/group/instance IDs, start civil date, optional
  inclusive end date, weekday, local wall-clock time, duration and difficulty.
  The explicit time basis travels with the record; no implicit timezone or DST
  conversion is claimed.
- **Occurrence**: a single dated event, or a deterministic `(series ID, original
  civil date)` reference with an optional cancellation/replacement exception.
  Exceptions retain the original date even when the displayed date changes.
- **Assignment**: group-scoped reference to an existing seasonal participant;
  it does not change enrollment, person identity, rank, eligibility or balances.
- **Delegation**: guild, season, exact group/raid scope, member identity, issuer,
  revision and active/revoked state. Only the current verified GM grants/revokes;
  absence, stale authorization or unverifiable sender denies a mutation.
- **Operations**: stable operation ID, expected entity revision, actual author,
  explicit edit scope, payload and audit metadata. Replays are idempotent;
  concurrent incompatible revisions remain visible conflicts, not last-write-wins.
- **Legacy schedules**: remain stored exactly as before. Calendar projection may
  display their original recurrence with an explicit legacy label; it must not
  invent group, instance, delegation or participant identity.
- **Weekly schedule civil bounds**: proposed optional `startDate` and `endDate`
  are inclusive strict Gregorian `YYYY-MM-DD` dates (0001–9999), independent of
  season timestamps and time zones; omitted bounds are open. Copy is intended
  to preserve both exactly. No new persisted or wire format is enabled: local
  and sync writes carrying them fail closed pending mixed-version safety. The
  read-only legacy projection can filter caller-supplied bounded entries.

## Season

- `seasonId`: stable guild-scoped canonical ID; shared by all seasonal records.
- `guildKey`: owning guild identity.
- `name`, `startsAt`, optional `endsAt`, `registrationOpensAt`, optional `registrationClosesAt`, raid schedule and descriptive time-zone label.
- `state`: Draft → RegistrationOpen → Review → Ready → Active → Completed → Archived.
- `revision`: monotonic expected-revision token; stale writes fail.
- `createdBy`, `createdAt`, `updatedBy`, `updatedAt`; immutable audit events.
- Registration close blocks new player edits but does not complete/archive the season. Archive occurs seven days after season end; when end date is absent an authorized officer completes the season, starting the same delay.

## Versioned season configuration

- `rulesRevision`: published player-visible raid regulations, each with stable rule ID, text, effective time, author, and whether an addon setting enforces it.
- `statusCatalogRevision`: season-specific status definitions, descriptions, order, active flag, and effective time.
- `promotionPolicyRevision`: Core Raider criteria and review guidance.
- `allocationRevision`: rank-to-allocation values and explicit no-guild-rank behavior.
- Revisions are immutable once published. Draft edits may be coalesced before publication; published changes create a new revision. Existing decisions preserve the revision/snapshot they used.
- Restoring an earlier revision (2026-12-06) copies its rules/Core criteria or its
  timing into a new revision through the normal publish paths; no historical
  revision is edited and no restore marker is stored in the record.

## Shared policy draft (2026-12-06)

- Stored outside the roster store under the guild bucket key
  `seasonPolicyDrafts` (`schema = 1`, `seasons[seasonId]`), so roster digests,
  detail fetches and public projections never include it.
- Per season: `current` snapshot, bounded `history` of the last 20 draft
  snapshots, and bounded local `conflicts` (last 5 losing snapshots).
- Snapshot: `seasonId`, `draftRevision`, `parentDraftRevision`, `parentHash`,
  `status` (`OPEN`, `PUBLISHED`, `DISCARDED`), `baseSeasonRevision`,
  `content = { raidRules, promotionPolicy, timing? }` where `timing` carries
  `startAt`, `endAt`, `registrationStartAt`, `registrationEndAt`, `raidSchedule`,
  `reason` (required for discard/publish), `publishedRevision`, `updatedAt`,
  `updatedBy`, `contentHash`.
- Only GM/Officers read or write it; it never changes published configuration,
  enrollments, activation or ledgers.

## Enrollment and seasonal person

- `enrollmentId`, `seasonId`, canonical `personKey`, selected Main character identity, declared linked characters, owner identity, revision and timestamps.
- Requested path: e.g. Core Raider Thursday progression intent. This is not an awarded status.
- Current seasonal status and its catalog revision: ordinary signup begins as Raider/candidate (AotC maps to Raider).
- Optional `classFileName` captured from the WoW roster or selected by the player when WoW cannot identify the character; class/spec choices and combat roles are stored with the enrollment. Class data is not inferred from character names.
- Class/spec, optional second choice, combat roles, armor type, schedule availability and other approved Excel-derived signup fields.
- `state`: Draft, Submitted, Withdrawn, NeedsReview, Approved, Rejected, Removed.
- Player edits are owner-bound and allowed only in the configured registration state. Officer edits record actor, reason, and before/after revisions.
- Public roster projection is allowlisted and excludes private notes, balance details, and officer-only reasons.

## Main/Alt relationship snapshot

- Reuses canonical CharacterEligibility identities and approved relationships.
- `seasonId` stores the Main/Alt selection and approval snapshot used for this season.
- A Main change request records old/new character, requester, decision, approver, dates, reason, and 14-day Dibs-only probation.
- Dibs balance belongs to the approved person. Historical loot events retain the original character and transaction facts.
- Legacy balance merge is a separate preview/approval: review all linked balances, retain selected Main balance, append any required correction, never sum by default.

## Core Raider evaluation

- Candidate enrollment and requested path.
- Policy revision evaluated.
- Manual decision: pending/promoted/declined/revoked, decision author/time, concise reason, optional notes with officer-only visibility.
- Promotion does not modify WoW guild rank or allocation by itself.
- The first release records an officer judgment; it does not claim automated attendance, punctuality, performance, or helpfulness measurement.

## Seasonal allocation and reconciliation

- One allocation configuration per season and native WoW guild rank, plus explicit no-rank policy.
- Rank allocation drafts remain local until a GM/Officer publishes a validated snapshot into the immutable seasonal revision chain; the snapshot hash is synchronized and is the preview's allocation authority.
- Only approved roster persons/Main snapshots are included. Each person is counted once; inactive/offline guild members outside the roster are excluded.
- Reconciliation preview records `seasonId`, roster/rank/config revisions, expected and actual allocation, proposed ledger events, conflicts, and a stable idempotency key.
- Apply requires verified authority, unchanged preview revisions, explicit confirmation, and a reason where an adjustment is made. Events are append-only.
- Historical Main/Alt balance merge, new-season initial allocations, and active-season drift correction are separate preview/apply workflows.

## Activation manifest

- `seasonId`, manifest revision, activation operation ID, actor/time.
- Exact revisions/hashes for season configuration, published rules/statuses, approved roster snapshot, Main/Alt identities, allocations, and initial ledger state.
- States: Prepared, Committed, Superseded or Aborted.
- Clients report Active only when all required referenced revisions/hashes are locally available. Retries with the same operation ID are idempotent.
- A failure before manifest commit leaves the prior active season and ledger untouched. Orphaned staged revisions remain invisible and can be retried/recovered without deleting historical data.

## Synchronization and migration aliases

- Every seasonal entity is guild-scoped and keyed by canonical `seasonId`; enrollments additionally use `enrollmentId`.
- Digest/detail transfer is bounded and revisioned. The manifest is a small coherence record, not a full roster payload.
- Migration preserves old IDs and stores explicit aliases from legacy Dibs season and roster season identifiers. Ambiguous links are surfaced for GM/Officer review. No identity or season link is inferred from character name/account.
