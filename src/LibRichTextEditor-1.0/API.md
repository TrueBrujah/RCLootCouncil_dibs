# LibRichTextEditor-1.0 API

## Loading

Load `LibRichTextEditor-1.0.xml` after LibStub and AceGUI-3.0. Obtain the library
with `LibStub("LibRichTextEditor-1.0")`. It is independent of Dibs and can still
provide core parsing/rendering without AceGUI.

## AceGUI widgets

```lua
local AceGUI = LibStub("AceGUI-3.0")
local editor = AceGUI:Create("RichTextEditor")
local viewer = AceGUI:Create("RichTextViewer")
```

Both widgets expose `SetText(text)`, `GetText()`, `SetDisabled(enabled)`,
`SetFormat("markdown")`, and `GetValidationErrors()`. Errors are returned as
`false, code`; diagnostics contain stable codes and source offsets, never source
content.

### RichTextEditor

| Method | Behavior |
|---|---|
| `SetText(text)` / `GetText()` | Validate/set or retrieve the exact source. A rejected value does not replace the current source. Programmatic set does not emit `OnTextChanged`. |
| `SetReadOnly(enabled)` | Prevent user editing and formatting without changing the source. |
| `SetDisabled(enabled)` | Disable user interaction independently of read-only state. |
| `SetMaxLetters(count)` | Set a non-negative Unicode code-point limit. A limit below current content is rejected; text is not truncated. |
| `SetToolbarEnabled(enabled)` | Show or hide formatting controls. |
| `SetPreviewEnabled(enabled)` | Show or hide the separate preview. |
| `SetFormat("markdown")` | Select the sole supported source format. Other formats are rejected. |
| `InsertText(text)` | Insert at the caret or replace the tracked selection, subject to limits. |
| `InsertItemLink(link)` / `InsertSpellLink(link)` | Convert only a well-formed matching WoW hyperlink to its portable reference form. |
| `ApplyFormatting(format[, color])` | Apply a supported toolbar command. Inline styles wrap each selected non-empty line or insert an empty delimiter pair at the caret. Heading and list commands prefix the selected lines or the current line. For `"color"`, an optional `#RRGGBB` value replaces the white default (`INVALID_COLOR` otherwise). |
| `ApplyColor(color)` | Wrap the selection (or insert an empty pair) with a validated `#RRGGBB` color. |
| `OpenColorPalette([anchor])` | Open the shared palette by the supplied anchor frame (the Color button by default): WoW class colors, item-quality and other presets, and a Custom choice using a draggable, screen-clamped Blizzard color picker. The chosen color is applied at the saved caret or selection even if the editor loses focus while choosing. The palette stays within the screen bounds when frame geometry is available. Returns `false, "COLOR_PALETTE_UNAVAILABLE"` if the palette cannot be created. |
| `IndentList(delta)` | Add (`1`) or remove (`-1`) one nesting level on the selected or current list lines; Tab and Shift+Tab call it. |
| `Undo()` / `Redo()` | Move through bounded source history; return `false, "HISTORY_EMPTY"` when unavailable. |
| `Clear()` | Clear source, selection, and preview and emit the normal user-change callback. |
| `GetCharacterCount()` | Return the Unicode code-point count. |

The source input and preview have separate bordered, scrollable areas. The
preview updates after accepted edits; its Update preview button refreshes display
without changing source or emitting `OnTextChanged`. Heights below the minimum
needed for both areas are expanded, including when toolbar buttons wrap.
Bold and italic use bundled fixed Lato font faces in the FontString preview.
Underline and strike-through are drawn as thin lines in the text color; if a
font file cannot load, the default UI font is used with a notice. The Color
toolbar action opens a palette of class colors, item-quality colors, and a
Custom choice; source may specify any six-digit color. List items are indented
from the left margin, wrapped lines align after the marker, and up to three
nesting levels (two spaces or one tab per level) use `•`, `–`, and `·` bullets.
Ordered list numbers are generated from item position and nesting, such as
`1.`, `2.`, `2.1`, `2.2`, `3.`; source markers are not rewritten.
Generated color display requires Retail verification.

Callbacks:

- `OnTextChanged(widget, event, source)` is emitted for accepted user-originated
  changes; `source` is the portable document string.
- `OnValidationError(widget, event, code, offset)` reports safe diagnostic
  metadata without including document contents.

### RichTextViewer

The viewer has no editing or formatting controls. `SetText(text)` safely
renders and retains the original source for `GetText()`. `SetReadOnly(true)` is
accepted; `SetReadOnly(false)` is rejected. `SetMaxLetters(count)` configures
its render limit and oversized content is visibly reported.

`OnLinkClick(widget, event, kind, identifier)` fires only for validated native
references. External HTTP(S) links are shown as blue clickable labels; clicking
one opens a library-owned copy window with the URL selected for Ctrl+C. No
browser or other action is invoked. The embedding addon is responsible for any
interaction it adds to the callback.

## Lifecycle

Attach `widget.frame` to the owning UI. Use `widget:Release()` when finished;
the widgets clear source, callbacks, selection, history, validation data, and
configuration before pool reuse. Do not retain private widget fields or assume
that a released instance remains assigned to the same owner.

## Stable error codes

Common codes include `INVALID_TYPE`, `INVALID_UTF8`, `DOCUMENT_TOO_LARGE`,
`CHARACTER_LIMIT`, `INVALID_LINK`, `INVALID_LIMIT`, `INVALID_FORMAT`,
`UNSUPPORTED_FORMAT`, `SELECTION_UNAVAILABLE`, `HISTORY_EMPTY`,
`NESTING_LIMIT`, and `RENDER_FAILED`. Limits and syntax are specified in
[`contracts/format.md`](../../specs/031-rich-text-editor/contracts/format.md).
