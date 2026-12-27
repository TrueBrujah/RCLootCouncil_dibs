# Changelog

## Unreleased — 0.9.1-dev.5 working candidate

- (2026-12-09) Record the Feature 011 static route/access baseline and Feature
  016 Ready Check API limitation: no supported non-secret occurrence identity
  was found, so same-occurrence suppression remains blocked pending a safe API.
  Update Feature 031's status to distinguish completed implementation tasks
  from pending Retail-client validation. Documentation only; no runtime behavior
  changed.
- (2026-12-09) Keep ledger recovery fail-closed when a dispute-operation
  transaction retains operation provenance but has lost its `operationId` and
  canonical journal owner. Startup and explicit rebuild no longer reinterpret
  that row as legacy history; regression coverage verifies unchanged ledger
  evidence and a blocked writer.
- (2026-12-09) Reject canonical operations for rejected, closed, or archived
  disputes before they reach the Ledger writer. This closes an authorization
  bypass without changing valid open-dispute handling, ledger history, schema,
  synchronization, or release gates; a regression test covers zero-effect refusal.
- (2026-12-06) Group the Officer seasonal workspace and Season calendar under
  Guild Rules; keep Guided Setup, Guild Setup Checks, and Guild Ledgers under
  Guild Setup. Localize Officer navigation section headings in English and
  French without changing route values, permissions, or legacy fallbacks.
- (2026-12-06) Do not offer `CORE_PROGRESSION` as a new request path for Heroic
  registrations or corrections. Switching an unsaved Core request to Heroic
  selects the standard path with a localized notice; existing Heroic requests
  remain visible as legacy requests. No stored enrollment is rewritten.
- (2026-12-06) Refresh an open Player season-rules view after the client adopts a
  verified published policy revision, with a localized revision notice. Drafts
  remain Officer-only; offline clients catch up through the existing sync flow.
- (2026-12-06) Use WoW class and specialization data in seasonal enrollment:
  show only roles available to the class and specializations compatible with
  selected roles, clear incompatible choices on role changes, and allow a
  manual class choice when WoW cannot identify the character. Persist the class
  token with the enrollment for off-guild characters, and show WoW-localized
  class names for those characters in the public roster. Officer enrollment
  review also shows localized class/spec names and uses selectors for corrections.
  It identifies a Mythic Core progression choice as a Core Raider request,
  without changing the awarded status or guild rank.
- (2026-12-06) Rich-text web links are now clickable: a click opens a small
  window with the address selected, ready to copy with Ctrl+C. Bulleted and
  numbered lists are indented, can be nested up to three levels with Tab and
  Shift+Tab; numbered labels are generated hierarchically (for example `2.`,
  `2.1`, `2.2`, `3.`). The Color button opens a palette with every class color,
  item-quality colors, and a custom color choice, and reports when it cannot.
  The palette now opens beside the Color button and stays within the screen.
  While open, it temporarily uses the `TOOLTIP` frame strata and restores
  `DIALOG` on close; each opening raises it above the active control, including
  when the shared palette is reused. The Blizzard Custom color picker is now
  draggable and clamped to the screen, and applies its choice at the editor's
  saved caret or selection rather than at the end of the document.
- (2026-12-06) Underline (`__text__`) and strike-through (`~~text~~`) are now
  drawn in rich-text previews instead of showing a fallback notice. The Season
  calendar shows the selected season's description, published rules and Core
  criteria, and Core criteria are edited and displayed as rich text everywhere
  (Player registration, Officer configuration, history and revision detail).

- (2026-12-06) Rich-text colors typed in WoW no longer show a stray `|`: the
  parser accepts the escaped `||` separator returned by WoW edit boxes in
  `[[color=#RRGGBB|text]]`.

- (2026-12-06) GM/Officers can open any season revision from Revision History,
  see who changed it, when and why, compare it with the current revision, and
  restore its rules/Core or (before activation) its dates as a new revision with
  a reason, preview and explicit confirmation; history is never rewritten. Add a
  shared draft of rules, Core criteria and optional dates, synchronized only on
  the officer channel to GM/Officers running this version (`seasonalPolicyDraft`
  capability), with stale-draft protection, mandatory discard reason and
  publication as a normal season revision. Adds the additive
  `seasonPolicyDrafts` SavedVariables key; ledger unchanged. Retail two-client
  verification remains pending.
- (2026-12-06) Keep the scroll position when Season, Season calendar and Raid
  Roster pages refresh after an edit; switching route, season or tab still opens
  at the top. Retail verification remains pending.
- (2026-12-06) Add a reason field beside Publish season rules and Core criteria and
  show the publication result there; a missing reason was rejected at the top of a
  scrolled page with a misleading enrollment message. Retail verification pending.
- (2026-12-06) Restore season/registration dates and weekly raid-night editing
  after registration opens, only before activation. Require a reason, effective
  registration-status preview, explicit confirmation and the original revision;
  append audited timing revisions without rewriting rules, enrollments or ledger.
  Timing details require the new seasonalTimingUpdate capability; older clients
  cannot follow these revisions and must upgrade. Clarify published rule revisions
  versus local Officer previews and place publication before the large editor.
  No schema migration or calendar-write authority is added. Retail verification
  remains pending.
- (2026-12-06) Fix rich-text viewer resizing with AceGUI full-width, relative-width,
  and full-height layouts. Use measured frame dimensions instead of layout-mode
  strings to prevent Retail SetSize errors. No data or persistence changes;
  in-client verification remains pending.
- (2026-12-05) Render bold, italic and combined emphasis with approved bundled
  font faces in rich-text previews. Preserve the explicit fallback for underline
  and strike-through; keep native link callbacks bounded and document-scoped.
  Packaging verifies font hashes and license assets. Retail typography,
  scrolling and link behavior remain unverified; no season or ledger data changed.
- (2026-12-05) Fix multiline formatting markers in season previews and apply
  heading and list buttons at line starts. Existing source remains intact when
  previewed; unsupported inline styles still use the visible plain-text
  fallback. Retail confirmation remains pending.
- (2026-12-05) Improve season text previews: show unsupported-style notices
  separately, hide empty formatting placeholders, render validated colors,
  and return focus to the editor after toolbar actions. Saved source, permissions
  and synchronization are unchanged; Retail verification remains pending.
- (2026-12-04) Fix the new season rich-text editor's unclear input and invisible
  preview: separate bordered source/preview areas, width-aware toolbar wrapping,
  minimum visible height, initialized HTML fonts, and an explicit refresh button.
  Reflow the existing plain-text preview after refresh. Existing saves, permissions,
  season fields and synchronization are unchanged; Retail confirmation is pending.
- (2026-12-04) Remove duplicate season navigation when an accessible, enabled
  seasonal workspace exists: one Seasons entry, with legacy accounting seasons
  and advanced rank tools under Revision History. Old routes and disabled/empty
  fallbacks remain compatible. Replace duplicate same-season Main/Alt forms with
  exact-season links, preserving native-only forms and suspension review. Remove
  repeated rank/rules headings. No data, schema, permission or ledger changes;
  post-change Retail validation remains pending.
- (2026-12-04) Address Retail feedback: registration-day markers now open the
  matching enrollment/management tab; Guided Setup rank corrections prefer the
  selected raid season over a different accounting season and expand its ranks.
  Explain Mythic Core Raider requests and officer-only promotion; show useful
  Summary/Operations context. Replace pipe-delimited catalog editing with named,
  paginated fields, preserving IDs, history and stale drafts. Add plain-text
  list/URL insertion and selectable preview, not inline bold/italic WYSIWYG.
  Existing service permissions, CAS, accounting and wire formats are unchanged.
  Post-fix Retail validation remains pending; nothing installed or published.
- (2026-12-04) Keep nested category pages inside the window: a category group
  now sizes to its scroll viewport, which is fitted between its measured top and
  the window footer (and refitted on resize) instead of filling the full height
  and overflowing My Dibs and other pages. Layout only; Retail confirmation
  pending.
- (2026-12-04) The Guided Setup rank step opens the selected editable season,
  then the current accounting season if editable, then an unambiguous editable
  season's Configuration. Multiple unresolved choices require season selection;
  the legacy page remains the fallback when no editable roster season exists.
  Navigation only; no rule,
  publication or ledger change.
- (2026-12-04) Show the selected season's registration status and opening and
  closing dates in the Season calendar, independent of session data, with
  grid markers and a shortcut to the Player registration or Officer management
  page. Read-only: no event, registration change or ledger write; dates use the
  client's local calendar day. No SavedVariables or protocol migration; Retail
  layout remains unverified.
- (2026-12-04) Organize seasonal roster, My Dibs, loot eligibility and
  announcements into task-focused categories to reduce long pages. Navigation
  preserves local drafts and does not change domain data; existing permissions
  and confirmations remain in place. No SavedVariables or protocol migration.
  Retail layout and screenshots remain unverified.
- (2026-12-03) Present each guild rank in season settings with the same
  enable and increment controls as Rank Rules, to simplify configuration.
  Saving remains explicit and season-scoped; the seasonal allocation snapshot
  still requires separate publication. Existing ledger entries are unchanged.
- (2026-12-03) Validate and protect proposed civil-date bounds on historical
  raid nights without silently dropping them in edits, copies or synchronization.
  Setting these bounds remains unavailable until mixed-client compatibility is
  safe; existing schedules and historical revisions are preserved.

## Historical — 0.9.1-dev.4 working candidate

- (2026-12-03) Make the read-only season calendar a larger monthly grid with
  bounded day previews and a paginated detail list for easier browsing. Legacy
  schedules remain separate; writes and synchronization stay disabled. No data
  or protocol migration is required. Retail validation remains pending.

## Historical — 0.9.1-dev.3 working candidate

- (2026-12-03) Record full offline test results for the calendar candidate and
  guided season editor. The results do not certify Retail or enable calendar writes.

- (2026-12-03) Organize direct season creation and draft editing into four
  ordered steps to reduce form clutter. Navigation preserves input and final
  save only creates or updates a draft; publication and activation stay separate.
  Guided Setup has no nested stepper. No SavedVariables or protocol migration.
  Retail layout and screenshots remain unverified.

## Historical — 0.9.1-dev.2 working candidate

- (2026-12-03) Document reported roster request and update-event limitations
  to explain the calendar authority gate. This documentation change does not
  alter addon behavior or data.

- (2026-12-02) Reduce read-only calendar projection memory by returning day
  counts and only the requested page. Existing full projections remain compatible;
  Retail performance and calendar writes remain unverified.

## Historical — 0.9.1-dev.1 working candidate

- (2026-12-02) Add a local-only seasonal calendar trial, with historical
  schedules displayed separately. Calendar writes and remote commits are blocked
  because roster freshness cannot currently be proven; delegation and Retail
  validation remain unavailable. Reject full restores with incompatible calendar
  references or roster history, and reject calendar imports or roster replacements
  that could invalidate local calendar data. This is not a release.

## Historical — 0.9.0 working candidate

- (2026-12-01) Add an isolated, bounded civil-date projection foundation for
  the planned seasonal calendar. It is not loaded by the addon and changes no
  runtime behavior, SavedVariables, or synchronization.

- (2026-12-01) Amend constitution Principle XI to allow GM-approved, narrowly
  scoped operational calendar delegation while retaining all existing Dibs
  administration and accounting protections. The seasonal calendar and its
  synchronization are planned, not yet available.

- (2026-11-19) Reduce periodic Player navigation work using a compact Installation
  projection over the same state calculation. Skip actor/sync diagnostics on
  navigation while preserving full status output, route decisions, live updates
  and form inputs. No cache or polling-cadence change. Targeted regressions:
  145/145 on Lua 5.4.6, Lua 5.1.5 and Fengari; 112 sources compile under 5.1.
  Retail CPU/FPS comparison remains pending (028 T207).

- (2026-11-18) Continue the shared Midnight design on Player History: fixed
  header/pagination, one scrolling viewport and 20-row pages, localized column
  help/detail/empty text and shared FR/EN pager labels. Attach report-category
  help to its form and list. Preserve own-player reads and report boundaries.
  Focused checks: 177/177 on Lua 5.4.6, Fengari and Lua 5.1.5; 112 sources
  compile under 5.1. Retail layout/combat validation remains pending (011 T076).

- (2026-11-18) Scope clarification: 0.9.0 includes the planned review, outstanding
  ideas/features and new design. The preceding version-only bump was premature;
  it is not completion or acceptance of that work. Track the scope in the existing
  [roadmap](docs/PUBLIC-ROADMAP.md).

- (2026-11-18) Provisionally renumber the unreleased 0.8.12 working candidate to
  0.9.0. Align runtime/TOC metadata, current guides and candidate notes.
  This version-only change adds no SavedVariables or protocol migration, does not
  enable canonical corrections, and does not certify the pending performance,
  recovery or Retail gates. Existing 0.8.12 installation evidence remains historical.
  The existing major/minor synchronization rule requires 0.9.x peers: clients
  advertising 0.8.x must update together before participating in the new family.

- (2026-11-17) Integrate dev's additive schema-8 migration, bounded Fengari CI,
  package-name sanitization and honest candidate manifests. Bind pending canonical
  proposals to their authority epoch/coordinator and refuse stale acceptance/retry;
  preserve the actual Ledger refusal code through protected use. Replace placeholder
  proposal checks with real persisted-store tests. Final merged suites: 2,189/2,189
  each on Lua 5.1.5 and Lua 5.4, focused Fengari 186/186, Pester 47/47. Canonical
  corrections remain disabled pending the documented implementation and Retail gates.

- (2026-11-17) Restore the missing historical collection/proposal fixes from the
  approved implementation, and harden malformed scopes and legacy proposal updates.
  Announce coordinator closures immediately and require the actual predecessor
  chain before handoff. Restore localized correction outcomes, a paginated read-only
  historical report, and operation states verified after reload. Keep non-accounting
  request closure available while canonical correction release gates stay closed.
  Align explicit UI fixtures with Guided Setup, prioritize required readiness
  findings, and remove duplicate roster/navigation work. Full Lua 5.1.5 and Lua 5.4
  suites: 2,181 passed, zero failed each; focused Fengari: 767/767. Repair the private
  delivery simulator's Lua 5.1 chunk loading. Sources only; no deployment or Retail
  certification.

- (2026-11-17) Preserve the public Pre-Dib policy on slash, Player UI, loot
  pipeline and Adventure Guide fallback routes; an unavailable public service
  cannot fall back to the internal creator. Reject synchronized request IDs
  claimed in another ledger before initializing that ledger's request store.
- (2026-11-17) Release rejected/stale award reservations locally and through
  separately hashed optional release pages. Retain bounded tombstones across
  reload/reconnection; verify origin and immutable scope, reject invalid pages
  atomically, and keep accounting history unchanged. Existing pending-only
  senders remain supported; older receivers do not gain release convergence.
  Repair roster revision/history and pending-proposal test fixtures. These
  changes are validated offline, not redeployed or Retail-certified in this lot.

- (2026-11-16) Validate registration chronology in new seasons, draft edits and
  publication: registration opens before the season starts and, when both ends
  are configured, closes no later than the season ends. Share validation with
  Guided Setup and the localized FR/EN form; preserve historical dates, sync,
  operation receipts, optional ends and existing lifecycle transitions.

- (2026-11-16) Consolidate the operational dashboard with a separate authorized
  renderer, localized service/action-first layout, truthful season/recovery states,
  explicit non-accounting closure, an owner-scoped Player reply shortcut and clearer
  delivery/backup boundaries. Preserve route IDs, business authority and optional RC.
  Recover approved/archived secondary ledgers at startup without discarding other
  ledgers' operation-state evidence; test serialized receiver interruptions/replay.
  Fix a Lua 5.1 display error for historical enrollments with missing status, repair
  outdated route/rank fixtures and replace diagnostic-only actor-spoof cases with
  assertions. Release gates remain closed; external recovery authority and Retail
  observation are separate outstanding requirements. No installation or publication.

- (2026-11-16) Replace the unassigned canonical readiness probe with runtime
  checks for scoped recovery, verified authority/coordinator, transport, protocol,
  journal integrity and online-peer capabilities. Preserve primary-ledger recovery
  from mixed non-empty history, including receipt by a non-coordinator. Unknown or
  mismatched recovery fails closed. The canonical release gate stays disabled;
  secondary/multi-ledger startup, received-commit fault cuts and independent-client
  recovery were incomplete at that checkpoint and are extended by the consolidation
  above. No publication or Retail certification.

- (2026-11-16) Put remaining Dibs and active Pre-Dibs before optional Main/Alt
  controls in PlayerUI. Load the full eligibility summary only when those controls
  are opened, retain selections across folding, and keep active probation visible
  with a readable end date. Localize Player navigation and identity actions/feedback
  in English/French without changing route IDs, approval or accounting policy.
  No migration or release; Retail layout and interaction remain unverified.

- (2026-11-16) Make Player History details discoverable by left-clicking a row;
  keep right-click access and provide English/French interaction hints. Reuse the
  existing report workflow without changing privacy, review or accounting.
  No migration is required; Retail interaction/layout remains unverified.

- (2026-11-16) Unify new/draft season registration categories and raid difficulties
  into one required Normal/Heroic/Mythic checkbox group, removing duplicate text
  input and the competing draft catalog editor. Save identical choices for player
  signup and raid configuration, retain local resume and require saving selections
  before opening registration. Players can explicitly choose among the published
  unified raid categories without changing requested paths or Officer review.
  Published seasons, historical descriptors and existing enrollments are preserved;
  no service schema or accounting migration.

- (2026-11-16) Redesign season preparation around a consistent essential-first
  form with summarized optional sections. Prioritize selected-season management,
  make creation/history/technical details explicit, and retain input when folding
  sections. Preserve published custom signup categories and independent nightly
  difficulty hints; the later unified-choice refinement applies to new/draft forms.
  Keep separate save/publish/registration/activation actions. No schema, rules library
  or timezone/DST conversion changes; actual Retail layout remains unverified.

- (2026-11-15) Let progression and standard Guided Setup profiles optionally
  prepare a raid-season draft with explicit dates, categories and raid nights in
  Configure. Validate before applying, reuse existing seasonal service authority
  and replay, preserve existing seasons and disabled modules. Publication,
  registration opening and activation remain explicit. Clarify foundation copy.

- (2026-11-15) Require progressive guided setup on a fresh guild installation;
  hide menus and direct routes until their configuration prerequisites are met.
  Preserve upgrade history, repair access and optional integrations. Members see
  safe setup waiting, while seasonal enrollment remains available before activation.
  Replace numeric raid schedule strings with named day/time controls and use guild
  category names without a universal progression weekday or Officer/Core assertion.
- (2026-11-15) Restore the missing approved LibAceGUIWidgets calendar bundle,
  including assets and licenses, without new vendor code changes. Validate
  TOC/XML references and required calendar resources before local deployment
  or CI packaging; fail before modifying an existing installation if incomplete.
- (2026-11-15) Add versioned compressed portable export/import around unchanged
  package bytes, using native WoW capabilities or the existing bundled LibDeflate.
  Validate DEFLATE expansion before decompression; preserve the 250,000-character
  encoded limit and existing 32 MiB raw budget. Keep legacy imports/exports, store
  optional compressed originals for new large backups, and retain local restore
  without a codec. Native Retail execution and full canonical recovery remain open.
- (2026-11-15) Export the selected historical backup's retained original package,
  preserving content, source metadata and checksum. Recheck character ownership,
  guild context, permissions, integrity and the existing portable size limit;
  full scope requires sensitive-data consent. Historical configurations retain the
  existing validated import workflow. External restore-point registration and fresh
  canonical recovery remain incomplete; no package schema or recovery gate changes.
- (2026-11-15) Bound abandoned import/restore previews to 16 per type and 30 minutes,
  and capture each backup payload once for a consistent detached snapshot/checksum.
  Clarify local restore versus current-state export and the unfinished portable
  snapshot recovery workflow; canonical recovery restrictions remain unchanged.
- (2026-11-15) Keep only one active profile per owner/scope after successful
  confirmation, preserve legacy profile selection and character isolation, and
  repair the independent-raid start button's text reader. Remove an unreachable
  legacy PlayerUI constructor while preserving the current window and fallback.
- (2026-11-15) Complete the seasonal roster activation workflow with explicit
  preview, reason and confirmation, initial allocations for approved participants,
  immutable Main/Alt identity snapshots, and dependency-checked guild propagation.
  Compact activation manifests keep the existing 8,192-byte Sync limit.
- (2026-11-15) Add separate active-season allocation reconciliation that preserves
  spent Dibs, season completion/archive, and read-only preserved history when
  seasonal roster is disabled. Historical Main/Alt balance review remains explicit.
- (2026-11-15) Repair Great Vault capture for equipment bundled with keystones or
  supplemental items, localized self-loot messages without a sender GUID, and
  delayed item tooltip data. PlayerUI now displays capture state and its latest
  runtime result and refreshes after a confirmed receipt. Offered rewards are
  not acquisitions; missed past claims are not reconstructed and no Dibs are spent.
- (2026-11-15) Update the FR/EN player and Officer guides and provide the
  [0.8.12 Retail test checklist](docs/audits/0.8.12-TESTS-RETAIL-FR.md).
  Automated focused suites pass, but real-client/two-client gates remain open.
  The canonical dispute correction release path remains disabled; its outstanding
  implementation/recovery tasks are not declared complete by this candidate.

- (2026-11-14) Prevent imported presentation settings from changing guild
  authority, preserve deleted-ledger tombstones through import and restore,
  and keep draft seasons outside active-season selection. Existing ledger
  history and guild policy remain authoritative.
- (2026-11-14) Repair runtime event fallback and shared event delivery, correct
  EncounterJournal event arguments and encounter tuples, and reject invalid
  or oversized sync input before retaining state or deserializing it.
- (2026-11-14) Fix stable table sorting for equivalent case/numeric values and
  fluid-column sizing when weights are unspecified. Add repeatable projection
  work-budget checks for 20, 60, 500 and 1,000 enrollments. These checks do not
  certify Retail layout or performance.
- (2026-11-14) Align the constitution footer with its already approved 2.8.0
  amendment. No governance rule, addon version or release is changed by this
  metadata correction.

## 0.8.12 - 2026-11-09

Initial implementation scope recorded on November 9. The current working
candidate includes the additional changes in **Unreleased** above; this older
entry does not describe the final activation or Vault behavior now under test.

- (2026-11-09) Add the optional seasonal raid roster workflow: dated season drafts,
  player registration, officer review, a privacy-safe public roster, and
  versioned season rules and status definitions. Seasonal roster data uses an
  additive SavedVariables subtree and a Guild-only SyncV2 entity; old ledger,
  season, and history records are preserved. The initial November 9 implementation
  provided a read-only allocation preview; activation and initial allocation
  commits were completed later in the working candidate described above.
- (2026-11-09) Hide legacy guild-wide allocation reconciliation in the setup
  wizard and Automatic Dibs. Before a seasonal roster exists, direct officers
  to create one; afterward, explain that reconciliation awaits the season-scoped
  workflow for approved participants. No legacy allocation is changed.
- (2026-11-09) Keep the Officer route renderer below WoW Retail's 60-upvalue
  limit by storing shared route helpers on its frame. This prevents a Lua
  warning from appearing when the Officer UI loads; page behavior is unchanged.
- (2026-11-09) Keep specific ledger failure codes in protected grant, use, and
  refund results so officers and callers can distinguish coordinator and
  validation failures from a generic rejected action. Close registration at
  its configured end timestamp, including the exact boundary. Add read-only
  preparation and freshness validation for a season activation manifest; this
  does not activate a season. Main/Alt balance review is explicit and retains
  the selected Main balance instead of summing character balances.

## 0.8.11 - 2026-11-03

- (2026-11-03) Raise the addon version to 0.8.11 for the unreleased UI performance,
  guild-database reuse, and development-build identification work below, which
  changes addon behavior after the last published 0.8.10 beta (2026-10-18). No
  SavedVariables schema, protocol, ledger, permission, or governance change; players
  need no migration and guild members on 0.8.10 remain compatible.
- (2026-11-03) Keep every guild roster entry in the shared roster snapshot. The
  snapshot introduced with the UI performance work was built from a table keyed by
  member, which merged two roster entries with the same name into one row. Dibs
  Administration therefore stopped marking those players as ambiguous, and its
  Dibs actions stayed enabled for an identity that could not be resolved. The
  snapshot now keeps one entry per roster position, ordered by member key and then
  roster position, restoring the earlier fail-closed behavior; the member-key
  lookup used for identity resolution is unchanged. No SavedVariables, ledger, or
  permission rule changes.
- (2026-11-03) Keep a UI environment adapter's scale hint when the Player window
  re-renders a page or a palette change restyles an open Officer window. Both
  paths applied the native Midnight scale and overwrote the adapter value that the
  window received at creation, so the window could change size on refresh. Both
  now resolve presentation tokens through the shared adapter path; there is no
  data, permission, or SavedVariables impact.
- (2026-11-01) Avoid recounting every ledger transaction when building ledger
  selector labels. The selector needs only ledger metadata, so its cost no
  longer scales with historical transaction volume.
- (2026-11-01) Split Officer dashboard control timing into the heading/season
  row and ledger selector so in-game reports can identify remaining UI cost.
- (2026-11-01) Reuse the Officer dashboard's resolved ledger choices and active/view IDs
  when rendering its selector, avoiding repeated guild database resolution.
- (2026-11-01) Skip the final full-table fluid-width relayout when no action
  label expanded a column; tables still reflow when an action requires more space.
- (2026-11-01) Report the opt-in Automatic Dibs table width-reflow phase so
  in-game samples can confirm whether action-driven layout work ran.
- (2026-11-01) Resolve presentation adapter tokens once per active UI layout
  batch, then reuse them for widget styling; later batches resolve the profile again.
- (2026-11-01) Report the number and CPU time of widget presentation-token
  resolutions during profiling so batch-cache adoption is visible in-game.
- (2026-11-01) Reuse a single resolved guild database when building the shared
  UI footer status, avoiding repeated guild DB and viewed-ledger lookups during
  Officer route activation. Add opt-in CPU-only timings for the database,
  ledger, and Sync portions of that footer. The status output and ledger
  enforcement behavior are unchanged.
- (2026-11-01) Validate Officer route visibility against the selected static
  navigation entry instead of rebuilding and filtering the entire tree on each
  route change. Add opt-in timings that separate route resolution from shell
  status generation.
- (2026-11-01) Skip the full Setup Assistant evaluation on Automatic Dibs,
  which has no Setup Assistant checks mapped to that page. This removes an
  unrelated cold-page readiness pass without changing its displayed guidance.
- (2026-11-01) Read only the Season Catalog revision and hash while projecting
  Automatic Allocation Details, avoiding a deep copy of the full catalog for
  two scalar fields.
- (2026-11-01) Add opt-in CPU-only Automatic Dibs timings for clearing the prior
  page and building the page controls before its table is reflowed.
- (2026-11-01) Split opt-in Automatic Dibs page-scaffold timing between header
  controls and pagination/table setup.
- (2026-11-01) Split Automatic Dibs header timing into page header, search,
  status filter, and reconciliation controls so the next in-game capture can
  identify which control group dominates.
- (2026-11-01) Split Automatic Dibs table-page construction from its heading
  and status labels in the opt-in render timings.
- (2026-11-01) Build the Automatic Dibs rank-catalog status from the compact
  catalog summary instead of copying the complete season catalog; add an
  opt-in timing for that status projection.
- (2026-11-01) Add opt-in timings for Automatic Dibs table header-cell and
  body-row construction to distinguish widget creation costs.
- (2026-11-01) Avoid attaching redundant generic tooltips to fully visible
  Automatic Dibs table cells; explicitly described and truncated cells keep
  their tooltips.
- (2026-11-01) Add opt-in timings for the Officer dashboard's recent activity
  transaction query, formatting, and history fallbacks.
- (2026-11-01) Build the dashboard's bounded recent Pre-Dibs activity directly
  from matching request/acquisition records instead of constructing and sorting
  a full Officer Pre-Dibs history projection.
- (2026-11-01) Split the bounded dashboard Pre-Dibs fallback timing into roster,
  request/acquisition access and scans, and final line formatting.
- (2026-11-01) Reuse the dashboard's already-loaded Pre-Dibs request history and
  use its warmed fast acquisition snapshot when building the bounded recent
  activity fallback. The state-initializing getter remains the fallback when
  the fast snapshot is unavailable.
- (2026-11-01) Reuse the current guild database while ensuring Pre-Dibs state
  when that database is already resolved for the active guild. Keep the normal
  database resolution path when the guild snapshot is unavailable or stale.
- (2026-11-01) Pass the resolved guild database through Officer season-statistic
  revision and ledger aggregation reads, avoiding repeated SavedVariables
  resolution during a dashboard projection.
- (2026-11-01) Add opt-in Officer dashboard context timings for role, sandbox,
  season, active-ledger, and viewed-ledger resolution.
- (2026-11-01) Resolve the guild DB once for the Officer dashboard and reuse it
  for season, active/viewed ledger, and season-statistics reads. Existing APIs
  retain their DB-resolution behavior when no DB snapshot is supplied.
- (2026-11-01) Reuse the dashboard DB for Governance authority and recent-activity
  revision reads; keep the public Governance snapshot copy and default DB path.
- (2026-11-01) Correct the sandbox phase timer boundary so it excludes the
  dashboard DB resolution phase.
- (2026-11-01) Add opt-in Officer overview UI phase timings for dashboard
  projection, controls, metric cards, Pre-Dibs, service status, activity, and
  technical details to isolate remaining rendering time.
- (2026-11-01) Add opt-in Officer dashboard timings for context/history reads,
  service status projections, encounter state, and final projection assembly.
- (2026-10-31) Keep high-frequency widget render timings CPU-only. The opt-in
  `/dibs perf` widget counter no longer samples global Lua heap before and
  after each widget, reducing diagnostic overhead and avoiding per-widget
  heap deltas that are too noisy to interpret. No gameplay or SavedVariables
  behavior changes.
- (2026-10-31) Avoid temporary table allocations when confirming that AceGUI
  child lists are already dense during widget creation; sparse lists still use
  the existing repair path.
- (2026-10-31) Skip the per-widget render-stat record call while profiling is
  disabled, keeping normal UI construction free of that diagnostic call.
- (2026-10-31) Attribute opt-in widget creation timings to the active Officer or
  Player page so multi-page reports show where widget construction occurs.
- (2026-10-31) Break down opt-in AceConfig callback timing by group and callback
  phase (name, visibility, description, disabled state, values, getter) to
  identify option rendering costs without changing option behavior.
- (2026-10-31) Reuse active Dibs settings and RC button-template store
  references only during one synchronous Officer options render. This removes
  repeated SavedVariables resolution without retaining a cache between renders.
- (2026-10-31) Read synchronization mismatch diagnostics from the already
  resolved Sync state, avoiding repeated SavedVariables initialization during
  status rendering while preserving copied diagnostic results.
- (2026-10-31) Reuse validated active-guild Governance state for compact
  synchronization, installation, and authority digest summaries; malformed or
  unresolved state still uses the normal initialization path.
- (2026-10-31) Reuse validated active-guild season catalog and operational
  policy state for compact digest summaries; unresolved or malformed state
  still follows the existing initialization path.
- (2026-11-01) Add an opt-in CPU-only sub-counter for each lazily prepared
  Automatic Dibs reconciliation snapshot, to localize the remaining table
  reflow cost without changing reconciliation behavior.
- (2026-11-01) Reuse the reconciliation snapshot's resolved guild rank to
  calculate expected allocation, removing a redundant roster scan per visible
  row while preserving fresh validation when an officer confirms the action.
- (2026-11-01) Read only compact governance and policy revision summaries while
  building reconciliation snapshots, avoiding copies of complete histories.
- (2026-11-01) Add opt-in CPU-only phase timings to Automatic Dibs reconciliation
  snapshots to identify remaining repeated read costs without changing results.
- (2026-11-01) Reuse resolved governance state for V2 enforcement checks instead
  of re-resolving the full guild database twice per call; split V2 and Sync-behind
  timing in reconciliation snapshots.
- (2026-11-01) Add opt-in CPU phase timings around Automatic Dibs route rendering
  and its content/navigation layout passes to isolate remaining page latency.
- (2026-11-01) Split Automatic Dibs pre-render timing among shell status, tree
  selection, and layout-batch setup to localize the remaining route overhead.
- (2026-11-01) Attribute Automatic Dibs route timings after normalization so
  section-qualified Officer tree selections are measured too.
- (2026-10-31) Add opt-in CPU-only sub-timings for SetupAssistant and Readiness
  to separate input state, readiness mapping, fingerprinting, scope filtering,
  and probe composition during Guided Setup profiling.
- (2026-10-31) Reuse the validated active-guild database for Readiness season
  and installation-mode reads; unresolved guild identity or malformed state
  still falls back to the existing public accessors. Add CPU-only timers for
  the season and mode reads.
- (2026-10-31) Skip the extra SetupAssistant season lookup when the Readiness
  report already contains both season and policy checks; retain the fallback
  lookup when either check is missing.
- (2026-10-31) Reuse the active ledger ID from Installation's read-only status
  for the Guided Setup Pre-Dibs summary, avoiding a second active-ledger
  resolution while preserving Pre-Dibs ledger approval validation.
- (2026-10-31) Aggregate Guided Setup rank allocation reconciliation directly
  by rank, avoiding temporary per-member detail rows when the page only needs
  missing/surplus counts; detailed reconciliation callers keep their existing
  row format.
- (2026-10-31) Reuse the current resolved guild database within Installation's
  active-ledger and history-presence checks while keeping imposed-ledger
  enforcement; add opt-in CPU sub-timings for its identity/synchronization
  checks.
- (2026-10-31) Reuse Installation's current guild DB for Sync-behind and
  writer-compatibility checks, preserving their existing identity and protocol
  validation.
- (2026-10-31) Reuse the resolved guild DB and seasonal rules through the
  Guided Setup rank summary, compact reconciliation, and batch allocation
  projection to avoid repeated database resolution.
- (2026-10-31) Reuse the module-management diagnostics governance result in the
  Officer Modules heading instead of resolving the same governance state a
  second time during one render.
- (2026-10-31) Add opt-in CPU sub-timings for Officer Modules policy snapshot,
  authorization diagnostics, and view construction; profiling remains off by
  default and does not change module policy behavior.
- (2026-10-31) Resolve Officer Modules effective feature states as one batch
  using the current module-policy snapshot instead of re-reading definitions
  and policy values for every feature row.
- (2026-11-01) Reuse Loot Rules authority, edit permission, and button-template
  values during one Officer page render; mutation callbacks still revalidate
  permission before applying changes.
- (2026-11-01) Add opt-in CPU sub-timings for Automatic Dibs row sorting,
  projection, table rendering, and reflow; profiling stays off by default.

## 0.8.10 - 2026-10-17

- (2026-10-18) Make setup warnings actionable: Guided Setup, Guild Setup Checks,
  and Raid Readiness now provide specific EN/FR correction instructions and hover
  help. Their destination pages identify current blockers/warnings, explain what
  to do, and recheck on refresh so resolved issues disappear. Expected missing
  raid context is distinguished from an in-raid Master Looter problem. Help and
  navigation do not perform configuration changes or grant permissions.
- (2026-10-17) Let a member stuck BEHIND catch up when no GM or writer is
  online: once **3 different roster members** announce the same governance,
  operational policy or season catalog revision and hash, the member fetches the
  missing revisions from one of them. The records are kept aside until the whole
  chain links from the local state to that hash, then applied with the original
  author's authority (the record must name the GM or an authorized writer as its
  author; this is not a cryptographic signature). A different hash for the same revision stays a visible
  conflict and is never overwritten; an older majority is ignored.
- (2026-10-17) Officer backups now survive `/dibs factoryreset CONFIRM` and
  return to their guild on the next load. Restoring a backup no longer rolls
  back data shared with the guild: when the local governance, policy, season
  catalog or a ledger is newer than the backup, the newer local copy is kept
  and listed in the restore result, and sync catches up the rest. A guild-scope
  backup no longer rewrites a published season catalog.
- (2026-10-17) Let GM/Officers request non-destructive recovery for one online
  member or the guild from Synchronization, or `/dibs sync repair <player|guild>`.
  Updated clients re-announce available data and request missing details through
  existing authority, ownership, privacy and hash checks. Replies confirm
  startup, not completion; conflicts remain visible and are never overwritten.
  Season/policy recovery now advances in order to the final announced revision
  instead of losing its target during parent recovery. A returning player can
  recover their own missing Pre-Dibs from an Officer copy through a projection
  excluding officer metadata, without creating ledger transactions.
  No reset generation, ledger deletion, or revision renumbering is introduced.
- (2026-10-17) Add a hidden local factory reset: `/dibs factoryreset`, then
  `/dibs factoryreset CONFIRM` within 60 seconds, erases every Dibs
  SavedVariable on this client (ledgers, history, Pre-Dibs, settings, window
  layout, sandbox) and reloads the UI as if the addon was never installed.
  Refused in combat; local only, no sync traffic, RCLootCouncil untouched.
  Officer backups are kept (see above).
  Guild sync may later restore shared guild ledgers.
- (2026-10-17) Prevent accidental guild ledger changes from ordinary selectors.
  Dashboard and status-bar ledger menus are consultation only, including for
  GM/Officers. In **Guild Setup > Guild Ledgers**, choose a target, click
  **Activate for guild...**, then explicitly **Confirm activation and guild
  sync**. Selection and cancellation do not change the policy or send sync.
  Confirmation rechecks authority, combat and the previous active ledger.
  Guild sync failures are reported separately from local activation and can
  be retried without creating a duplicate policy revision.
- (2026-10-17) The Officer dashboard now shows the statistics and recent
  activity of the ledger selected in **View ledger**, with a **Read-only**
  badge when it is not the guild active ledger. Viewing never activates it.
  The badge occupies its own line below the controls so it does not push
  **Manage ledgers** off the selector row when switching ledgers.
- (2026-10-17) Show the **Dib** button on RCLootCouncil "Items with special
  effects" (`SPECIAL`, e.g. on-use trinkets) and `RARE` response sets: these
  RCLootCouncil type codes now resolve to the Dibs **Other** loot type instead
  of an unknown type that removed the Dib response.
- (2026-10-17) The status bar at the bottom of every Dibs window now shows
  `(Active)` next to the guild active ledger and is clickable: everyone,
  including GM/Officers, can view another ledger
  read-only (marked `(Read only)`). Ledger selectors use the same labels.
- (2026-10-17) Block an ineligible **Dib** response in the RCLootCouncil loot
  frame: the greyed Dib button was only visual and a click still sent the
  response. Dibs now refuses it before RCLootCouncil sends it and explains why
  (no available Dib and no confirmed Pre-Dib). The button tooltip now shows
  `no-dibs-available` instead of `none`, and a recycled RCLootCouncil button
  that is no longer a Dib slot is re-enabled. Allow public Pre-Dibs still only
  controls Pre-Dib submission; accounting already rejected such awards.
- (2026-10-17) Reorganize the Officer navigation: a new **Guild Setup**
  section groups Guided Setup, Guild Setup Checks and **Guild Ledgers** (the
  former System > Guild Configuration page); Pre-Dibs Settings moves to
  **Guild Rules**. Routes and slash commands are unchanged. Guild Ledgers now
  shows the guild active ledger selector, every approved ledger (including the
  default one) with its transaction count, pending approvals, archived ledgers,
  ledger proposals and guild activation. Proposing or approving a ledger now
  reports its real failure reason instead of always reporting success.
- (2026-10-17) Add a **guild active ledger** chosen by the GM or an Officer
  (confirmed in Officer > Guild Setup > Guild Ledgers, or through the advanced
  `/dibs ledger set <id>` command) and imposed on every member
  through the synchronized operational policy (new `activeLedgerId` field).
  Pre-Dibs, award proposals and reservations always use it; creation fails
  closed until the imposed ledger is known locally, and it cannot be archived.
  Anyone can **view** another ledger read-only (`/dibs ledger view <id>`), with
  Pre-Dib submission disabled meanwhile. Every window status bar shows the
  active ledger, addon version and sync state. The legacy raid ledger broadcast
  now requires GM/Officer authority and is ignored once a guild ledger is set.
  **All members must update to 0.8.10**: older clients reject the new policy
  field and stop following policy changes.
- (2026-10-17) Scope pending award reservations to their ledger, so a pending
  award no longer reduces the available balance shown in other ledgers. Legacy
  reservations without a ledger count against the active ledger.
- (2026-10-17) Fix the inverted "Allow public Pre-Dibs" effect on the
  RCLootCouncil Dib button: a candidate with an active Pre-Dib stays eligible
  even when no available Dib remains. Balances and debits are unchanged.
- (2026-10-17) Add **Enable public announcements** and **Enable officer
  announcements** switches to Announcements. Disabling publishes the channel as
  None through the existing synchronized announcement policy; enabling restores
  the previously selected channel (default Guild/Officer). No schema change.
- (2026-10-17) Repair SyncV2 clients stuck "behind": record every behind reason
  instead of only the latest, fetch only Pre-Dib details the sender can serve,
  split detail fetches into batches of 32, and clear each reason only when its
  data is verified. The Synchronization page lists reasons and adds **Fix
  synchronization**, **Verify again**, GM/Officer **Force clear...** (local flag
  only, with confirmation and reason), and peer probe/report/repair tools. No
  ledger entry is edited; no protocol change.
- (2026-10-17) Explain why Automatic Dibs reconciliation is unavailable (for
  example synchronization behind) instead of showing inert individual and
  Reconcile All actions, with a direct **Fix synchronization** route.
- (2026-10-17) Separate **Guild Setup Checks** (one-time guild configuration and
  synchronization, used by Guided Setup's final step) from **Raid Readiness**
  (rolled-up guild setup, raid context, RCLootCouncil, channels, synchronization
  state). Raid Readiness warns, without blocking, about online raid members
  without DIBS or needing an update. `/dibs readiness` is unchanged.
- (2026-10-17) EN/FR strings, officer guides, generated documentation, and
  focused Fengari coverage updated. Retail validation of the sync repair,
  reconciliation actions, announcement switches, Dib button, and raid addon
  warning remains pending.

## 0.8.9 - 2026-10-16

- (2026-10-16) Align current documentation with the implemented application:
  replace obsolete setup/navigation instructions with three-stage Guided Setup
  and grouped Officer pages, update EN/FR guide scope and pending screenshot
  inventories, complete the TOC module inventory, correct persistence schemas
  and the narrow RCLootCouncil award-authority contract, and distinguish legacy
  sync from V2/private request delivery. Mark historical evidence explicitly
  and point installation links to the published stable 0.8.9 ZIP. Written
  after the 0.8.9 package was published; documentation only, so the packaged
  addon is unchanged and no behavior, data, or protocol migration applies.

- (2026-10-15) Make the minimap icon movable and resizable: drag it with the left button around a round or square minimap edge, and adjust its size from 50% to 200% in **Player > Preferences** or with `/dibs minimap scale <50-200>`. `/dibs minimap reset` (or the Preferences button) restores the default position and size. The icon now uses the standard round minimap-button frame (gold ring, dark background, round-masked logo) like LibDBIcon addons such as BugSack. Clicks are unchanged. The angle and scale are stored per character in local settings (`minimapButtonAngle`, `minimapButtonScale`), with invalid values ignored; no guild data, ledger, or protocol change. EN/FR strings and player guides updated; Retail validation remains pending.

- (2026-10-15) Guard secret WoW system messages before parsing whisper-failure feedback, avoiding Retail secret-string errors in the Ace3 adapter. Restricted feedback is ignored without logging its contents or changing target cooldowns; readable localized failures retain the existing retry pause. No SavedVariables or protocol migration.

- (2026-10-15) Resolve ID-only item references to client-generated hyperlinks before table tooltips or Great Vault clicks reach other addons, preventing Outfitter from parsing truncated item data. Uncached references show their name on hover and report an unavailable link on click; exact recorded variants and acquisition evidence remain unchanged. No SavedVariables or protocol migration.

## 0.8.8 - 2026-10-15

- (2026-10-15) Include Veteran rewards in Great Vault recording: Raid Finder/Veteran raid items classify as `LFR`, while Heroic-origin dungeon rewards on Veteran remain `Heroic`; Champion/Normal, Hero/Heroic and Myth/Mythic dungeon mappings are unchanged. Accept manual LFR/Raid Finder aliases and raid difficulty ID 17; preserve LFR across history, reload, replay and sync without changing existing records or Dibs balances. EN/FR help and the acquisition contract are updated. No schema or protocol version change; older clients need the updated normalizer before manually re-recording LFR evidence. Retail validation remains pending.
- (2026-10-15) Classify Great Vault rewards from the exact variant's tooltip: raid items keep their origin difficulty on a compatible track (Heroic with Myth 5/6 stays Heroic), while dungeon items (Mythic+, or Mythic 0 on Champion) follow their upgrade track (Champion = Normal, Hero = Heroic, Myth = Mythic). Automatic claims and link-only manual commands share this detection; the result is not copied into upgrade-track evidence. Missing, unreadable or conflicting data require explicit manual review instead of an `UNKNOWN` record. Explicit manual difficulties retain priority. Existing history and ledger balances are unchanged; no schema or protocol change. EN/FR help and contracts updated; Retail verification remains pending.
- (2026-10-15) Rebalance the Player Great Vault table: compact dates and difficulty columns leave more room for item names, while names and verification text wrap instead of being truncated. Item cells open their link on click and retain item tooltips on hover. Old ID-only entries expose a clearly labeled base-item reference, not a reconstructed acquired variant; saved evidence is unchanged. Full timestamps remain in row help. EN/FR labels and focused UI checks added; Retail visual validation remains pending.
- (2026-10-15) Make `/dibs vault` strict: require a valid supplied or item-tooltip-derived difficulty, so the command no longer creates `UNKNOWN` rows. A missing or invalid difficulty records nothing and shows the usage. Accept Normal, Heroic/Hero, Mythic/Myth and FR Heroique/Mythique aliases. The item may be a shift-clicked link, an item ID, or a typed `[Item Name]` known to the client; unknown names are refused with guidance. Existing records are unchanged. EN/FR strings and player guides updated; Retail validation pending.
- (2026-10-15) Fix the active Player report page, which only listed Pre-Dibs: it is now named **Reports** (FR **Signalements**) and holds only "Report a problem" (problem type, optional related ledger entry, note) and "My review requests" with details, delivery retry, replies, and timeline. Pre-Dibs stay on My Dibs, which gains a "Past Pre-Dibs" table for cancelled or closed reservations, so disabling the requests module no longer hides them. History details gain a "Report a problem with this entry" shortcut that preselects the entry. Reserve scrollbar width on My Dibs Pre-Dib tables so the Action column no longer wraps, and show the empty review list as a full-width message. Reports never change balances; an Officer reviews and applies any correction. The internal tab id and `/dibs requests` command are unchanged. EN/FR strings added; Retail in-game validation remains pending.
- (2026-10-15) Require a qualified `PlayerName-Realm` address at the shared whisper boundary, rejecting incomplete resolved addresses before AceComm. Cover same-realm roster completion and missing-realm rejection with regression tests; no persisted identity or protocol changes.
- (2026-10-15) Harden the shared AceComm whisper boundary against stale roster presence and repeated player-not-found errors. Recheck current roster presence before private sends and pause a recently contacted, unambiguous failed recipient for 60 seconds on localized Blizzard feedback. Keep errors visible, preserve pending work, and leave guild broadcasts unchanged; no schema or protocol migration.
- (2026-10-15) Extend the existing request center with private persisted submission/reply delivery and receipts on SyncV2, verified coordinator-only shared mutations, public replies, responsible officers, follow-up scheduling, online-only snoozable reminders, and safe owner updates. Offline or unsupported recipients remain pending; receipt is not resolution. Shared replicas are read-only and unproven coordinator handoff is blocked.
- (2026-10-15) Add explicit Closed and Archived request stages with reasons while preserving existing serialized statuses and correction links. Additive disputes schema 2 retains complete stored dossiers and rejects request/audit capacity instead of silently deleting history. Existing immutable compensation workflows remain unchanged; archiving never changes balances.
- (2026-10-15) Add EN/FR controls and documentation. Protocol 2.1 gains the additive `requestDelivery` capability and WHISPER-only `REQUEST_MESSAGE` entity; older clients cannot receive tickets. Local outbox/reminders remain character/guild isolated. Real Retail multi-client and UI certification remains pending; this is a development version, not a release.

## 0.8.7-dev - Unreleased

- (2026-10-14) Toggle Player/Officer windows from the minimap shortcut instead of always forcing them open; retain permission-based left-click routing and the personal right-click view.
- (2026-10-14) Preserve full shift-clicked item links in manual Vault commands, including names with spaces and variant bonuses. Resolve ID-only history names without showing a misleading base-item tooltip; offer a labeled, display-only preview when exactly one variant is currently equipped or carried. Saved acquisition evidence remains unchanged.
- (2026-10-14) Wire Retail Great Vault claim observation to the acquisition service: correlate the selected reward with a local loot receipt and completed reward availability state. Ignore previews, other players, unrelated items, expired observations, context changes, and Developer Mode; retain manual fallback when evidence is unavailable. Real-client validation remains pending.
- Prevent targeted sync whispers from being queued to offline guild members, and read the correct roster online-status field; this avoids repeated Blizzard "No player named … is currently playing" errors.
- (2026-10-14) Add an Officer data-health review section with guild-scoped anomaly findings, read-only previews, routing to the existing audited Vault review, and a bounded aggregate health report. Scans do not mutate or synchronize source data; live Retail validation remains pending.
- (2026-10-14) Integrate a separate Officer-only anonymous audit export with fixed-value filtering for event labels, bounded events, aggregate transaction types, and a non-importable prefix. The copyable report omits player and actor identities, reasons, season identifiers, and executable transactions.
- (2026-10-14) Add Officer statistics by player and inclusive date range for ledger activity, awards, Dibs granted/used, and corrections. The view is read-only and descriptive; it does not score or rank loot fairness.
- (2026-10-14) Add a per-character minimap icon visibility preference in the Player UI and `/dibs minimap show|hide` commands; the icon remains visible by default.
- (2026-10-14) Add consistent search, inclusive date filters, sorting, and pagination to existing Player and Officer Dibs, Pre-Dib, Great Vault, and RCLootCouncil history views. Searches remain read-only, preserve each view's scope and authorization, and match only metadata present in the record.
- (2026-10-14) Group `/dibs help` output by usage and localize it in English and French to improve command discovery; command execution and permissions remain unchanged.
- (2026-10-14) Add a dedicated Player Great Vault history page with newest-first pagination, item, date, difficulty, verification status, and player-safe source/reset/sync tooltips. Show all recorded seasons in the current guild scope, with explicit empty and unavailable states and manual-recording guidance. No migration, accounting, eligibility, or synchronization changes.

## 0.8.5 - Guided setup, multi-ledger, and rank controls - 2026-10-13

- Replace the fourteen-page Guided Setup navigation with Choose, Configure, and Verify. Add Progression, Standard Loot, and Custom profiles with change previews, preserved-data explanations, deferred approvals, idempotent application, and explicit partial-failure details.
- Add plain-language blocker causes, impacts, and direct correction routes while keeping warnings and optional raid context distinct.
- Add multi-ledger accounting with independent transactions and balances, officer proposals, GM-only approval and deletion of eligible archived ledgers, and catalog replication. Keep guild-primary as the default and preserve historical compatibility.
- Add isolated Independent Raid sessions with local point tracking, no guild/officer/raid synchronization, RCLootCouncil DIB response integration, and optional post-raid award reconciliation.
- Let verified officers initialize setup proposals, configure seasons, apply Dibs loot-policy presets, and edit local Loot Rules drafts. Adoption and publication of guild-wide Loot Rules remain GM-only.
- Add a per-rank Dibs enable/disable setting. Disabled ranks receive no starting allocation and are excluded from allocation warnings; existing ledger allocations remain unchanged.
- Preserve authority checks, guild and character data isolation, existing ledgers, transactions, history, and advanced configuration pages. Keep Serialized baseline identifiers compatible while renaming the module to `Dibs.HistoricalBaseline`.
- Update English and French officer guidance and release documentation.
- (2026-10-13) Continue migrating legacy Pre-Dib requests appended by later snapshots without rescanning unchanged requests on every read; existing request history and ledger ownership remain unchanged.
- (2026-10-13) Route unscoped legacy snapshot requests to `guild-primary` even while an alternate ledger is active; explicitly scoped requests remain isolated to their approved ledger.
- (2026-10-13) Reject malformed explicit snapshot ledger scopes instead of treating false values as legacy omissions; no request is silently reassigned.
- (2026-10-13) Bump the addon version for the behavior and synchronization fixes included in this release candidate; guild data and protocol compatibility remain unchanged.

## 0.8.3 - Guild whisper addressing and Pre-Dib loot rows - 2026-10-08

- Resolve V2 addon whisper recipients against the guild roster and send full
  `Name-Realm` addresses, including automatic Vault retries. Normalize realm
  spaces and repeated realm suffixes at the transport boundary, and reject
  unknown or ambiguous targets before queuing a message. Persisted identities,
  synchronization permissions, and guild-channel traffic remain unchanged.
- Preserve specific send failure reasons for private detail transfers instead
  of masking recipient identity errors as synchronization unavailability.
- Show confirmed Pre-Dibs in RCLootCouncil loot rows and invalidate cached
  projections when request state changes.

## 0.8.2 - RCLootCouncil button and token template fixes - 2026-10-01

- Use RCLootCouncil's native DIB response button, avoiding a duplicate Dibs button while applying Dibs eligibility.
- Route Tier Set tokens to their own `ARMOR_TOKEN` response group so their button template can differ from Curio tokens.
- Reduce repeated Pre-Dib request scans and cache roster lookups used by vote projections.
- Stabilize RCLootCouncil UI projections, configuration refresh, and related runtime diagnostics.

## 0.8.1 - WoW 12.1.0 and 12.1.5 compatibility - 2026-09-29

- Advertise both WoW interface versions `120100` and `120105` so the addon is
  recognized by both clients. No gameplay, SavedVariables, or protocol behavior
  changes.

## 0.8.0 - Guild Loot Rules and rank allocation reconciliation - 2026-09-26

- Add explicit GM adoption and publication of guild Loot Rules through the
  revisioned season catalog; Officers consume the published rules read-only.
- Preserve existing local Loot Rules as draft/fallback values and prevent
  catalog receipt from overwriting those maps. After adoption, guild rules are
  effective and synchronization lag does not fall back to local choices.
- Require the 0.8.x addon family for the versioned catalog payload; 0.7.x peers
  are rejected by the existing update-required compatibility gate.

- Add current-roster Automatic Dibs reconciliation with explicit, reasoned
  positive top-ups through the canonical coordinator ledger.
- Preserve granted allocations on demotion; negative differences never create
  clawbacks, negative adjustments, or debt.
- Revalidate proposal snapshots at the coordinator, hash immutable audit basis,
  and require the 0.8.x peer family for compatible synchronization.
- Separate rank-rule publication from member allocation reconciliation in
  Guided Setup and retain the legacy Assignments surface through the protected
  reconciliation service.

## 0.6.5 - B12 release hardening and guild synchronization - 2026-09-22

- Stabilize Player and Officer route ownership, shared context-menu cleanup,
  responsive window behavior, and safe empty or unavailable UI states.
- Improve request and historical DIB transfer projections while preserving the
  existing ledger, permission, combat-safety, synchronization, and RCLootCouncil
  ownership semantics.
- Document supported Player and Officer workflows, release evidence links,
  conditional two-client applicability, and the real-client Retail gate.
- Validate focused B12 and full Fengari suites; retain Retail validation and the
  developer-only `SANDBOX_STORE_TOO_LARGE` boundary as explicit limitations.
- Add coordinator-owned award proposal relay, season catalog synchronization,
  Pre-Dibs announcement policy synchronization, and addon-version diagnostics.
- Separate personal language, diagnostics, Developer Mode, and Adventure Guide
  state into the per-character local SavedVariables root with migration support.

## 0.6.3-dev - Great Vault acquisition tracking - 2026-09-21

- Add evidence-only Great Vault acquisition tracking with automatic claim
  capability checks and the `/dibs vault` manual fallback.
- Add guild-scoped `VAULT_DIGEST`, `VAULT_FETCH`, `VAULT_DETAIL`, and
  `VAULT_ACK` synchronization with bounded recovery, privacy filtering, and
  immutable conflict review.
- Preserve and classify legacy Vault records during schema 7 migration, with
  stable import deduplication and Officer migration review.
- Keep Vault records outside the Dibs ledger; update player and Officer status,
  reset, sync, diagnostic, and eligibility explanations.

## 0.6.2 - 2026-09-17

- Synchronize the addon version across the TOC, runtime metadata, README,
  player/officer guides, and testing documentation.
- Document the release versioning policy in constitution `2.6.0`, including
  version-specific changelog entries for fixes and new features.

## 0.6.1 - 2026-09-17

- Correct LuaLS/LuaCATS annotations and dynamic return contracts across core,
  synchronization, readiness, import/export, eligibility, and UI modules.
- Preserve runtime behavior while removing unsupported diagnostic directives and
  keeping the full automated suite green.
- Add French and English Player and GM/Officer guides, README links, and the
  constitution requirement to maintain guide and screenshot references.

## 0.6.0 - 2026-09-15

- Publish the first stable release for seasonal Dibs balances, rank
  allocations, append-only accounting, Pre-Dibs, and the Player and Officer/GM
  control centers.
- Include audited Requests workflow corrections, RCLootCouncil integration and
  balance/max projection, loot eligibility, Adventure Guide item selection, and
  historical reconciliation.
- Add GM-controlled optional modules with preserved data, hidden disabled
  navigation entries, fail-closed direct access, and safe re-enable behavior.
- Document governance and synchronization safety, including append-only
  corrections and the remaining operational Retail validation checks.

## Unreleased B12 design gate - 2026-09-14

- Document the intentionally simple Midnight layout, contextual secondary-action
  model, shared context-menu requirements, authorization visibility, and confirmation
  gates for dangerous actions in `docs/developer/b12-ui-design-rules.md`.

## Unreleased B10 release gate - 2026-09-13

- Align release and operator documentation with the implemented V2 cutover,
  coordinator fencing, exact-sequence synchronization, proposal-only recovery,
  and optional fail-closed RCLootCouncil adapter behavior.
- Add the B10 Retail/two-client validation checklist and evidence record.
- Keep the development tree explicitly gated; no Retail RCLootCouncil profile
  or production behavior is promoted by this documentation pass.

## 0.5.10-dev - 2026-09-11

- Keep full date and time precision in Officer, Player, Data and Logs history displays.
- Move historical DIB transfer evidence and confirmation into a separate resizable window so the RC History table stays usable.
- Stabilize shared Officer option pages inside a dedicated stacked content root so navigation changes keep their controls visible.

## 0.5.9-dev - 2026-09-11

- Replace the RC History action menu with a clear **Transfer** button and
  remove the generic right-click sort menu from that workflow.
- Add a selectable history rule that infers a reviewable final state from a
  stable RC history id/date while keeping the annotation and confirmation gate.
- Preserve and display vote count, difficulty variants, instance/encounter,
  award reason and related winners so Normal and Heroic records stay separate.

## 0.5.8-dev - 2026-09-10

- Filter RC History previews to exact configured DIB response aliases and show
  how many unrelated history rows were hidden.
- Replace guided/manual confirmation controls with one annotation field and a
  single **Confirm as DIB** action.
- Render missing or zero award dates as **Unknown date** instead of `0`.

## 0.5.7-dev - 2026-09-10

- Keep native MSA dropdown and lib-st table hosts at their explicit size during
  AceGUI reflow, preventing intermittent overlaps, narrow tables and large
  empty gaps across Data, Player and Officer pages.
- Restore pooled table width handlers and pause child release during refresh so
  resizing and tab changes do not reflow released widgets.
- Keep the short Officer Overview actions with its content and avoid a second
  refresh when a hidden Player or Officer window is shown.

## 0.5.6-dev - 2026-09-10

- Apply the same safe table sizing and vertical section layout to Player,
  Officer, History and Logs windows.
- Recalculate long inner scroll pages when a Dibs window is resized so their
  content follows the main window instead of keeping a stale fixed height.

## 0.5.5-dev - 2026-09-10

- Reserve the sortable table header and body height in the AceGUI layout so
  controls after Backups and Profiles no longer overlap the table.
- Group Data controls, tables and previews into titled vertical panels with a
  readable table background and predictable spacing.
- Keep profile creation covered by the visible Data control center action.

## 0.5.4-dev - 2026-09-10

- Resize the Data workspace to a compact 760x560 window and force AceGUI
  containers to recalculate their full width before rendering each page, so
  backup and profile tables use the available space instead of a narrow
  default column.

## 0.5.3-dev - 2026-09-10

- Rework the Data workspace layout with a bounded scrollable page so headings,
  controls and tables stay separated and readable at supported window sizes.
- Keep tab changes from carrying an old error message into another workspace,
  and allow larger local safety snapshots while keeping portable exports bounded.

## 0.5.2-dev - 2026-09-10

- Keep the Data control center content panel visible on first open and after
  switching tabs or resizing the modeless window.

## 0.5.1-dev - 2026-09-10

- Repair the modeless Data control center so Backups, Profiles and Import /
  Export render into a persistent content panel instead of clearing navigation.
- Show real table headers, dated preview details, operation errors and explicit
  sensitive-export confirmation; add visible profile copy, rename, reset and
  delete actions with scope checks.
- Keep local backup/profile data usable for players while filtering guild-scoped
  records to verified GM/Officer access.

## 0.5.0-dev - 2026-09-10

- Add Character Eligibility for Curio (`TOKEN`) and class-based Tier Set
  (`TOKEN_SET`) progression with independent seasonal policies, difficulty
  scopes, explainable decisions and Catalyst exclusion.
- Record finalized or Officer-confirmed protected-loot acquisitions with stable
  award/evidence idempotency, linked main/alt progress and privacy-aware reads.
- Add pending main/alt declarations, Officer approval, 14-day main-change
  probation and bounded, reasoned exceptions with audit records.
- Gate RCLootCouncil candidate status and finalized awards through the protected
  loot policy while preserving standalone operation and immutable ledger rules.
- Add the modeless Officer **Loot Eligibility** page and Player protected-loot
  summary with guild-roster alt/main-change requests, plus automated coverage
  for policy, rounds, privacy, authority, replay, probation and exceptions.

## 0.4.0-dev - 2026-09-10

- Add versioned, checksummed backup snapshots with bounded retention and
  preview-first restore plus automatic pre-operation safety points.
- Add local and guild configuration profiles with lifecycle controls and clear
  separation between presentation settings, policy and the append-only ledger.
- Add portable local, guild and full-data import/export packages. Validation
  rejects malformed, tampered, future-schema or executable-looking content;
  full-data imports append only new validated transactions and deduplicate
  existing award/evidence references.
- Add the modeless **Data** control center for Backups, Profiles and Import /
  Export, keeping Blizzard Settings focused on configuration.
- Rework long request, history and log lists around ScrollingTable when lib-st is
  available, with date columns, responsive widths, click sorting and MSA context
  menus; retain the AceGUI fallback for reduced clients.

## 0.3.14-dev - 2026-09-10

- Keep WoW/RCLootCouncil Options focused on configuration, short launch actions,
  and status. Player and Officer searches, reports, history, reconciliation,
  and statistics stay in separate modeless control-center windows.
- Add an explicit **Open in Adventure Guide** action for selected
  RCLootCouncil history rows. Catalogued raid and encounter IDs are retained;
  older rows use a bounded Adventure Guide lookup only when requested.
- Preserve rich item links and open Dibs windows at the DIALOG strata so the
  Settings panel can remain available beside them.

## 0.3.13-dev - 2026-09-09

- Use the embedded MSA-DropDownMenu library for lightweight Officer choices.
- Normalize compact RCLootCouncil item tokens into rich links and resolve only
  visible rows, with a bounded history index cache for repeated searches.
- Paginate reconciliation previews so long histories do not freeze the UI.

## 0.3.12-dev - 2026-09-09

- Fix RCLootCouncil history reconciliation attributing traded awards to the
  original loot owner instead of the awarded player.
- Preserve the original owner as separate Officer evidence.

## 0.3.11-dev - 2026-09-09

- Implement GM/Officer-controlled RCLootCouncil history reconciliation with a
  bounded, read-only preview and exact configurable response aliases.
- Classify finalized, duplicate, ambiguous, rejected and unsupported rows;
  preserve original response text, response identity, winner, item, status and
  award time as immutable evidence.
- Add guided and manually acknowledged confirmation through a protected
  append-only `rclootcouncil_history` debit, with stable award/evidence
  idempotency across reloads and repeated confirmations.
- Add the Officer **RC History** page and shared options entry. The source
  labels `RCMLAwardSuccess` and `FinalizeAward` remain informational evidence,
  never executable controls. Player history shows only a safe source/reason
  summary.

## 0.3.10-dev - 2026-09-09

- Add guild-roster player choices to Officer target corrections, with a local
  search field and a dropdown that never invents character names.
- Add a bounded, session-cached Adventure Guide raid-loot catalogue for target
  corrections. Search supports item name, ID, raid, boss, Dibs category, and
  equipment metadata; the correction form accepts only catalogue selections.
- Keep the correction UI explicit when the Adventure Guide API or loot data is
  unavailable instead of accepting arbitrary item text.

## 0.3.9-dev - 2026-09-09

- Replace simulated text columns with real aligned AceGUI table cells and
  responsive widths so request lists, timelines, and detail views remain easy
  to scan at different window sizes.
- Keep form sections and resolution details inside bounded scrollable panels.

## 0.3.8-dev - 2026-09-09

- Improve the Player and Officer review pages with bounded scrolling, titled
  sections, compact queue rows, and grouped actions so details remain usable
  on smaller screens.
- Add a protected `Correct item or player` resolution for wrong-target reports.
  The original evidence stays preserved, corrected metadata is recorded in the
  audit timeline, and a linked player balance is transferred with two audited
  ledger adjustments.

## 0.3.7-dev - 2026-09-09

- Added the Officer Audit and Dispute Center: players can submit bounded,
  non-authoritative reports from their own Dibs context, while GM/Officer
  reviewers get a private queue, evidence view, safe resolutions, and an
  append-only audit timeline. Balance corrections use linked protected ledger
  transactions and remain idempotent across reloads or repeated actions.

## 0.3.6-dev - 2026-09-09

- Added the Raid Readiness and Dry-Run Center on `dev`: bounded readiness
  probes, safe and Officer reports, authorized slash commands, and a local
  simulation path that never invokes live loot controls or consumes Dibs.
- Added shared pure award validation and a final readiness safety gate for live
  RCLootCouncil award accounting.
- Readiness reports now open in a selectable window and show the Dibs addon and
  observed RCLootCouncil versions; chat is reserved for short fallback messages.

## 0.3.5 - 2026-09-09

- Reserve `CATALYST` items for the player's personal progression: Catalyst is
  always blocked from Dibs buttons, Pre-Dibs, policy settings, and ledger use.
  Class-based Tier Set tokens are classified as `TOKEN_SET`, while Curios use
  `TOKEN`. The broader RCLootCouncil `Catalyst Items` button set is resolved
  from item metadata so it cannot hide Curios or Tier Set tokens. This source
  and policy change is included in the `0.3.5` build.
- Add an in-game RCLootCouncil button-set mapping guide and two safe semantic
  templates (`Curio + Tier Set` and `Standard loot`). Slot-specific RCLootCouncil
  groups remain compatibility projections and are never treated as new Dibs
  item families.
- Add the Installation assistant to the RCLootCouncil options. It applies the
  recommended semantic preset and refreshes the locked Dibs response in the
  default and already-enabled RCLootCouncil button sets without changing the
  guild's existing response configuration.
- Resolve ordinary armor, weapons and other unclassified equipment through the
  configurable `OTHER` Dibs family. Keep Cosmetic Items blocked even when the
  catch-all family is enabled, recognize readable RCLootCouncil slot labels such
  as `Chest` and `Weapon` as compatibility sets, and resolve an Armor Token
  before the broad Retail Miscellaneous fallback.
- Add the draft specification for GM/Officer-controlled RCLootCouncil history
  reconciliation, configurable response aliases, manual historical Dibs
  confirmation, and auditable evidence records. This is documentation only;
  no addon behavior or SavedVariables format changes are included yet.
- Clarify that `RCMLAwardSuccess` is the RCLootCouncil source event while
  `FinalizeAward` is Dibs's protected accounting action, not an executable
  history control.
- Add the draft specification for local backups, preview-first export/import,
  safe configuration profiles, version-aware migration, and privacy-aware
  recovery. This is documentation only; no addon behavior or SavedVariables
  format changes are included yet.
- Add the draft specification for a Raid Readiness and Dry-Run Center with
  pre-raid capability checks, fail-closed live-award gating, safe local
  simulations, and privacy-aware reports. This is documentation only; no addon
  behavior or SavedVariables format changes are included yet.
- Add the draft specification for a simple Officer Audit and Dispute Center:
  one-button player reports, prefilled evidence, a small Officer resolution
  queue, and append-only corrections. This is documentation only; no addon
  behavior or SavedVariables format changes are included yet.

## 0.3.4 - 2026-09-07

- Add the RCLootCouncil Dibs logo to the addon metadata and AceGUI windows.
- Package a WoW-compatible 128px texture while retaining the original PNG in
  `docs/assets` for CurseForge and project documentation.
- Add a GitHub Actions workflow that packages `dev` and `main` pushes as
  verified ZIP artifacts with a SHA-256 checksum.
- Update the packaging actions to Node.js 24-compatible releases and remove
  the GitHub Actions Node.js 20 deprecation warning.
- Publish versioned tags as GitHub Releases with the addon ZIP and checksum so
  users can download tagged builds from the repository's Releases page.

## 0.3.3-dev - 2026-09-07

- Make the DIB projection idempotent with AceDB wildcard defaults. This stops repeated AceConfig refreshes that reset the RCLootCouncil Settings scroll position.

## 0.3.2-dev - 2026-09-07

- Stop reordering the legacy Interface Options category list when Retail's `Settings` API is active. Native RCLootCouncil Master Looter subcategories retain their ownership and tab navigation.
- Keep the Player and Officer AceGUI windows hidden during initialization so their dialog frame cannot intercept clicks in RCLootCouncil Settings.

## 0.3.1-dev - 2026-09-07

- Keep `/dibs`, `/dib`, and `/dids` in Blizzard's cached slash-command hash
  even when the chat utility is not ready when the addon first loads.
- Remove the AceGUI shell's historical widget tracking array; released page
  widgets are now owned only by their AceGUI container during refreshes.
- Reuse an injected loot-frame Dibs button when RCLootCouncil rebuilds an
  entry's button list, preventing repeated frame creation during updates.

## 0.3.0-dev - 2026-09-07

- Show a candidate's rank allocation in the voting Dibs column before that
  candidate has a ledger transaction, while preserving real ledger balances.
- Added regression coverage for a guild member with no ledger history.

## 0.2.9-dev - 2026-09-07

- Refresh Blizzard's Retail slash-command hash after registering `/dibs`,
  `/dib`, and `/dids`, including load-on-demand paths where the cache already
  exists.
- Added a regression check that confirms the chat registry import runs.

## 0.2.8-dev - 2026-09-07

- Fixed the voting-frame Dibs and Convert cell callbacks to use the complete
  `lib-st` row/cell argument contract; Dibs values now render in the table.
- Changed AceGUI shell widget tracking to weak references so tab refreshes do
  not retain every released page widget and grow memory over time.
- Made slash registration tolerate early/load-on-demand initialization and kept
  user-facing `/dibs` status/help output visible when diagnostic level is zero.
- Added regression coverage for the real scrolling-table callback signature and
  slash output with diagnostics disabled.

## 0.2.7-dev - 2026-09-07

- Fixed the voting-frame Dibs column to resolve plain names, realm-qualified names, hyperlinks, and GUID-backed candidate rows before reading the ledger balance.
- Made the forced DIB options lock idempotent and shared, preventing a new Lua closure from being allocated on every watcher pass.
- Limited AceConfig registry refreshes to actual projection changes so RCLootCouncil Master Looter tabs remain usable and the options table does not rebuild continuously.
- Bounded malformed RCLootCouncil button counts before iterating saved response arrays.
- Bounded the late-load watcher to a finite retry window; lifecycle hooks continue to handle later profile changes.
- Added a read-only Dibs-column diagnostic and regression coverage for normalized candidate identity rendering.

## 0.2.6-dev - 2026-09-07

- Expand RCLootCouncil profile discovery for AceDB, direct-profile and packaged
  addon variants, including the uppercase `GetDB` compatibility method.
- Reapply the DIB projection after RCLootCouncil initialization and expose a
  safe projection status in `/dibs debug report`.
- Refresh the AceConfig registry after the profile mutation so an options panel
  that was already built renders the new indexed button.
- Add `/dibs debug rc` to request an immediate projection refresh without
  changing Dibs balances, history or RCLootCouncil loot data.
- Add regression coverage for the direct `db.profile` surface.

## 0.2.5-dev - 2026-09-07

- Fix the RCLootCouncil Master Looter projection so the indexed DIB button is
  inserted in the live profile and all existing responses remain available.
- Preserve inactive default response slots while increasing `numButtons` only
  for the active configuration, and initialize enabled additional-button sets.
- Send the table-shaped `ConfigTableChanged` payload expected by RCLootCouncil
  and reapply the projection after profile, options, and late-load lifecycle changes.
- Add an integration regression test covering the screenshot's two-button setup.

## 0.2.4-dev - 2026-09-06

- Replace the AceGUI Officer and Player tab bars with Blizzard/RCLootCouncil-style
  vertical navigation trees and right-side content panels.
- Preserve the existing page callbacks, permission checks, refresh behavior, and
  Standalone/RCLootCouncil operation while adding stable Officer and Player titles.
- Fix the TreeGroup content layout so selected pages render their controls instead
  of appearing empty in Retail.
- Make the Officer tree mirror the RCLootCouncil menu: Overview, Seasons, Rank
  Rules, Settings, Pre-Dibs, Announcements, Developer, RCLootCouncil and Debug.
- Render Officer controls from the shared AceConfig groups so settings, rank
  rules, announcements, integration policy and diagnostics use the same options
  and protected callbacks in both surfaces.
- Improve form sizing with shared headings, wider controls, full-width loot
  type labels and scrollable option pages.

## 0.2.3-dev - 2026-09-06

- Add the WoW Lua Language Server project configuration so vendored libraries
  and test fixtures do not inflate addon diagnostics.
- Declare the complete shared Dibs module namespace in `Core.lua`, leaving the
  analyzer with no addon-source diagnostics while preserving module load order.
- Fix the remaining source-level type, scope, and API-contract diagnostics.

## 0.2.2-dev - 2026-09-06

- Declare the `ProtectedActions` and `PreDibs` namespaces before Core's early
  guards and commands access them.
- Replace deprecated global item APIs with the current `C_Item` APIs, while
  preserving asynchronous item loading and test coverage.
- Remove the deprecated `InterfaceOptions_AddCategory` fallback for the Retail
  Settings registration path.
- Keep the legacy Encounter Journal loot-scroll probe dynamic so it remains an
  optional compatibility path without claiming an unsupported frame field.

## 0.2.1-dev - 2026-09-06

- Initialize the shared `Dibs.Permissions` namespace in `Core.lua` so static
  analyzers recognize the field before the permissions module is loaded.
- Preserve the existing permissions table during reloads; runtime authority and
  standalone/RCLootCouncil permission rules are unchanged.

## 0.2.0-dev - 2026-09-06

- Harden the optional RCLootCouncil integration with capability detection and explicit
  degraded/unsupported states.
- Require a verified local Master Looter, an explicit finalized `DIB` response, and a
  stable award identity before automatic Dib accounting.
- Reject ambiguous or non-DIB awards and keep duplicate delivery idempotent across reloads
  when RCLootCouncil provides a stable session or history identity.
- Normalize explicit DIB responses from text, response tables, and numeric RC response IDs;
  reject empty or conflicting response values and test-mode awards with reason codes.
- Recheck late-loaded RC modules through idempotent hook markers, keep `PLAYER_LOGIN`
  initialization independent of the optional addon, and reject forged callback provenance.
- Expose capability diagnostics in player/officer options and debug reports without live
  candidate, vote, response, or session payloads.
- Preserve unrelated RCLootCouncil history and keep Standalone Dibs administration
  independent of integration availability.
- Add compatibility, authority, award-provenance, privacy, and Retail validation coverage.
