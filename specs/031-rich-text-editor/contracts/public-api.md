# Public API Contract: LibRichTextEditor-1.0

This is the planned first stable contract. Library functions return explicit success/error values; they do not throw on invalid document input.

## Loading and versioning

- Register the library as `LibRichTextEditor-1.0` with LibStub.
- Use a monotonically increasing numeric minor revision. If another addon already provides an equal or newer minor, the older copy must not replace it.
- Register AceGUI widget names `RichTextEditor` and `RichTextViewer` only when AceGUI-3.0 is present. The library remains loadable without AceGUI for parser/serializer consumers.
- The library must not require or read `_G.Dibs`, Dibs SavedVariables, RCLootCouncil, or addon-specific permissions.

## Editor widget methods

| Method | Contract |
|---|---|
| `SetText(text)` | Validates type and configured limits. On success sets source, resets history, refreshes preview, and returns `true`; otherwise returns `false, code` and preserves the existing source. |
| `GetText()` | Returns the exact source string currently held by the editor. |
| `SetReadOnly(enabled)` | Prevents user editing and formatting without changing the source or disabled state. |
| `SetDisabled(enabled)` | Disables user interaction while preserving the read-only setting. |
| `SetMaxLetters(count)` | Sets a non-negative code-point limit. Rejects a limit below current content rather than truncating it. |
| `SetToolbarEnabled(enabled)` | Shows/hides editor toolbar controls without changing source. |
| `SetPreviewEnabled(enabled)` | Shows/hides preview and cancels pending render work when disabled. |
| `SetFormat(format)` | Selects the documented Markdown-derived input format. Unknown formats return `false, "UNSUPPORTED_FORMAT"`. |
| `InsertText(text)` | Inserts at the current insertion point or replaces the tracked selection, enforces limits, and returns `true` or `false, code`. |
| `InsertItemLink(link)` | Accepts only a well-formed supported WoW item hyperlink, converts it to the portable item-link extension, and rejects other links. |
| `InsertSpellLink(link)` | Accepts only a well-formed supported WoW spell hyperlink, converts it to the portable spell-link extension, and rejects other links. |
| `ApplyFormatting(format)` | Applies a known formatting command to the tracked selection; with no selection it inserts an empty pair at the caret. Returns `false, "SELECTION_UNAVAILABLE"` when a reliable range is not available. |
| `Undo()` / `Redo()` | Applies the previous/next bounded source snapshot and returns `false, "HISTORY_EMPTY"` when unavailable. |
| `Clear()` | Clears source, selection, and preview through the normal change callback. |

`GetCharacterCount()` returns Unicode code-point count. `GetValidationErrors()` returns a fresh, bounded array of stable codes and source offsets, with no document text.

## Viewer widget methods

- `SetText(text)`: safely validates and renders source; returns `true` or `false, code`. Invalid or over-budget content is displayed as escaped text/fallback and never passed through as raw markup.
- `GetText()`: returns the source text currently displayed.
- `SetReadOnly(true)`: accepted as a no-op for compatibility; `false` is rejected.
- `SetDisabled(enabled)`: disables interactions but never exposes editing controls.
- `SetFormat(format)`: selects only a supported format.
- `SetMaxLetters(count)`: sets the viewer's render limit and visibly reports a rejected oversized source.

## Callbacks

- `OnTextChanged(widget, event, source)`: emitted only for accepted user-originated changes, not for `SetText` unless explicitly requested by the embedding addon.
- `OnValidationError(widget, event, code, offset)`: emitted for bounded parser/limit errors. It never includes raw text or link values.
- `OnLinkClick(widget, event, kind, identifier)`: emitted only for a parsed, validated allowlisted link. External URLs are never opened automatically.
- `OnLinkEnter` / `OnLinkLeave`: may display safe tooltips for validated native references; callbacks receive a link kind and validated identifier only.

## Lifecycle and failure behavior

- `OnAcquire` initializes all flags, source, history, timers, callbacks, and child controls.
- `OnRelease` cancels timers, releases child widgets, clears callbacks and source references, and resets the complete state.
- Invalid `SetText`, unsupported format, unavailable selection, and renderer budget exhaustion are explicit results; no successful-looking fallback replaces document source.
- The widget does not create protected frames, issue gameplay actions, or modify global handlers.
