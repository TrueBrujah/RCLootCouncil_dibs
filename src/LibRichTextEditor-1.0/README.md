# LibRichTextEditor-1.0

A standalone Lua library for editing and safely viewing bounded Markdown-derived
documents in WoW Retail addons. The editor edits source text and provides a
separate preview; it is not WYSIWYG.

## Dependencies and installation

The library uses the addon's shared LibStub and AceGUI-3.0 providers. Copy the
`LibRichTextEditor-1.0/` directory into an addon and load
`LibRichTextEditor-1.0.xml` from its TOC after LibStub/AceGUI and before code
that creates its widgets. Core parsing and rendering remain available without
AceGUI; widget registration is skipped when AceGUI is absent. The library does
not require RCLootCouncil_Dibs or SavedVariables.

## Basic use

```lua
local AceGUI = LibStub("AceGUI-3.0")
local editor = AceGUI:Create("RichTextEditor")
editor:SetWidth(560)
editor:SetHeight(320)
editor:SetText("# Raid plan\n\nBring **food** and *water*.")

local viewer = AceGUI:Create("RichTextViewer")
viewer:SetText(editor:GetText())
viewer:SetReadOnly(true)

editor:SetCallback("OnTextChanged", function(_, _, source)
  viewer:SetText(source)
end)
```

Attach each widget's `frame` to the owning UI, and release it through
`widget:Release()` when that UI closes. The widgets own neither persistence nor
application permissions.

## Limits and safety

The default editor limit is 16,384 Unicode code points and 65,536 UTF-8 bytes.
Parser depth, node count, work, diagnostic count, and rendered output also have
fixed bounds. An embedding addon may lower per-widget character limits. Invalid
text is rejected for editing without replacing the prior source; invalid UTF-8
in viewer input is replaced only for preview and remains retrievable with
`GetText()`.

The parser recognizes only the documented subset in
[`contracts/format.md`](../../specs/031-rich-text-editor/contracts/format.md).
Raw HTML, WoW escape sequences, textures, and atlases are never accepted as
executable markup. External URLs are shown as blue links that open a copy
window; nothing is opened automatically. Native references use validated
portable identifiers. AceGUI previews use the bundled Lato regular, bold,
italic, and bold-italic faces; the source remains plain text and the preview is
not WYSIWYG. Underline and strike-through are drawn as thin lines in the text
color. If an approved font cannot load, the preview uses the default UI font
and shows a notice. The standalone package must include the complete `Fonts/`
directory, including its OFL license and provenance record. Validated
`[[color=#RRGGBB|text]]` values produce WoW color sequences in the preview; this
display still requires Retail verification. The Color toolbar action opens a
palette beside its button with WoW class colors, item-quality colors, and a
Custom choice; it is repositioned to stay within the screen bounds.

Lists are indented, with wrapped lines aligned after the marker. Prefix a list
item with two spaces or one tab per level (three levels maximum); in the editor,
Tab and Shift+Tab change the level of the current or selected list lines.
Ordered-list labels are generated sequentially by level, for example `1.`, `2.`,
`2.1`, `2.2`, `3.`. This changes only the preview, not the source markers.

Formatting can span consecutive lines in one paragraph; blank lines and
headings or list items end that paragraph. Toolbar formatting applies to each
selected non-empty line, and heading/list buttons prefix the current or
selected lines. Existing source is never rewritten merely to display it.

See [`API.md`](API.md) for methods, callbacks, and lifecycle behavior. Retail
keyboard selection, IME, hyperlink, combat, styling, and pool behavior still
require the manual checks listed in the feature quickstart.

## License and version history

Original first-party code is distributed under the MIT License in `LICENSE`.
See `CHANGELOG.md` for library changes. No third-party parser or framework code
is included in this library directory.
