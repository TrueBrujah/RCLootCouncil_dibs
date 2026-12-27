# Research: LibRichTextEditor-1.0

**Retrieved**: 2026-12-04

## Decisions

### Use a bounded first-party Markdown subset for untrusted documents

**Decision**: Implement a small, documented Markdown-derived grammar and an allowlisted renderer in first-party source. Do not vendor LibSimpleHTMLMarkdown or LibMarkdown-1.0 for the initial library.

**Rationale**:

- The existing embedded AceGUI 3.0 and LibStub provide the required widget and library-versioning foundations.
- The original LibMarkdown-1.0 repository is archived and its own successor marks it unmaintained.
- LibSimpleHTMLMarkdown is an active MIT project, but its source allows arbitrary link schemes, passes accepted raw HTML through a parser path that was not fully auditable in this review, concatenates unvalidated texture/atlas references, and has no document-length, nesting-depth, or parser-iteration budget. Its 20-entry render cache retains whole document strings. These properties do not meet this feature's untrusted-input and resource-bound requirements.
- LibSimpleHTMLMarkdown also cannot render true inline bold or italic in SimpleHTML; its documented approach is a color-based emulation. The Dibs project must not claim that this or a Markdown preview is WYSIWYG.
- BigNoteBox is GPL-3.0 and is not suitable for embedding into this MIT-licensed library. Its note-link and HTML-export code is application-specific.
- Total RP 3 is Apache-2.0 and contains useful SimpleHTML/link-handler patterns, but the reviewed code depends on TRP3 mixins/globals and did not establish its parser's sanitization, limits, or standalone reuse suitability. Do not adapt its code in this slice.

**Alternatives considered**:

- Vendor LibSimpleHTMLMarkdown v1.0.5a unchanged and place an adapter in front: rejected because the parser itself has unbounded processing paths and insufficiently validated image/reference inputs; sanitizing around it would duplicate parsing and still not establish a safe resource bound.
- Use abandoned LibMarkdown-1.0: rejected due maintenance status and no verified WoW Retail compatibility.
- Reuse BigNoteBox or Total RP 3 directly: rejected for GPL-3.0 compatibility (BigNoteBox) and addon-specific/unverified parser behavior (Total RP 3).

### Reuse existing framework libraries only

**Decision**: Use the repository's existing AceGUI-3.0 and LibStub copies as-is; do not change their versions or internal contents and do not add a new third-party dependency.

**Rationale**: The repository embeds AceGUI-3.0 minor 41 and LibStub minor 2. AceGUI already provides a pooled multiline EditBox control and the project has tested packaging and LibStub loading. LibStub's `NewLibrary` returns no new library when an equal or newer minor is present, supporting coexistence without replacing newer copies.

**Alternatives considered**: Adding a second parser or UI framework: rejected because no candidate met the complete security, compatibility, and maintenance requirements, and AceGUI already supplies the needed lifecycle.

### Use Markdown source editing plus a separate preview

**Decision**: Keep editing in a multiline source editor and render a separate preview. Do not implement or describe the interface as WYSIWYG.

**Rationale**:

- Blizzard's generated EditBox documentation exposes text insertion, cursor and UTF-8 cursor positions, highlighting, and multiline behavior, but no public selection-range getter was found in the reviewed API reference.
- SimpleHTML documents `SetText`, font configuration, hyperlink callbacks, and content sizing. SimpleHTML does not provide general inline formatting elements; the community API reference documents a restricted element set and no true inline bold/italic support.
- Selection and toolbar behavior must therefore be built and tested as a first-party editor interaction, with a safe fallback if the target client cannot expose a reliable selected range.

### Generate hierarchical ordered-list labels

**Decision**: Derive ordered-list labels from consecutive list blocks and their indentation instead of repeating source marker numbers. Top-level items count sequentially; nested items append their level counter (`2.1`, `2.2`), and the sequence resets after non-list content or a list-type change. The source remains untouched.

**Rationale**: This supports nested numbered lists consistently with the approved indentation behavior while preserving the portable source string. The renderer owns the generated labels, and Tab/Shift+Tab continue to change only source indentation.

### Render bold and italic with fixed, licensed font faces

**Decision**: Following explicit user approval on 2026-12-05, use a first-party bounded FontString flow renderer for preview text and four unmodified static Lato faces (regular, bold, italic, bold-italic). Keep SimpleHTML out of the rich preview because its documented inline elements do not include font-style tags. Underline and strike-through remained plain-text fallback styles until 2026-12-06, when the user approved drawing them as 1-pixel renderer-owned textures under or through each segment.

**Rationale**:

- The SimpleHTML reference lists only `h1`-`h3`, `p`, `img`, `a`, and `br`; it does not support `<b>`, `<i>`, or per-run font-family selection.
- FontString `SetFont` documents only `OUTLINE`, `THICKOUTLINE`, `MONOCHROME`, and `SLUG`, not bold or italic switches.
- A fixed set of face paths can render typography without accepting document-controlled font names, markup, or assets. Renderer layout must remain bounded by the existing document and node limits.
- Google Fonts' `ofl/lato` provides static Latin/Latin-extended faces under SIL OFL 1.1. Fonts remain unmodified and are bundled with the upstream license.

**Approved font source**: `https://github.com/google/fonts/tree/15e8fc68b03a0214ace8b52ca0153e1b597345ec/ofl/lato`; source revision `15e8fc68b03a0214ace8b52ca0153e1b597345ec`. Bundle `Lato-Regular.ttf`, `Lato-Bold.ttf`, `Lato-Italic.ttf`, `Lato-BoldItalic.ttf` and `OFL.txt`. Record SHA-256 for each downloaded asset in the feature's font provenance file. No font transformation or subsetting is approved.

**Alternatives considered**: Inline WYSIWYG through EditBox or unrestricted HTML: rejected because EditBox edits source text and SimpleHTML is not a general HTML/browser renderer.

### Limit the first Dibs integration to existing season text fields

**Decision**: Use existing season description and raid-rule text for the initial Dibs integration. Do not add a per-event description field or alter the calendar sync schema in this slice.

**Rationale**: The current calendar event contract has no description field, and the calendar's local/remote write path is explicitly fail-closed while roster freshness is unavailable. Extending an event payload would require a separately versioned and capability-safe sync contract. Existing season descriptions and raid rules already have bounded, revisioned persistence and existing permission-checked edit paths.

**Alternatives considered**: Adding an event description to calendar operations immediately: rejected for this first integration because it changes the synchronized calendar payload and would create an unusable write control while the documented authority freshness gate remains closed.

## Verified ecosystem facts

| Component | Evidence and conclusion |
|---|---|
| Ace3 / AceGUI-3.0 | [Upstream source](https://github.com/WoWUIDev/Ace3) was updated 2026-12-04 and lists Retail 12.x interfaces. AceGUI includes a multiline EditBox, but no Markdown/SimpleHTML widget in core. Its upstream license is Limited BSD; the repository uses its existing embedded copy and does not change it. |
| LibStub | Existing [source](../../src/libs/LibStub/LibStub.lua) declares minor 2 and public-domain status. Its `NewLibrary`/`GetLibrary` APIs are already used for library coexistence. |
| LibMarkdown-1.0 | [Original upstream](https://github.com/endurantgames/WoW-LibMarkdown) is archived, MIT-licensed, and its successor states it is no longer maintained. |
| LibSimpleHTMLMarkdown | [Upstream source](https://github.com/Twintop/LibSimpleHTMLMarkdown) has recent 1.0.5a release activity, lists Retail 12.x, and is MIT-licensed. Source review found HTML escaping for common entities but no URL scheme allowlist, unvalidated image/atlas strings, no document-size/depth/iteration budget, and emulated rather than true bold/italic. It is not adopted. |
| Markdown Notepad | [Upstream source](https://github.com/Twintop/MarkdownNotepad) is MIT-licensed and uses LibSimpleHTMLMarkdown. Its link interactions use copy dialogs and game-link handlers, but note-size limits and preview debouncing were not established. It is a useful consumer example, not a dependency. |
| BigNoteBox | [Upstream repository](https://github.com/DukulWoW/BigNoteBox) is GPL-3.0 and has a recent Retail 12.x TOC/release. Its reviewed link and HTML export files are application-specific; no parser/editor suitable for reuse was established. Do not embed its code. |
| Total RP 3 | [Upstream repository](https://github.com/Total-RP/Total-RP-3) is Apache-2.0, actively released, and lists Retail 12.x. Its HTML frame and link utilities depend on TRP3-specific mixins/globals. The reviewed files did not establish the parser's escaping, sanitization, or resource limits; no code is adopted. |
| Blizzard EditBox / SimpleHTML | Blizzard's generated API documentation was read from the [public UI-source mirror](https://github.com/Gethe/wow-ui-source/tree/live/Interface/AddOns/Blizzard_APIDocumentationGenerated). It documents `EditBox` text/cursor/highlight operations and SimpleHTML `SetText`, `GetContentHeight`, font and hyperlink APIs. The mirror is not an official Blizzard documentation site and no Retail client test was performed. |
| SimpleHTML capabilities | The [community API reference](https://warcraft.wiki.gg/wiki/UIOBJECT_SimpleHTML) documents a limited element set (`h1`-`h3`, `p`, `img`, `a`, `br`) and does not support inline bold/italic tags. |
| FontString styling | The [FontInstance SetFont reference](https://warcraft.wiki.gg/wiki/API:FontInstance_SetFont) documents `OUTLINE`, `THICKOUTLINE`, `MONOCHROME`, and `SLUG`, but no bold/italic flags. Actual custom TTF rendering still requires Retail verification. |

## Security and compatibility implications

- Treat all text from saved data, imports, and synchronization as hostile, even when its sender was authorized to provide the surrounding record.
- Parse only the documented grammar; never pass user-authored raw HTML or WoW escape sequences through to a renderer.
- Generate native markup only from validated AST nodes. Allowlist link schemes and native reference kinds; never open external URLs automatically.
- Validate identifiers, dimensions, and texture/atlas names before rendering; unknown content becomes inert readable text.
- Apply byte, UTF-8, nesting, output-size, and processing-work bounds before allocation-heavy rendering.
- API documentation from the UI-source mirror and community wiki is not proof of behavior in a Retail client. Mark native links, protected-frame behavior, visual styling, and recycled-widget rendering as manual Retail gates.

## Sources and review limits

- [LibSimpleHTMLMarkdown README](https://github.com/Twintop/LibSimpleHTMLMarkdown/blob/main/README.md), [renderer source](https://github.com/Twintop/LibSimpleHTMLMarkdown/blob/main/LibSimpleHTMLMarkdown.lua), [AceGUI widget](https://github.com/Twintop/LibSimpleHTMLMarkdown/tree/main/AceMarkdownWidget).
- [Markdown Notepad source](https://github.com/Twintop/MarkdownNotepad), [BigNoteBox source](https://github.com/DukulWoW/BigNoteBox), [Total RP 3 source](https://github.com/Total-RP/Total-RP-3).
- The review did not execute upstream code, conduct an in-client test, or verify every file in BigNoteBox or Total RP 3. Their source-level security behavior remains unverified; they are not selected dependencies. The approved Lato binaries must be fetched from the pinned revision without transformation and fingerprinted before integration.
