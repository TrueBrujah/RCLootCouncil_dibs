# Data Model: LibRichTextEditor-1.0

This model is an in-memory presentation contract. The library does not own SavedVariables, guild identity, permissions, synchronization, or persistence.

## Document

- `source`: portable Markdown-derived UTF-8 string owned by the embedding addon.
- `characterCount`: Unicode code-point count used for the user-visible counter and `SetMaxLetters`; not a grapheme-cluster count.
- `byteCount`: UTF-8 byte count used for memory and transport bounds.
- Invalid UTF-8 is retained by `GetText` if set by an existing owner, but replaced with a visible replacement character in the preview and rejected for editing operations that would split or reinterpret it.
- Recommended defaults: 16,384 code points and 65,536 bytes per document; an embedding addon may lower either limit. The parser also has fixed maximum nesting, node, output, and operation budgets that callers cannot disable.

## Parsed document

- `blocks`: ordered dense array of paragraph, heading, and list nodes.
- Ordered list nodes may carry a renderer-derived `displayNumber`; it reflects the contiguous list sequence and nesting, and never changes the source string.
- `inlines`: ordered dense array of text, emphasis, underline, strike-through, color, link, and native-reference nodes.
- `diagnostics`: bounded array of stable error codes and source offsets; never contains document content, link payloads, or player identity.
- Unsupported or malformed syntax is represented as literal text or a plain fallback node; it never becomes a frame, script, or arbitrary markup.

## Render result

- `markup`: generated SimpleHTML string containing only supported structural tags and renderer-created UI escapes.
- `plainText`: safe readable fallback when markup cannot be generated.
- `blocks`: sanitized AST nodes consumed by the bounded FontString preview renderer.
- `hasRichStyles` and fallback flags: indicate source styling and whether a SimpleHTML projection or widget preview must show an explicit fallback notice.
- `diagnostics`: stable error codes, bounded to a fixed maximum.
- `truncated`: indicates that a fixed processing/output budget was reached; the widget shows a visible notice and retains the original source.

## Editor history

- `undoStack` and `redoStack`: bounded snapshots of source strings, not parsed objects or WoW frames.
- A new edit clears `redoStack`; `SetText` resets history by default; `Clear` records or resets according to the documented call option.
- History uses a configurable entry cap and a total retained-byte cap. A snapshot that exceeds the cap is not stored; the edit itself remains visible and the history limitation is surfaced.

## Editor and viewer widget state

- Editor: source, current validated limits, current selection/caret state, history, locale, read-only/disabled/toolbar/preview flags, debounce timer, and callbacks.
- Viewer: source, current safe render result, locale, and hyperlink callbacks. It exposes no editing state or mutation callback.
- On release, each widget cancels scheduled preview work, clears callbacks and source references, releases child widgets, and resets all per-owner state before pooling.

## Dibs ownership

- The first integration reuses `SeasonalRoster`'s existing `description` and `raidRules` strings and its existing revisioned save/publish operations.
- The rich-text library never writes those fields directly. Existing UI controllers retain captured revisions and use the same permission/readiness paths as before.
- No new SavedVariables field, calendar event description, sync message, schema migration, ledger event, or authority state is introduced.
