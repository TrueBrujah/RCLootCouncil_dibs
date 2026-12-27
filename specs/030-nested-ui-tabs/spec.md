# Feature Specification: Categorized UI Sub-Tabs

**Feature Branch**: `[030-nested-ui-tabs]`

**Created**: 2026-12-01

**Status**: Draft

**Input**: User description: "Je trouve qu'on utilise pas assez les tab ... ça fait qu'on a des longues pages avec trop d'informations quand on pourrait mieux les catégoriser. Tu peux faire les trois écrans proposés et en ajouter d'autres évidents."

## Clarifications

### Session 2026-12-06

- Q: Which UI surface should be prioritized for menu improvement? → A: The main navigation.
- Q: Which Officer navigation categories should the audit focus on? → A: Seasons and Guild Rules, where category placement appears incorrect.
- Q: How should seasonal routes be classified in the Officer menu? → A: Put the seasonal workspace and Season calendar under Guild Rules; keep Guided Setup, Guild Setup Checks, and Guild Ledgers under Guild Setup; localize section headings while preserving routes, permissions, and fallbacks.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Navigate the player raid roster by task (Priority: P1)

As a player, I want the raid roster page divided into clear categories so I can manage my enrollment, characters, or browse the guild roster without scanning one long page.

**Why this priority**: The page currently combines personal setup, character identity, and a public roster. Separating these tasks gives an immediate, low-risk example of the requested navigation.

**Independent Test**: Open the player raid roster and verify that each category shows its own relevant controls and content, while changing categories does not lose unfinished form values.

**Acceptance Scenarios**:

1. **Given** a season with registration open, **When** a player opens the raid roster, **Then** they can select between enrollment, their characters, and the guild roster without leaving the existing main navigation route.
2. **Given** an enrollment form with unsaved values, **When** the player changes categories and returns, **Then** the entered values remain available and no enrollment is submitted by changing categories.
3. **Given** the guild roster category, **When** the roster is empty, unavailable, or catching up, **Then** its existing explicit status and empty/error information remains visible.

---

### User Story 2 - Navigate Officer seasonal management by task (Priority: P1)

As a GM or Officer, I want seasonal management separated into categories so lifecycle operations, configuration, roster review, and history are easier to find.

**Why this priority**: This is the most information-dense management page and currently combines several distinct workflows.

**Independent Test**: Open the Officer Seasonal Roster, move among its categories, and verify that the selected season and pending form values remain stable while only the chosen category's content is displayed.

**Acceptance Scenarios**:

1. **Given** an Officer with access to seasonal management, **When** they open a season, **Then** lifecycle/status context remains apparent and the page offers distinct categories for season operations, configuration, roster review, identity review, and revision history.
2. **Given** a draft configuration or roster correction in progress, **When** the Officer changes category and returns, **Then** the local unsaved values remain and no service write occurs from tab navigation.
3. **Given** an Officer without the required authority or a disabled seasonal module, **When** they open the route or a category, **Then** existing authorization and disabled-state behavior remains unchanged.
4. **Given** an activation, reconciliation, publication, completion, or archive action, **When** the Officer opens its category, **Then** its existing explicit preview, reason, confirmation, and readiness guards remain intact.

---

### User Story 3 - Browse My Dibs by information type (Priority: P1)

As a player, I want my Dibs summary, Pre-Dibs, and character relationships organized into categories so I can find information without scrolling through unrelated sections.

**Why this priority**: My Dibs currently renders multiple tables and character-management content in one continuous page.

**Independent Test**: Open My Dibs, visit each category, and verify that summary data remains clear and each table or character task is available in its designated category.

**Acceptance Scenarios**:

1. **Given** a player with active, fulfilled, or past Pre-Dibs, **When** they open My Dibs, **Then** the balance and season context are visible and the Pre-Dibs groups are accessible from a clearly named category.
2. **Given** a player with an unfinished character declaration, **When** they switch away and return to its character workspace, **Then** the entered values and existing review status are preserved; a shared roster season uses its My Characters page, while a native-only season retains its Characters category.
3. **Given** a player awaiting a response on a request or with probation information, **When** they navigate My Dibs categories, **Then** the existing relevant status and route to its action remain available.

---

### User Story 4 - Separate Officer eligibility workspaces (Priority: P2)

As a GM or Officer, I want loot policy, Main/Alt reviews, and balance reconciliation separated so each administrative task is easier to locate.

**Why this priority**: The eligibility page contains multiple distinct policy and identity workflows, including guarded balance corrections.

**Independent Test**: Visit each eligibility category with a test guild fixture and confirm that it renders only the matching workflow while retaining its current permission checks and confirmation requirements.

**Acceptance Scenarios**:

1. **Given** the Officer eligibility page, **When** the Officer selects a task, **Then** recommended/custom loot policy, character-link review, and balance reconciliation are presented as distinct workspaces; same-season identity review is reached through its seasonal link instead of a duplicate form.
2. **Given** a pending policy edit or review reason, **When** the Officer changes categories and returns, **Then** the value is preserved and no edit is submitted by navigation.
3. **Given** a balance correction, **When** the Officer opens its category, **Then** the existing preview, confirmation, reason, and append-only correction behavior is unchanged.

---

### User Story 5 - Separate announcement configuration categories (Priority: P2)

As a GM or Officer, I want message templates, delivery channels, and previews separated so I can update one announcement concern without navigating a long form.

**Why this priority**: These are independent settings tasks currently stacked on one scrollable page.

**Independent Test**: Open Announcements, change categories, and verify that template drafts, channel choices, preview behavior, and test-send actions remain available in their appropriate category.

**Acceptance Scenarios**:

1. **Given** the Announcements page, **When** the Officer selects a category, **Then** templates, channel delivery settings, and preview are clearly separated.
2. **Given** an edited template or channel selection, **When** the Officer changes categories and returns, **Then** their existing draft or saved setting is shown without a duplicate send or write caused by navigation.
3. **Given** a test-send or reset action, **When** the Officer uses its category, **Then** the existing explicit action and error reporting remain unchanged.

### User Story 6 - Find seasonal Officer work in the appropriate navigation category (Priority: P2)

As a GM or Officer, I want seasonal management and the season calendar grouped with Guild Rules, so their location remains consistent with the legacy Seasons and Rank Rules tools.

**Why this priority**: The configured season workspace is currently labeled "Seasons" under Guild Setup, while its legacy routes are under Guild Rules; this makes the same work appear in different categories depending on workspace state.

**Independent Test**: Open the Officer navigation with an available season workspace, then with empty or disabled seasonal data; verify the seasonal entries remain classified consistently, section labels are localized, and old routes and permission gates remain unchanged.

**Acceptance Scenarios**:

1. **Given** an accessible, enabled seasonal workspace, **When** the Officer opens navigation, **Then** the single Seasons entry and Season calendar appear under Guild Rules, while Guided Setup, Guild Setup Checks, and Guild Ledgers remain under Guild Setup.
2. **Given** the seasonal workspace is empty, disabled, or inaccessible, **When** the Officer opens navigation, **Then** existing legacy routes and fallbacks remain available under Guild Rules without duplicate entries or changed access.
3. **Given** the client language is English or French, **When** the Officer opens navigation, **Then** every section heading uses its localized label, with the existing English fallback.
4. **Given** the Officer changes the selected route or the seasonal workspace state, **When** navigation refreshes, **Then** route identifiers, authorization, and historical return paths remain unchanged.

### Edge Cases

- The selected category's content is empty, unavailable, disabled, or blocked by permissions.
- The selected season changes while the user is in a sub-category.
- The page refreshes after an action or a remote revision while a non-default category is selected.
- A narrow supported window cannot display every category label at once.
- A user changes categories while a form contains incomplete or invalid input.
- An action's status or confirmation is needed while the user is viewing a different category.
- The seasonal workspace changes between configured, empty, disabled, and inaccessible states; seasonal navigation stays in Guild Rules while legacy fallback visibility remains intact.

## Requirements *(mandatory)*

### Approved duplicate-removal refinement — 2026-12-04

- When a configured seasonal workspace is available, Officer navigation exposes
  one season entry rather than Seasonal Roster plus Seasons plus Rank Rules.
  Existing routes and historical accounting tools remain accessible from the
  workspace's Revision History, with an explicit return path. Disabled, empty
  and inaccessible seasonal workspaces retain their existing legacy navigation.
- For the same season, Player character declarations and Officer identity review
  have one editable seasonal surface. My Dibs and Loot Eligibility provide
  contextual links rather than a second form. A native accounting season without
  a corresponding roster season retains its explicit legacy form; it must not
  silently open or edit a different raid season.
- Repeated disclosure headings and descriptions are removed, while existing
  reason, preview, publication, confirmation and accounting controls remain.
- Loot Rules, Loot Eligibility, Pre-Dibs settings and Announcements remain
  guild-scoped tools, not duplicated or silently copied into season policy.
- The refinement changes presentation only: no data deletion, schema, permission,
  promotion, active-season, publication or ledger semantics change.

### Functional Requirements

- **FR-001**: The existing left-side Player and Officer navigation MUST remain the primary navigation between addon pages.
- **FR-002**: The Player raid roster MUST offer distinct categories for enrollment, the player's character identity, and the public guild roster.
- **FR-003**: Officer Seasonal Roster MUST offer distinct categories for lifecycle operations, season configuration, enrollment review, identity review, and revision history.
- **FR-004**: My Dibs MUST separate the balance/season summary and Pre-Dibs information into named categories. Character identity management MUST use a contextual same-season link when the roster workspace is available, otherwise a Characters category for the native accounting season.
- **FR-005**: Officer Loot Eligibility MUST separate loot policy and balance reconciliation into named categories. Main/Alt review MUST use a contextual same-season link when the roster workspace is available, otherwise its existing native-season review category.
- **FR-006**: Officer Announcements MUST separate message templates, delivery channels, and preview into named categories.
- **FR-007**: A category change MUST display only the content relevant to the selected category, rather than appending all category contents into one long page.
- **FR-008**: Category navigation MUST NOT create, publish, activate, withdraw, reconcile, correct, send, or otherwise mutate domain data.
- **FR-009**: Existing access restrictions, feature gates, validations, confirmations, status messages, and outcomes MUST remain unchanged.
- **FR-010**: Changing categories and refreshing a page MUST preserve applicable unsaved local form values and selected-season context for the lifetime of the open page.
- **FR-011**: Essential page context, including selected season and current lifecycle or account status where applicable, MUST remain understandable while users move among categories.
- **FR-012**: Category labels, help text, empty states, unavailable states, and navigation controls MUST be localized in English and French with the existing English fallback.
- **FR-013**: Existing ordered Guided Setup and season-creation/editing workflows MUST remain ordered workflows and MUST NOT be converted into parallel category navigation.
- **FR-014**: An audit of the existing Player and Officer pages MUST identify additional candidates, but pages outside FR-002 through FR-006 MUST NOT be changed without a specific, justified finding within this feature.
- **FR-015**: The Officer seasonal workspace route and Season calendar MUST appear under Guild Rules in every state where they are visible. Guided Setup, Guild Setup Checks, and Guild Ledgers MUST remain under Guild Setup. Officer navigation section headings MUST be localized in English and French with the existing English fallback. Grouping and labels MUST NOT change route identifiers, permissions, availability, or historical fallback behavior.

### Key Entities

- **Page category**: A named view of one task or related set of information within an existing Player or Officer route; it does not change domain data or authorization.
- **Page-local draft**: Values entered in the open UI but not yet submitted through the existing explicit action.
- **Page context**: Existing selected season, account, permission, and feature state used to render the selected category.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: All five named pages present their required categories without rendering all categories' content as one continuous page.
- **SC-002**: Users can reach any category within one selection from its existing top-level page, without adding or removing top-level navigation routes.
- **SC-003**: In all five named pages, users can switch categories and return without losing applicable unfinished entries.
- **SC-004**: Choosing a category never submits data, sends an announcement, or changes a season or ledger.
- **SC-005**: Every new user-facing category label and explanatory message has English and French coverage.
- **SC-006**: All five pages show clear empty, unavailable, disabled, and unauthorized states where applicable, and remain readable at narrow and wide supported window sizes.
- **SC-007**: In configured, empty, disabled, and inaccessible seasonal-workspace fixtures, visible seasonal routes remain under Guild Rules, setup routes remain under Guild Setup, and all Officer section headings resolve to localized English/French labels without changing route or access outcomes.

## Assumptions

- The user-approved visual reference is a horizontal category tab row nested inside the existing selected page. The shared Midnight shell remains unchanged; the approved duplicate-removal refinement consolidates redundant season entries in the existing left navigation.
- The three first candidates are Player Raid Roster, Officer Seasonal Roster, and My Dibs. The bounded audit found two additional strong candidates: Officer Loot Eligibility and Officer Announcements.
- Officer Module Policy, Raid Readiness/Guild Setup Checks, and technical diagnostics are deferred from this rollout: their policy/save or all-status visibility makes hiding information in categories a separate design decision. They may be reconsidered after this feature is validated.
- All existing service calls and state ownership remain authoritative; category selection is presentation-only.
- No SavedVariables, synchronization, lifecycle, authorization, accounting, or ledger schema changes are required.
