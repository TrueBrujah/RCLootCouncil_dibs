# Planned seasonal calendar contract

This contract is a design gate, not evidence that the feature is implemented.

## Entities and mutations

Calendar state is a guild- and season-scoped versioned domain separate from the
accounting ledger and the canonical season lifecycle. Group, instance, series
and assignment IDs are stable and never inferred from names. A punctual event
has its own ID; a recurring occurrence uses its series ID and original civil
date. A moved or cancelled occurrence retains this key.

Mutation requires a validated expected revision and unique operation ID; a
duplicate accepted operation is idempotent and a stale or divergent operation
is rejected without partial writes. Audit records retain actor and operation.
The service validates dates, times, duration, difficulty, references and bounds
before changing state. Simultaneous events are valid.
Cancelling a punctual event records a revisioned tombstone and retains the
previous data and audit; cancelled events are not projected as upcoming
sessions, and a repeated operation cannot create a second cancellation.

The three edit scopes are: one occurrence; selected occurrence and later
occurrences by splitting the series; and the whole series. Existing exceptions
must remain identifiable. If an edit cannot preserve or explicitly resolve an
exception, reject it with a visible conflict rather than silently deleting it.
The local editor passes an `exceptionGuard` for series and future-series edits:
the selected series ID, original date and observed exception revision (zero
means absent). The service rechecks it immediately before the initial write;
an exact replay reports the already-committed operation idempotently.

## Delegation

The current verified guild GM grants and revokes an explicit season-scoped grant
for an identified guild member and exact groups/raids. GM/Officer authority to
operate existing season functions remains unchanged. Delegates may change only
calendar events and assignments in the granted scope. Assignments reference
existing participants and do not alter enrollment review, season status,
identity, ledger, allocation or guild policy.

At local mutation and receiver acceptance, validate actual sender, same guild,
current authoritative grant, scope, revision and operation contents. A claimed
role or scope in the payload is never sufficient. Missing, stale, revoked or
unverifiable authority fails closed, including while roster state is unavailable.
Do not treat a content hash as a cryptographic signature.

Roster freshness is a separate security prerequisite, not a local cache flag.
Before accepting a grant, revocation or GM-attested commit, the receiver must
request and complete a server-confirmed guild-roster refresh, resolve the actual
sender from that refreshed roster, and verify both the current GM role and the
monotonic grant revision. If the WoW API cannot establish that the received
roster update corresponds to the request, or the roster changes before commit,
the operation remains pending. A cached roster alone must not establish
freshness. This is a required implementation and Retail validation gate; API
event ordering and an atomic guarantee across a later demotion are not assumed.
This freshness prerequisite also applies to local writes. Until it can be
established, the local calendar is read-only and no administrative role inferred
from the cached roster is sufficient.

For delegated writes, a verified current GM must validate and serialize the
proposal against the current grant and entity revisions, then directly attest
the resulting commit to recipients. A recipient must not treat a third-party
relay or a claimed historical author as equivalent to a direct GM attestation.
When the GM is unavailable or freshness cannot be established, the proposal
may remain visibly pending but must not be reported or applied as committed.
Recipients that missed a commit require a direct verified-GM catch-up. This
availability trade-off prevents an offline client from accepting a delegation
that may already have been revoked; hashes alone cannot prove freshness.

## Synchronization and migration

Introduce an explicit peer capability and bounded entity transfers. An old peer
must not be treated as having replicated calendar data. Validate schema,
references, actual sender, authority, size, revision and parent before applying
any detail; reject unsupported future schemas without replacing saved data.
Concurrent branches are reported and retained for review, not resolved by
last-write-wins. Duplicate and out-of-order delivery cannot duplicate writes.
Guild changes and disabled/developer contexts retain existing isolation.

Legacy season schedules, revisions and ledger records remain untouched. Read
legacy schedules as legacy; never manufacture group, instance, assignment or
delegation identity. An explicit migration, if added, must be idempotent,
non-destructive, versioned and tested with existing and future schemas.
Until calendar import conflict handling is implemented, a full import containing
calendar data is explicitly rejected. A full import against a local calendar
also rejects a different seasonal roster at preview and confirmation; an omitted
roster leaves the existing one intact. Full restore preserves an existing local
calendar, reports it as kept, and restores a snapshot calendar only when the
local calendar is absent; the retained snapshot is not silently discarded.
Until a reference-aware merge is implemented, a full restore involving either
calendar requires identical live and snapshot seasonal rosters and valid season
and enrollment references, including historical records. Preview and confirmation
fail closed with `CALENDAR_RESTORE_REFERENCES_CONFLICT` otherwise.

## Projection and interface

Registration boundaries are derived from the selected seasonal roster's existing
timestamps and lifecycle; they are not calendar entities and need no calendar
write, grant or synchronization. Display their client-local civil date explicitly
and preserve the actual registration status. Missing calendar session data remains
missing rather than being presented as an empty or synchronized calendar.
Selecting a boundary navigates to the matching season through the existing
Player or Officer route and cannot change registration or ledger state.
Absent or invalid timestamps are not invented. Preserve season-specific drafts
and invalidate previews/confirmations when the selected season changes.

Generate occurrences only for the visible month and its calendar-grid padding.
An unbounded season must not create an unbounded recurrence. Show civil date,
time basis, difficulty, group and instance; distinguish missing, stale and
conflicted sync state from an empty calendar. Do not promise automatic DST or
time-zone conversion without a verified WoW API and corresponding tests.
With 1,000 sessions on one date, the view must still mount only 42 day selectors
and at most ten session rows. The read-only month-page projection returns daily counts, totals, up to two
ordered previews per date and one selected-day page without retaining the whole
month. Day cells show the previews and the number of additional sessions; the
selected day retains its paginated complete list. Legacy weekly patterns stay
separate and must not be presented as confirmed dated calendar events.
The read-only legacy projection accepts optional strict civil `startDate` and
`endDate` on caller-supplied entries and filters candidate dates inclusively.
It still does not apply season timestamp bounds or assert confirmed sessions.
This read path is not connected to the visible calendar and does not authorize
or enable entry, storage or sync of those fields.
Existing full projection APIs remain available; transient work may depend on the
requested page and the number of sessions on that day. Mutation and audit storage must not repeatedly
copy the complete history without a measured acceptable bound; capacity failures
must preserve existing data and be visible.
