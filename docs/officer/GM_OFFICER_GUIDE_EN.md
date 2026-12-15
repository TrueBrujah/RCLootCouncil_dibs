# GM / Officer Guide

This guide covers setup, administration, audit, recovery, and release checks for
RCLootCouncil_dibs.

This guide describes current source; see the [published/local version distinction](../../README.md#downloads).
Navigation labels are localized, and disabled modules can hide their pages.
Screenshot paths marked pending identify missing Retail captures, not delivered
images or proof of current-client validation.

### Operational consolidation — 0.9.1-dev.5 candidate

The dashboard shows service state and a contextual next action before activity and
statistics. “Season available” is a data-availability statement, not a guarantee of
accounting integrity. Recovery diagnostics remain separate from authorized history
reads. Missing optional RCLootCouncil integration does not globally block standalone Dibs.

“Close without correction” describes a conclusion without changing Dibs balances.
Its existing canonical prerequisites still apply; the release gate remains closed
in this candidate. Delivery receipt is neither approval nor confirmation of guild-wide
convergence. Local backup snapshots share the addon’s SavedVariables files: keep an
independent copy before cleanup. Fresh external canonical recovery still awaits its
authority decision. Actual Retail interaction remains unverified (N16–N18).

## Purpose and limits

### Progressive setup — 0.9.1-dev.5 candidate

A fresh guild installation exposes only **Guided Setup**. Choose a profile,
review changes and configure the guild foundation with the required permissions;
the custom profile also exposes foundation setup inside the wizard. Configuration
tools then appear, followed by operational pages when their own season,
published rank-rule and ledger prerequisites are satisfied. A wizard stage click
or bootstrap season does not complete setup. Optional integrations remain optional.

Upgrades retain historical review and repair workflows. Members see a public
waiting page until guild setup permits their sections; enrollment is available
before season activation. Published category names and descriptions belong to your
guild, without a fixed progression weekday or universal Officer/Core assertion.
Add raid nights with a named day and clock input instead of protocol syntax.

Season preparation uses the same organization in **Configure**, direct creation
and draft editing: name, required dates and one **Normal / Heroic / Mythic**
checkbox group first. These choices are both raid difficulties and player signup
categories; select at least one. After registration opens, players can choose one
of these categories when multiple choices are available; requested path and Officer
review remain separate. Optional nights, end dates, rules and
supplementary settings use expandable sections with summaries. Collapsing a section
retains its inputs; a validation error opens the relevant section. Save the chosen
categories before opening a draft's registration. Published custom categories and
existing registrations remain unchanged; the technical catalog is available only
for already-published seasons. Historical descriptors removed from a draft are
retained inactive, not deleted.

In the season's supplementary settings, expand rank allocations to review each
guild rank with the same enable and +/- controls as **Rank Rules**. Save each
working value explicitly; unconfigured ranks remain unconfigured until saved.
Publish the season allocation snapshot separately before activation. Changing
these settings does not rewrite existing ledger entries.
Guided Setup's rank correction prefers your selected editable raid season, then
the editable accounting season, then the only editable season. It opens
Configuration with the rank controls expanded (stage 3 for drafts); it does not
activate that season. If several seasons remain ambiguous, select the intended
season rather than configuring another season silently.
Season Operations now shows dates and the approved-enrollment count before the
actions. The full roster is loaded only when opening Roster.
For published categories, edit names, descriptions and active flags in named
fields (four entries per page); existing IDs are immutable, and unsaved drafts
are retained by season. Saving requires a reason and the original revision.
Reload explicitly to discard a stale draft. Adding a category does not save it.
Rules have rich-text source editing and rendered preview; promotion criteria
remain plain text. URLs do not open an external browser. This is not WYSIWYG:
editing or previewing never publishes a rule. Expand rules in Configuration;
**Publish season rules and Core criteria** appears before the editor. Enter a
change reason; only GM/Officers publish. Players see the **published revision**,
never your local draft. Conflicts retain local input; **Reload** discards it explicitly.
When a new publication is received, an open Player rules view refreshes and shows
the revision; offline clients catch up during their next valid synchronization.

Before activation, Configuration also offers **Season dates and weekly raid nights**
in registration-open, review and ready states. Edit dates, hours and weekdays,
then enter a reason. **Review dates and raid nights** displays the resulting
registration status without saving; **Confirm and save dates and raid nights**
appends an audited revision. Changed input, reason, revision or effective status
requires another preview. Active, completed and archived seasons remain locked.
Existing enrollments, rules, allocations and ledger remain unchanged. Older
clients cannot follow timing revisions and must upgrade.
Individual raid nights do not yet support start and end dates; the season's own
dates do not create dated calendar events.

In **Configure**, progression and standard profiles can also prepare a raid-season
draft. Select **Prepare a raid-season draft with this setup**, enter its name,
season/registration dates, categories and optional raid nights/rules, then use
**Apply this setup** once. The form is optional and does not guess your guild's
raid nights, promotion rules or allocations. Invalid input stays on Configure.
The result links to Seasonal Roster for review; publishing, opening registration
and activating remain explicit steps. Existing raid seasons are preserved, and a
disabled Seasonal Roster module is not enabled by this action.

Once an enabled, accessible seasonal workspace contains seasons, **Seasons**
is the single season navigation entry; **Seasonal Roster** remains its name in
empty/disabled contexts. **Seasons** and **Season calendar** are under **Guild
Rules**; **Guided Setup**, **Guild Setup Checks**, and **Guild Ledgers** remain
under **Guild Setup**. Use **Season Operations**, **Configuration**, **Roster**,
**Identity Review**, and **Revision History** to find each task. Switching tabs
does not submit changes; the selected season and unfinished entries remain in the
open window. Creation remains a separate ordered form. **Revision History**
provides **Historical accounting seasons** and **Historical / advanced rank
rules** with **Back to Seasons**. Old routes remain supported; they are not
additional default navigation entries.

### Season calendar — local trial

In **Season calendar**, select a season to inspect locally stored calendar data.
Each day shows up to two session previews; select it for the complete paginated
list. Historical raid nights appear separately, read-only, and are not dated
calendar events. The season's registration status and opening and closing dates
are shown separately from sessions (local calendar day of this computer, no
realm-time conversion); **Manage this season's registration** opens that season
in Seasonal Roster's Season Operations without opening registration or creating
an event. Clicking a registration marker in the month grid uses the same route,
even when session data are missing.

**Data stays on this client and is not synchronized.** Other players will not
automatically see this calendar. Calendar edits and delegation are unavailable:
the current guild roster cannot prove that administrative authority is fresh.
Check overlaps and season boundaries yourself; this trial does not check them. Large calendars
may consume substantial memory. Retail validation is pending; do not use this as the guild's
authoritative calendar.

A full backup restore is refused if the calendar and seasonal roster histories or
references are incompatible. A full import cannot replace the roster with a
different one while a local calendar exists. Review both before recovery.

Real-client checks: [N01–N12](../audits/0.8.12-TESTS-RETAIL-FR.md).

Dibs provides a seasonal ledger, Pre-Dib requests, eligibility checks, and
private audit evidence around guild loot. RCLootCouncil is optional and, when
installed, remains the voting and loot-session interface.

Dibs does not choose a winner automatically, replace RCLootCouncil voting, or
rewrite RCLootCouncil history. A Pre-Dib is not a debit. A Drop-Dib creates one
ledger debit only after a valid finalized award and remains idempotent on replay.

_Pending Retail capture: grouped Officer navigation and Dashboard —
`docs/assets/guides/screenshots/en/officer/officer-overview.png`._

## Authority and security

The Guild Master and configured verified Officers administer Dibs. Council
membership, Raid Leader status, Raid Assistant status, and RCLootCouncil Master
Looter status alone do not grant Dibs administration. Unknown or unverifiable
identities fail closed.

The RCLootCouncil Master Looter has a narrow exception: a verified finalized
qualifying DIB award may trigger the configured debit. That role cannot grant,
refund, configure, or otherwise administer Dibs unless it is also an authorized
GM or Officer.

## Installation and first launch

1. Install the `RCLootCouncil_dibs` folder under `Interface/AddOns/`.
2. Enable it and run `/reload`.
3. Open `/dibs officer` > **Guild Setup > Guided Setup**. `/dibs options` also
   provides configuration and launch controls.
4. Complete the three primary stages:
  - **Choose**: select Progression raid, Standard loot, or Custom/advanced.
    The profile explains who it is for, why it is useful, and what it leaves
    unchanged.
  - **Configure**: review every planned action, expected result, preserved
    record, and deferred GM approval before selecting **Apply this setup**.
  - **Verify**: review the current authoritative guild state after setup.
5. Correct red **Blocking** results before relying on live raid accounting.
  Every blocker explains what DIBS checked, why it matters, and provides a
  direct button to the relevant Officer page. Amber warnings require review
  but may describe non-blocking or currently unavailable context. Blue
  optional results, such as RCLootCouncil not being installed, do not prevent
  standalone DIBS use.
6. Run `/dibs readiness` and a dry-run before the first live raid.

The Dibs icon beside the minimap is a shortcut to the appropriate Player or
Officer view. It never grants authority; the same permission checks still
apply.

A normal Guild Master does not need to run `/run` commands or call internal
APIs to reach a working guild ledger. Guided Setup shows what needs
configuration, Guild Setup Checks verify the one-time guild configuration and
synchronization, Raid Readiness checks whether DIBS is ready for this raid, and
Guild Ledgers handles the guild active ledger, ledger approvals and canonical ledger activation
through the existing authoritative modules.

Setup and readiness warnings have specific next steps and hover help on their
status and correction buttons. The destination page identifies its current
blockers/warnings under **What needs attention on this page**. Correct the
reported issue through the existing controls, then use **Verify again**: resolved
issues disappear. Help does not apply changes or bypass confirmations. Outside a
raid, a live Master Looter check waits for the intended raid context; changing
guild roles is not a remedy.

## Rank allocation reconciliation

Guided Setup keeps **Rank Rules** publication separate from **Allocation
Reconciliation**. Open **Automatic Dibs** to compare each current roster
member's rank rule with their assigned seasonal allocation. A positive
difference can be granted only after an explicit confirmation and a required
reason; non-coordinator actions remain pending until the coordinator commits
the canonical ledger transaction. Reconcile All processes members independently
and reports committed, pending, stale, skipped, and failed outcomes.

When reconciliation is unavailable, the page shows the reason instead of an
inert button (for example **Sync behind** when this client is behind on guild
synchronization). Use **Fix synchronization** from that page, then retry.

In **Rank Rules**, disable Dibs for ranks that should not receive starting
allocations. Members of disabled ranks are omitted from allocation warnings;
their existing ledger allocations are preserved.

A negative difference is informational only. Previously assigned Dibs stay
granted after demotion, including Dibs already spent; there is no clawback,
negative balance adjustment, or debt. The legacy Assignments option remains
available and routes through the same protected reconciliation service.

**Related but distinct pages** exist under Officer > Overview and Guild Setup —
use the one that matches what you're trying to do:

| Page | Purpose |
|---|---|
| **Guided Setup** | Three-stage turnkey workflow. It documents and applies a reviewed recommended profile through existing authoritative services, then points every unresolved blocker to its correction page. Custom mode leaves all settings unchanged. |
| **Guild Setup Checks** | One-time guild configuration and synchronization: season, policy, rank rules, authority, installation, local state, Loot Rules, loot types, local services, and synchronization state. Guided Setup's final step uses these checks. Raid context is not required. |
| **Raid Readiness** | Answers "is DIBS ready for this raid?": one rolled-up Guild setup item, raid context, RCLootCouncil, Dib response projection, channels, synchronization state, and **Raid members with DIBS**. Online raid members without DIBS, or needing an update, produce a warning, not a blocker; they can still loot but cannot see or send Dibs. |
| **Guild Ledgers** | Guild active ledger (imposed on every member), approved/pending/archived ledgers, ledger proposals, and canonical-ledger activation (the "Ledger" step in Guided Setup). Handles legacy-data reconciliation and one-time ledger activation; safe to reopen on an already-active guild (it reports `Ready` and changes nothing). |

_Pending Retail capture: Guided Setup Choose/Configure/Verify, blockers and
correction links — `docs/assets/guides/screenshots/en/officer/officer-setup.png`._

## Slash commands

```text
/dibs options
/dibs readiness
/dibs dryrun <itemID/link> <winner> <response> <finalized|test|pending> [session]
/dibs season create [name]
/dibs season set <id>
/dibs season list
/dibs rank set <index> <amount> [name]
/dibs rank list
/dibs grant <player> <amount>
/dibs use <player> <amount>
/dibs review
/dibs reconcile
/dibs data
/dibs backup
/dibs profiles
/dibs import
/dibs export
/dibs debug report
/dibs debug rc
```

## Seasons, ranks, permissions, and policy

Use the season workspace's **Configuration** to define its policy and guild-rank
allocations, then publish explicitly. Legacy **Seasons** and **Rank Rules**
tools remain under **Revision History**, or in the original navigation when
the workspace is empty, disabled or inaccessible. Confirm the active season and zero
allocation behavior before a raid.

Choose an installation mode:

- `STANDALONE`: Dibs manages requests, balances, and local accounting without a
  live RCLootCouncil session;
- `RCLootCouncil`: RCLootCouncil manages the loot session while Dibs validates
  evidence and accounting;
- `AUTO`: use the integration when available and retain local operation when it
  is absent or unavailable.

## Multi-Ledger Management

Dibs supports partitioned ledgers within the same guild to accommodate multiple raid teams, split runs, or distinct progression rosters without balance interference.

- **Storage Partitioning**: Each ledger maintains independent transaction logs and player balances (`guild-primary` is the default).
- **Proposing a Ledger**: Verified Officers can propose a new ledger through the Officer UI.
- **Guild Master Approval**: Proposed ledgers remain inactive until explicitly approved by the Guild Master in Officer > Guild Setup > Guild Ledgers.
- **Guild Active Ledger**: In Officer > Guild Setup > Guild Ledgers, the Guild Master or an Officer chooses a target, clicks **Activate for guild...**, then **Confirm activation and guild sync**. Choosing a target alone changes nothing; cancellation leaves the active ledger unchanged. Confirmation publishes the choice through the synchronized operational policy and imposes it on every member: all Pre-Dibs, award proposals and reservations use it. An explicit warning distinguishes a failed sync send from a successful local activation; confirm again to retry. A sent sync is not an acknowledgement from every member. Members cannot override the choice. Until a member has received the imposed ledger from the catalog, Pre-Dib and award creation fail closed. The imposed ledger cannot be archived. The advanced `/dibs ledger set <id>` command remains available.
- **Viewing Other Ledgers**: Anyone, including GM/Officers, can view another approved ledger read-only from the "View ledger" dropdown (`/dibs`, Officer > Dashboard, Officer > History, or `/dibs ledger view <id>`). Pre-Dib submission is disabled while viewing another ledger. Every window shows the active ledger (marked "(Active)"), addon version and sync state in its status bar. Click the status bar to consult a ledger (other ledgers are marked "(Read only)"). Neither the dashboard nor the status-bar menu activates a ledger. Use **Manage ledgers** on the dashboard to open the confirmation workflow.
- **Version requirement**: All members must run 0.8.10 or later once a guild active ledger is set; older clients cannot apply the new policy field and their policy chain stops updating.
- **Catalog Synchronization**: The approved ledger catalog (`LEDGER_CATALOG`) replicates automatically across all guild members.
- **Permanent deletion**: Only the Guild Master can permanently delete a non-default ledger after it is archived. The Officer UI requires a second confirmation, records a governance audit entry, and synchronizes an idempotent deletion tombstone to the guild. The default ledger and active or approved ledgers cannot be deleted.

## Officer Administration Empowerment

Verified Guild Officers can initialize setup proposals, configure seasons, adjust rank rules, and work through Guided Setup without fatal `GUILD_MASTER_REQUIRED` blockers:

- Officer initializations create a `PROPOSAL_CREATED` setup state.
- Operational policies and newly proposed ledgers remain clearly marked as pending GM confirmation.
- Routine administration (season activation, rank point allocations) is accessible directly to authorized officers when the GM is offline.

## Independent Raid Sessions

When running a raid with pick-up groups (PUGs) or non-guild players, Master Looters can start an **Independent Raid Session** (Officer > Integrations > Independent Raid):

- **Ephemeral Local Accounting**: The session tracks starting point allowances locally without affecting guild ledgers.
- **Strict Network Inhibition**: All outgoing synchronization to `GUILD`, `OFFICER`, and `RAID` addon channels is completely paused while an independent session is active.
- **RCLootCouncil DIB Integration**: Raiders only need the standard RCLootCouncil addon. Selecting the "DIB" response button deducts from their ephemeral session points. Free awards (non-DIB responses) spend zero points.
- **Award Reconciliation**: After the raid, Officers can review recorded awards and optionally reconcile eligible items into an approved guild ledger.

## Guild Loot Rules

Loot Rules are guild authority, separate from Rank Rules and OperationalPolicy.
The GM reviews the complete dynamic loot-type draft, then selects **Adopt
reviewed Loot Rules** once. Later edits remain a local draft until **Publish
Loot Rules changes** succeeds. A failed publication leaves the prior catalog
revision effective. Do not tell the raid a change is active until the success
state is shown.

Verified Officers can edit the local draft and apply the Dibs loot-policy
preset. Officers cannot adopt or publish the guild-wide rules; those actions
remain GM-only. Local legacy maps remain preserved for recovery and do not
override an adopted snapshot. DIBS derives supported
keys from the existing RCLootCouncil option source, and the same guild values
drive Adventure Guide eligibility and Dibs response buttons.

Raid Readiness reports the exact `Guild Loot Rules` state. `GUILD_LOOT_RULES_READY`
means this client has a validated snapshot; `GUILD_LOOT_RULES_NOT_CONFIGURED`
and `LOCAL_LEGACY_ONLY` are not guild-wide readiness;
`GUILD_LOOT_RULES_SYNC_BEHIND` keeps the last received snapshot effective while
recovery proceeds; `GUILD_LOOT_RULES_INCOMPATIBLE` requires updating DIBS;
`UNAVAILABLE` means the dynamic option source could not be loaded. SyncV2
rejects peers advertising 0.8.x or older from this candidate's 0.9.x family. Ask affected members
to update rather than changing local settings to compensate.

**Loot Eligibility** separates **Loot Policy** and **Balance Review**. For a
season represented in the roster, **Review this season's Main/Alt** opens that
season's **Identity Review**, including suspension, rather than a second form.
**Main/Alt Review** remains for native-only seasons or an unavailable seasonal
route/module. Reviews and corrections retain their existing permissions,
reasons and confirmations. In **Announcements**, use **Templates**, **Delivery
Channels** and **Preview** to find each task; test sends remain explicit.
Under **Delivery Channels**, **Enable public announcements** and **Enable officer
announcements** switch each announcement kind off or on. Disabling stores the
channel as None in the published policy; enabling restores the previously
selected channel (default Guild or Officer).

Configure supported loot families, announcement channels, and the Pre-Dib mode:

- `WILD_OPEN`: requests may be submitted outside the matching raid according to
  policy;
- `ENCOUNTER`: requests require the matching raid and difficulty context.

_Pending Retail capture: published Loot Rules and Pre-Dibs settings —
`docs/assets/guides/screenshots/en/officer/officer-policy.png`._

## Readiness and Drop-Dib workflow

Run `/dibs readiness` before live loot. Review season, policy, RCLootCouncil
status, verified Master Looter, DIB response projection, raid context, and sync
transport. **Overview > Raid Readiness** also lists online raid members without
DIBS or needing an update; this is a warning, not a blocker.

For a Drop-Dib:

1. Confirm the item family and season policy.
2. Confirm the winner, response, difficulty, and session identity.
3. Confirm the verified local Master Looter and finalized status.
4. Finalize through RCLootCouncil when integrated.
5. Verify one debit, one request fulfillment, and the expected evidence.

Normal, test, failed, pending, incomplete, or duplicate events must not consume
production Dibs. Never fix a debit by editing SavedVariables.

_Pending Retail capture: finalized award and linked append-only correction —
`docs/assets/guides/screenshots/en/officer/officer-ledger.png`._

## Pre-Dib workflow

1. A player submits a supported item request.
2. Dibs validates season, item, difficulty, and mode.
3. Review it in **Requests > Pre-Dib Requests**; **Guild Rules > Pre-Dibs Settings**
   configures request policy rather than player problem reports.
4. Inspect owner, item, request status, and evidence.
5. Let the finalized award fulfill the request when appropriate.
6. Confirm that a replay creates no second debit.

## History, corrections, and audit trail

Use **Requests > Requests** (`/dibs review`, formerly **Review Requests**)
to filter by status, player, or item, inspect evidence,
and resolve a report. Every resolution requires a reason. Balance and target
corrections require explicit confirmation.

Corrections, refunds, revokes, historical imports, and adjustments are
append-only. They add linked transactions and retain actor, timestamp, reason,
before/after values, delta, request reference, and canonical evidence.

### Request follow-up and private delivery (0.8.8)

Use the existing request detail to send a **Public reply**, **Assign to me** or
choose a verified guild officer, and schedule/reschedule a follow-up. The queue
also filters Due, Assigned to me, Waiting for player, Concluded, and Archived.
Last activity and responsibility are explicit. Internal audit reasons are not
public replies. Reminders are per-character, throttled to one per request/hour
while online, and can be snoozed without changing the shared due time.

Delivered requests are writable only on the current verified coordinator client.
Other capable officers receive private read-only replicas (up to 16 online
capable officer peers per bounded pump); this is not remote correction authority.
Unproven epoch/coordinator handoff blocks old shared dossiers. Legacy local-only
dossiers retain their workflow; if changed before first coordinator binding,
their queued submission stops with `REQUEST_LOCAL_DOSSIER_CHANGED` rather than
publishing an incomplete or already-corrected dossier.

After Resolved or Rejected, **Close request**, then **Archive request**, each with
an explicit reviewed reason. Archives remain searchable including stored replies,
evidence references and audit reasons. Closing/archiving never touches accounting.
A linked compensation prevents reopening/reapplying it. At 500 retained dossiers
or 120 audit events, further affected writes fail explicitly; do not delete
history to make space. Oversized private transfers remain in error with their
source retained. Real-client delivery and handoff certification remains pending.

In **Dibs Administration**, choose the guild member and current-season action.
Add and Remove require a reason and explicit confirmation; the audit record
retains the acting Officer/GM, target, previous balance, resulting balance, and
reason. The original history is never edited or deleted.

Use `/dibs reconcile` for the **RC History** historical reconciliation workflow:

1. Select the target season.
2. Filter by date and exact response aliases where needed.
3. Run a read-only preview.
4. Inspect immutable source evidence.
5. Add a transfer note.
6. Confirm the historical DIB once.

RCLootCouncil is an optional evidence provider, not the Dibs ledger authority.
History is never rewritten, and confirmed transfers are idempotent.

### Searching existing history

Use the search and filter controls on the existing Officer ledger, Pre-Dib,
Great Vault, and RCLootCouncil history views to narrow records by player,
item, recorded raid/boss details, date, status, and source where those fields
are available. Enter dates as `YYYY-MM-DD`; date bounds are inclusive.
Missing metadata does not match placeholder text. Clearing one filter
preserves the others, while clearing all filters restores that page's default
scope. Search is read-only; it does not change balances, requests, Vault
records, or historical RCLootCouncil evidence. Existing Officer authorization
and privacy boundaries continue to apply.

### Player activity statistics

Open **Dibs > Statistics** and enter optional `YYYY-MM-DD` start and end
dates. Bounds are inclusive; leave both empty for the full selected season.
The table shows descriptive per-player ledger transaction, award, Dibs granted,
Dibs used, and correction counts. It is read-only and does not change the
ledger or consume Dibs. It is not a fairness score or a ranking of loot
distribution, and it does not count loot that is outside Dibs ledger records.
If undated transactions are excluded by a date filter, the page marks affected
coverage as partial.

## Multi-raid synchronization and recovery

Guild Ledgers (Officer > Guild Setup > Guild Ledgers) is the normal way to initialize
the canonical guild ledger; it never requires understanding ledger epochs,
baseline hashes, or internal protocol states. Those technical values remain
available under its "Show technical details" disclosure and on the
Synchronization page for diagnostics.

Dibs synchronization shares guild-scoped Dibs state and recovery metadata. It
does not share live candidates, votes, responses, or loot-session details between
raids.

Test two clients, reconnect, duplicate delivery, stale revisions, partition,
coordinator handoff, and recovery before relying on multi-raid operation.

Watch for these coordinator states:

- `ACTIVE`: ordered writes may proceed;
- `COORDINATOR_UNAVAILABLE`: ordered accounting may be blocked;
- `RECOVERY_PENDING`: recovery evidence or state is incomplete;
- `HANDOFF_CLOSING`: the previous coordinator is closing its sequence.

Do not bypass these states by editing SavedVariables. Reconciliation must use a
preview, immutable evidence, an explicit reason, and one confirmation.

### Fixing a client marked behind

The Synchronization page lists every recorded reason a client is behind (for
example a ledger gap, missing Pre-Dib detail, or a canonical root conflict).
Its repair tools never edit ledger entries:

- **Fix synchronization** rechecks local data, clears reasons that are now
  resolved, and re-requests what is still missing from online peers in bounded
  batches;
- **Verify again** rechecks local data only;
- **Force clear...** (Guild Master or Officer, with confirmation and a reason)
  clears the local behind flag; peers mark the client behind again if data is
  still missing. Use it only for stuck reasons that cannot be verified;
- **Probe peer** asks one online character for its synchronization
  diagnostics, and **Show report** displays the answer;
- **Repair peer** (GM/Officer) asks one online updated client to re-announce
  available data and request missing details;
- **Resynchronize guild** (GM/Officer) starts the same non-destructive recovery
  on online updated guild clients. Slash equivalents are
  `/dibs sync repair Name-Realm` and `/dibs sync repair guild`.

A repair reply confirms **STARTED** or **BLOCKED**, not successful completion.
Use **Show report** for that reply, then **Probe peer** again after transfers
to check the member's latest state. Combat, sandbox, Independent Raid, unavailable
transport, and old peer capabilities can block recovery. Requests are limited to
once per minute per target; recipients start at most one recovery per minute.
Offline members use normal catch-up when they reconnect; missing or incompatible
addons must be installed/updated first.

Policy and season revisions are fetched in order to the announced target.
Ledger commits still require the verified coordinator; recovery cannot skip a
missing parent or accept a conflicting history just because its revision is
higher. Keep the GM and coordinator online for data requiring their authority.
No reset generation, ledger deletion, or revision renumbering occurs.

When no GM or authorized writer is online, a member that is behind can adopt the
governance, rules or season catalog once **3 different members** announce the
same revision and hash. Revisions are fetched from one of them and applied only
when the whole chain links to local state; every revision must still name the
GM or an authorized writer as its author. A different hash for the same revision
remains a visible conflict, and an older majority is ignored. This is not a
signature: three colluding characters could relay a false revision, which
becomes a visible conflict once the real author reconnects. Ledger commits still
require the verified coordinator.

Available valid copies can restore missing data. In particular, an Officer can
return a player's **own** missing Pre-Dibs through an owner-only projection;
other players' requests and Officer metadata are not included in that recovery.
This restores request history without granting or consuming Dibs. If no valid
source remains, recovery cannot reconstruct lost history: review an available
backup/import through the existing preview and confirmation workflow instead.

### Great Vault review and sync

The **Vault Review** view lists guild-scoped acquisitions and legacy records.
Players see only their permitted projection; complete evidence remains in the
Officer view. Review actions require an explicit reason and preserve original
evidence. Immutable identity conflicts are held for review rather than
replaced by last-write-wins.

Each member must have Dibs running when claiming a reward, with **Pre-Dibs**
enabled. Their **Great Vault** page shows active, unavailable or disabled
capture, readable equipment choices and the last capture result for the
session. This temporary diagnostic is not acquisition history. Mythic
keystones and recognized supplemental rewards are excluded from equipment
choices; delayed tooltip data can retry an already proven capture while its
context remains valid.

After recording, periodic synchronization makes the member and item available
in **Vault Review**. Dibs cannot directly read another member's personal Vault
or automatically recover past claims that were never recorded. Transfers
require authorized owner identity; review decisions require an authorized
Officer. An acquisition is evidence and does not change Dib balances.

Vault synchronization uses bounded `VAULT_DIGEST`, `VAULT_FETCH`,
`VAULT_DETAIL`, and `VAULT_ACK` messages. It rejects cross-guild, unauthorized,
private-evidence, malformed, and incomplete transfers. Reconnect retries are
bounded and idempotent. A guild change does not merge old history, and an
unguilded character keeps its own local ownership scope.

Delivery is not necessarily immediate and still requires a real two-client
Retail validation. Use the
[current Retail test checklist (French)](../audits/0.8.12-TESTS-RETAIL-FR.md)
to check player-to-Officer delivery and catch-up after reconnecting.

_Pending Retail capture: Officer Vault Review —
`docs/assets/guides/screenshots/en/officer/officer-vault-review.png`._

_Pending Retail capture: Synchronization and historical reconciliation —
`docs/assets/guides/screenshots/en/officer/officer-sync-reconciliation.png`._

## Backup, restore, profiles, and disputes

In **Data**:

- **Backups** creates scoped recovery points with size, checksum, and retention;
- **Restore** creates a safety snapshot and requires a preview plus confirmation;
  it never rolls back data shared with the guild: when the local governance,
  rules, season catalog or a ledger is newer than the backup, the local copy is
  kept (listed in the result) and sync catches up the rest. Officer backups
  survive `/dibs factoryreset CONFIRM`;
- **Profiles** separates local presentation from guild policy;
- **Import / Export** validates scope, schema, size, checksum, and deduplication.

Backups are local SavedVariables snapshots. **Import / Export** exports current state.
To export a historical copy, select it in **Backups** and press **Export selected
backup**. Copy the displayed text to a private file or channel yourself; the addon
does not write an external file. The original package and attestations must be
retained. Exports prefer compressed `DIBS-COMP-1` text when a codec is available;
the interface shows compressed/original sizes and explains legacy fallback. The
encoded package must fit 250,000 characters; its original fits 32 MiB and is checked
before decompression. New large backups can retain a compressed original package.
Older backups without retained original text/attestations cannot be exported.
Local restore still works from a valid payload/checksum without a codec. Full-scope
export requires explicit sensitive-data consent; compression does not encrypt it.

To reimport a historical local/guild configuration, paste the package in **Import /
Export**, choose its scope and merge/replace strategy, validate, review the preview,
then confirm. This does not register an external snapshot as a new restore point.
Both compressed and older raw packages are accepted automatically.
That workflow remains incomplete. Full import is a legacy compatibility path and
refuses unknown canonical history; a full export does not establish recovery of a
fresh installation.

At most 16 import previews and 16 restore previews are retained, each for 30 minutes.
If a preview expires or is evicted, generate and review a new one before confirming.
Activating a profile selects only that profile within its owner/scope; a rejected
activation preserves the previous selection.

Full-data packages may contain identities and award history. Keep them private.
A cancelled preview must not change settings, balances, profiles, or history.

Use the dispute center for wrong debit, missing debit, duplicate, wrong item or
player, eligibility, and integration reports. Do not directly edit stored data.

### Data health review

Open **System > Diagnostics** to review guild-scoped invalid season references,
incomplete or duplicate Great Vault acquisitions, acquisitions requiring
verification, and unresolved Vault conflicts. Previews are read-only; use the
existing **Vault Review** workflow for decisions that require an audited reason.
Other findings remain investigation-only.

The **Export health report** contains only scan status, source availability,
and category counts. It is not the anonymized audit export and does not include
record identifiers, player names, raw evidence, or transactions.

Use **Export anonymized audit** for a separate, bounded summary of recorded
audit events and ledger transaction types. Unknown event labels are replaced
with fixed generic values; names, actor IDs, reasons, season identifiers, and
executable transactions are not included. Review the output before sharing it.

## Optional modules and diagnostics

The GM manages optional modules from **System > Modules**. Disabled modules keep
their stored data, hide normal navigation where appropriate, reject stale routes,
and can be re-enabled. Core safety services remain enabled.

Use:

```text
/dibs debug report
/dibs debug rc
```

Diagnostics should not expose live candidate lists, votes, or responses.

## Release checks

Before release or guild rollout, record results for:

- clean ZIP installation and TOC version;
- no load-time Lua errors;
- GM, Officer, player, and Master Looter authority matrix;
- Standalone and RCLootCouncil readiness;
- one finalized Drop-Dib and idempotent replay;
- Pre-Dib modes and item eligibility;
- backup, restore preview, import checksum, and retention;
- dispute correction and append-only audit evidence;
- two-client sync, partition, coordinator recovery, and reconciliation;
- protected-frame behavior, combat deferral, and UI layout;
- the exact WoW build, RCLootCouncil version, actors, evidence, and screenshots.

Do not describe the addon as Retail-production-ready until the manual Retail
checks in `B12_Release_Candidate_Checklist.md` are recorded.

## Troubleshooting and FAQ

### The DIB response is missing

Check the RCLootCouncil profile, enabled response sets, installation assistant,
and the readiness report. Refresh Dibs buttons after changing response sets.

### Why is a debit blocked?

Check season, policy, item family, finalized status, winner identity, Master
Looter authority, session evidence, coordinator state, and module status.

### Can I delete a bad transaction?

No. Use an audited correction, refund, revoke, or historical workflow.

### What does `manual review` mean?

Historical evidence is incomplete or ambiguous. Verify identity, item, winner,
date, response, difficulty, and reason before confirming.

### What if RCLootCouncil is absent?

Standalone balances and requests can remain available. RCLootCouncil evidence,
live award callbacks, and related projections remain unavailable.

### What if a module is disabled?

Check **System > Modules**. Stored data is retained and should return after
reactivation; stale windows and direct routes should fail closed.

## Seasonal roster workflow

The page prioritizes the selected season and its actions. **New season** opens the
creation form; revision history and the category/status catalog remain explicitly
accessible. Closing these sections does not delete existing data. **Save configuration**
does not publish or activate the season. Remote revisions never silently replace
local input: stale saves are rejected and reloading is explicit. Collapsed-section
state belongs to the current UI; persistence across client reloads applies only to
the existing saved Guided Setup draft.

Create a season or edit a draft in four ordered steps: **Basics** (name, required
dates and signup categories), **Schedule** (optional end dates and raid nights),
**Rules and settings**, then **Review and save draft**. Use **Back** and **Next**
to move through the form; entered values remain in place. Correct any validation
error on the step shown. Only the final save creates or updates the draft; it does
not publish rules, open registration or activate the season.

1. Enable the seasonal roster in **System > Modules**, then create a season
   draft with its start and registration-opening dates. Optional closing/end
   dates can be cleared. Review rules, participation statuses, manual Core
   promotion guidance and rank allocations for that season.
2. Open registration and review player submissions and explicit Main/Alt
   declarations. A requested Core path remains separate from an awarded
   status. Main-change approval starts 14 days of Dibs probation.
3. Close registration, approve the intended participants and publish the
   reviewed rank-allocation snapshot. Configure the explicit policy for any
   participant without a guild rank.
4. Inspect the activation preview and resolve its blockers. Review linked
   legacy balances separately: retain the selected Main balance and confirm
   any required Alt correction with a reason. Never sum old balances by
   default. Refresh a stale preview before confirming activation.
5. Activate with a reason and explicit confirmation. The canonical ledger
   writer must be available. Only approved people receive the new season's
   allocations; previous-season balances and transactions remain intact.
6. For active-season rank/allocation changes, review the separate season
   reconciliation and confirm its signed adjustments with a reason. This
   preserves spent Dibs and never initializes unrelated guild characters.
7. Complete the season and archive it after the seven-day grace period.
   Closing registration alone does not complete or archive a season.

Missing sync dependencies keep the prior season current until validation
completes. Disabling the module preserves its read-only history and blocks
mutations. Offline automated tests do not replace the two-client Retail checks
in the [feature validation matrix](../../specs/029-seasonal-raid-roster/quickstart.md).
The [current Retail test checklist (French)](../audits/0.8.12-TESTS-RETAIL-FR.md)
collects the in-game checks; T053 stays open until real two-client validation.
