# Feature Specification: LibRichTextEditor-1.0

**Feature Branch**: `031-rich-text-editor`

**Created**: 2026-12-04

**Status**: Implementation tasks complete — Retail-client validation pending

**Input**: User direction: create an independent, reusable rich-text editor and viewer for WoW addons, integrate with AceGUI, make untrusted documents safe, and introduce it progressively into RCLootCouncil_Dibs without changing existing accounting or authorization behavior.

## User Scenarios & Testing

### User Story 1 - Edit and preview portable rich text (Priority: P1)

An addon user edits a formatted note using a multiline source editor, a toolbar, and a live or explicitly refreshed preview, then retrieves a portable document string for the owning addon to save.

**Why this priority**: Safe, reusable authoring and display are the library's core value and can be delivered without changing Dibs data ownership.

**Independent Test**: Create the editor with a sample document, apply each supported formatting action to selected and unselected text, retrieve the document, and verify that the viewer renders the same formatting.

**Acceptance Scenarios**:

1. **Given** a writable editor with a selection, **When** the user applies bold, italic, underline, strike-through, color, heading, paragraph, list, or link formatting, **Then** the resulting document can be retrieved, bold and italic render with their corresponding bundled font faces, numbered list labels are generated sequentially and reflect nesting (for example `2.`, `2.1`, `2.2`, `3.`), and any remaining unsupported style is explicitly identified.
2. **Given** an editor with no selection, **When** the user applies a formatting action, **Then** it affects subsequent typing or inserts a valid empty-formatting placeholder without corrupting surrounding text.
3. **Given** a changed document, **When** the user undoes or redoes an edit, **Then** the document and preview return to the corresponding prior or next state.
4. **Given** a configured maximum length, **When** an insertion would exceed it, **Then** the limit is enforced and the user is told that the content was not fully accepted.
5. **Given** a French or English client or override, **When** the editor or viewer is displayed, **Then** all library-owned controls and accessibility/help text use that language or the documented English fallback.

### User Story 2 - Safely view shared or imported documents (Priority: P1)

An addon displays a document that may have come from another player or an external source without executing it or allowing its markup to create arbitrary UI or links.

**Why this priority**: Documents are untrusted input; safe display is a prerequisite to sharing the library and to integrating it with Dibs data.

**Independent Test**: Render valid, malformed, oversized, deeply nested, and hostile documents in an isolated test harness; verify allowlisted output, bounded work, visible degradation, and no execution or unsafe link activation.

**Acceptance Scenarios**:

1. **Given** supported formatting, **When** a document is rendered, **Then** only the documented formatting and validated references appear.
2. **Given** unsupported or malformed input, **When** it is rendered, **Then** the viewer safely displays escaped text or a clear unsupported-content marker without losing neighboring valid text.
3. **Given** a forbidden link, texture, atlas, or embedded control sequence, **When** it is rendered or activated, **Then** the reference is rejected and cannot invoke an unrelated action.
4. **Given** a document exceeds a configured length or nesting limit, **When** it is parsed, **Then** parsing terminates within the resource budget and reports a clear validation result.
5. **Given** any document content, **When** it is processed, **Then** no content is evaluated as Lua or treated as executable code.

### User Story 3 - Embed a reusable AceGUI editor or viewer (Priority: P1)

An addon developer can obtain a versioned editor and read-only viewer from LibStub, embed them with AceGUI, and use documented methods and callbacks without depending on RCLootCouncil_Dibs.

**Why this priority**: The library must be usable and maintainable independently rather than being a Dibs-specific UI component.

**Independent Test**: Load the library with the existing test doubles and a minimal addon fixture, create/release/reacquire each widget, and verify that public methods, callbacks, and state reset work without Dibs globals.

**Acceptance Scenarios**:

1. **Given** LibStub and AceGUI are available, **When** an addon requests each widget, **Then** the requested library version and widgets are available without requiring Dibs modules or SavedVariables.
2. **Given** a widget is released and reused, **When** it is reacquired, **Then** document text, selection, history, callbacks, read-only/disabled state, limits, and preview configuration do not leak from the previous owner.
3. **Given** a read-only viewer, **When** the user attempts editing or formatting, **Then** no document change occurs.
4. **Given** an application callback observes a document change, **When** the content changes, **Then** it receives the updated portable document string and no private library state.

### User Story 4 - Preserve Dibs text and integrate progressively (Priority: P2)

A Dibs player or officer reads and edits selected descriptions with richer presentation while the owning Dibs service retains all data, permissions, synchronization, and accounting decisions.

**Why this priority**: The library's first practical integration should improve existing descriptions while remaining separate from Dibs policy and the ledger.

**Independent Test**: Open existing plain-text season/calendar descriptions in the new viewer/editor, make and discard or save an explicitly authorized text edit, and verify that legacy text remains readable and no unrelated Dibs state changes.

**Acceptance Scenarios**:

1. **Given** an existing plain-text description, **When** it is opened in the library, **Then** it remains readable without a destructive migration or changed stored value.
2. **Given** an existing Dibs surface that adopts the library, **When** a user views or edits text, **Then** existing authorization and protected-action checks remain the only authority for persistence.
3. **Given** a Dibs text value arrives through synchronization or import, **When** it is displayed, **Then** it is treated as untrusted text and validated independently from the sync/import authorization.
4. **Given** a library parse or render failure, **When** Dibs displays the description, **Then** the failure is surfaced and the original text remains available; no accounting or season transition is affected.

### User Story 5 - Use verified World of Warcraft references (Priority: P2)

An addon user can view supported native game links and visual references in a document without relying on unverified client APIs or bypassing Blizzard's protected-action rules.

**Why this priority**: Native item, spell, player, quest, texture, atlas, raid-marker, role, and class-color references can make raid notes more useful, but must be proven safe and compatible.

**Independent Test**: For each reference type found technically supported, run simulated parser/render tests and a Retail-client check; unsupported types remain inert and are documented.

**Acceptance Scenarios**:

1. **Given** a supported and valid native reference, **When** it is displayed, **Then** it uses the intended game representation and only its documented interaction.
2. **Given** Shift-click insertion of a supported item or spell link is available in the target client, **When** a user inserts it into an editor, **Then** the insertion is handled by the normal edit control and does not invoke protected gameplay actions.
3. **Given** the target client does not expose a safe API for a requested reference, **When** the library encounters it, **Then** it remains inert, degrades safely, and the limitation is documented.

### User Story 6 - Obtain a portable example and API guidance (Priority: P2)

An external addon developer can install a small demonstration addon, follow the API documentation, and understand dependency, licensing, compatibility, and security limitations.

**Why this priority**: Reusability cannot be established by Dibs-only tests or implicit implementation knowledge.

**Independent Test**: Follow the documented installation and examples in a clean local addon fixture and check that all documented public methods and callbacks are exercised.

**Acceptance Scenarios**:

1. **Given** the demonstration addon and documented dependencies, **When** it is loaded without Dibs, **Then** it demonstrates both editor and viewer behavior.
2. **Given** an external developer reads the API guide, **When** they use a supported method or callback, **Then** argument types, return behavior, limits, and lifecycle requirements are specified.
3. **Given** the library is packaged for distribution, **When** licensing and provenance are reviewed, **Then** original code and all reused components have explicit compatible notices and attribution.

### Edge Cases

- Empty documents, empty formatting selections, repeated whitespace, line endings, emoji, accented text, and other multibyte UTF-8 input.
- Selections spanning line boundaries, formatting delimiters, and the start or end of the document.
- Undo/redo after edits, external `SetText`, limit changes, read-only transitions, or widget recycling.
- Unknown syntax mixed with valid syntax; nested and adjacent formatting; malformed closing or escaping.
- Native link identifiers with invalid numbers, unsupported kinds, forged display text, or trailing markup.
- Documents at, below, and above the configured length, nesting, and render-work limits.
- Missing LibStub/AceGUI, duplicate embedded library versions, repeated load, and a widget acquired from a shared AceGUI pool.
- Combat lockdown, where frame creation or mutation is restricted; non-critical preview work must not destabilize the UI.
- Existing text that is not valid UTF-8 or contains legacy WoW color/hyperlink codes.

## Requirements

### Functional Requirements

- **FR-001**: The library MUST be independently usable and MUST NOT require RCLootCouncil_Dibs, its namespace, SavedVariables, domain services, or permissions.
- **FR-002**: The library MUST expose versioned editor and read-only viewer widgets through the supported addon widget ecosystem and document their public API.
- **FR-003**: The editor MUST support multiline text, selection, clipboard behavior provided by the target client, a formatting toolbar, a preview, character counting, and configurable read-only, disabled, length, toolbar, and preview settings.
- **FR-004**: The editor MUST provide portable formatting syntax and toolbar actions for bold, italic, underline, strike-through, text colors, headings, paragraphs, bulleted and numbered lists, and links. The viewer MUST render bold and italic with licensed bundled font faces; any unsupported style MUST use an explicit documented fallback and MUST NOT claim that the style was rendered.
- **FR-005**: The editor MUST support insertion, undo, redo, clear, text retrieval, and setting text without silently truncating existing content.
- **FR-006**: The viewer MUST render documents in read-only mode and MUST not expose mutation callbacks or controls.
- **FR-007**: The storage format MUST be portable plain text based on Markdown with documented WoW-specific extensions; unsupported features MUST remain readable as text.
- **FR-008**: The editor MUST preserve valid UTF-8 input without splitting multibyte characters when counting, limiting, editing, or truncating content.
- **FR-009**: The parser and renderer MUST apply strict allowlists to formatting, links, game references, textures, and atlases and MUST escape content before rendering it.
- **FR-010**: The library MUST enforce configurable document-length, nesting-depth, and processing-work limits and MUST provide visible validation errors rather than silently accepting unsafe or incomplete documents.
- **FR-011**: The library MUST NOT evaluate document contents as Lua or execute any document-provided code.
- **FR-012**: Malformed or unsupported content MUST degrade predictably without crashing the addon or discarding neighboring valid content.
- **FR-013**: Widgets MUST honor the AceGUI acquire/release lifecycle, clear callbacks and document-specific state on release, and be safe when reused from a widget pool.
- **FR-014**: Public methods MUST include, at minimum, text get/set, read-only and disabled state, maximum length, toolbar and preview controls, format selection, text insertion, supported game-link insertion, formatting, undo, redo, and clear behavior.
- **FR-015**: Library-owned controls and help text MUST be localized in French and English with English fallback.
- **FR-016**: Phase-two game-reference support MUST be limited to APIs and interactions verified against the supported Retail clients; unsupported or unverified references MUST remain inert and be documented.
- **FR-017**: The library MUST assess advanced features including tables, checkboxes, alignment, quotes, separators, keyboard shortcuts, find/replace, fullscreen, resizing, configurable themes/toolbars, import/export, deferred rendering, and WYSIWYG editing; only features proven viable and safe may be implemented.
- **FR-018**: Markdown editing with a separate preview MUST NOT be described as WYSIWYG.
- **FR-019**: Dibs integrations MUST leave persistence, authorization, synchronization, audit, and business rules in their existing owners and MUST preserve existing plain-text values without a destructive migration. The initial integration MUST reuse an existing season description/rules field and MUST NOT add calendar event fields or synchronized schema changes.
- **FR-020**: The delivery MUST include automated tests, security and performance evidence, a standalone demonstration addon, installation guidance, API documentation, dependency/license attribution, and a changelog.

### Key Entities

- **Document**: Portable text content, formatting syntax, and optional validated game-specific references.
- **Editor widget**: A writable, bounded presentation component that emits application callbacks but does not own application persistence or policy.
- **Viewer widget**: A read-only presentation of a validated document.
- **Render policy**: The allowlisted formats, references, and resource limits applied when parsing and displaying a document.
- **Addon integration**: An application-owned use of the widgets that retains ownership of persistence, permissions, and domain behavior.

## Success Criteria

### Measurable Outcomes

- **SC-001**: An external addon can create an editor and viewer and complete a set/get/format/read-only/release-reuse cycle using only the published API, without loading Dibs.
- **SC-002**: All MVP formatting syntax and editor actions have passing automated tests for selections, empty selections, multiline input, and valid UTF-8; bold and italic produce distinct font-face output, and each remaining unsupported style has a reproducible documented fallback.
- **SC-003**: All malicious-input fixtures are rejected or rendered as inert text; none execute code, activate a disallowed reference, or exceed configured processing bounds.
- **SC-004**: A 10,000-character document at the configured maximum nesting level completes preview rendering within 100 ms at the 95th percentile over 25 iterations in the documented local benchmark environment, with no permanent polling loop.
- **SC-005**: At least 990 of 1,000 deterministic valid UTF-8 document fixtures preserve their exact source through edit-free set/get and serialize/parse round trips; all known edge fixtures are enumerated and any excluded case is documented.
- **SC-006**: Reacquiring a recycled widget produces no callbacks or state from its prior owner across 100 consecutive reuse cycles, asserted by an automated lifecycle test.
- **SC-007**: Every supported native reference type has a passing automated validation fixture and a separately recorded Retail-client verification; unverified types are explicitly listed as unsupported.
- **SC-008**: A developer can follow the standalone example and API guide to integrate the viewer and editor without consulting Dibs-specific code.
- **SC-009**: The initial Dibs integration leaves existing plain-text descriptions readable, creates no new ledger transactions, and changes no permissions or synchronized domain fields.

## Assumptions

- Existing plain-text descriptions are valid input and remain readable without data migration; Markdown is an additive interpretation of text, not a new authority or accounting format.
- The library may depend on LibStub and AceGUI being present as normal addon libraries and on the approved SIL OFL 1.1 Lato static regular, bold, italic, and bold-italic font assets, but must not depend on Dibs. The selected upstream revision, asset fingerprints, license, compatibility, and package impact MUST be recorded in the feature plan.
- Blizzard APIs and client restrictions can make some requested formatting or game-reference interactions unavailable; unsupported features are documented rather than simulated as working.
- The first Dibs integration uses the existing season description/rules fields. Per-event calendar notes and other Dibs text fields are separate future integrations because the current calendar event contract has no description field.
- Distribution preparation and local packaging are in scope; creating a remote repository, publishing, releasing, installing into a live WoW client, or pushing changes is not authorized.
