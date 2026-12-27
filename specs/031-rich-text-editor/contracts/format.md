# Document Format and Rendering Contract

## Source model

Documents are plain UTF-8 text with a documented Markdown-derived subset. They are data, never executable code. The exact source string is the persistence/interchange value; rendering does not rewrite it.

## Initial grammar

- Blocks: paragraphs separated by blank lines; headings using one to three leading `#` characters; unordered list items using `- `; ordered list items using `1. `-style prefixes. List items may be nested up to three levels: each tab or two leading spaces adds one level, deeper indentation is clamped to the third level (user-approved on 2026-12-06). Renderers indent each level and align wrapped lines after the marker. Unordered lists use `•`, `–`, and `·` by level. Consecutive ordered list items are numbered automatically by level, for example `1.`, `2.`, `2.1`, `2.2`, `3.`; numbering restarts after a non-list block or when switching between ordered and unordered lists. Source marker numbers remain unchanged.
- Inline: `**strong**`, `*emphasis*`, combined `***strong emphasis***`, `__underline__`, `~~strike-through~~`, `[label](destination)`, and `[[color=#RRGGBB|text]]`.
- WoW references: `[label](wow:item:ID)`, `[label](wow:spell:ID)`, `[label](wow:quest:ID)`, and `[label](wow:player:Name-Realm)` where the identifier validates against the specific link-kind grammar. Item/spell insertion helpers emit the portable form.
- Markdown escaping is supported only for the documented delimiter and bracket characters. Unknown tags and raw HTML are always literal text.
- Only the exact syntax above is parsed. Nested inline formatting is limited to the configured depth; unsupported nesting is escaped as text.
- Inline formatting can span consecutive lines within one paragraph, but not a blank line or another block. The preview preserves those line breaks. Toolbar inline formatting applies separately to each selected non-empty line; heading and list commands prefix each selected line, or the current line when there is no selection.

The WoW-specific `wow:` links are portable identifiers, not raw `|H` hyperlinks. The renderer constructs any native display or tooltip reference from validated nodes. Arbitrary color, texture, atlas, font, or frame declarations are not part of the initial grammar.

## Rendering and links

- Text is escaped for SimpleHTML and WoW inline escape delimiters before any renderer-generated formatting is added. A validated six-digit color can generate a bounded WoW color sequence; nested colors restore the enclosing color. Retail display remains to be verified.
- The SimpleHTML projection emits only supported block/inline elements; lists may be rendered as ordinary paragraphs with safe bullet/number prefixes. AceGUI previews render the sanitized AST directly as bounded FontString runs and never pass document text as FontString or SimpleHTML markup.
- Hyperlink schemes are allowlisted. `http` and `https` destinations are displayed as clickable link labels; a click opens a library-owned copy window with the URL selected (user-approved on 2026-12-06). No browser, script, addon action, chat command, or arbitrary `SetItemRef` behavior is invoked. Plain-text and SimpleHTML projections keep the `label (url)` form.
- Native item, spell, quest, or player references are activated only after their IDs/names pass per-kind validation. Unknown or invalid references appear as plain text with a validation diagnostic.
- Textures, atlases, raid markers, role icons, and icons are not accepted as arbitrary input. Any future additions require a separately documented identifier allowlist and Retail verification. Class colors are editor presets only: the palette writes ordinary `[[color=#RRGGBB|text]]` source, so documents never depend on class tokens. The palette opens beside its triggering control and is repositioned within the screen bounds when frame geometry is available.
- The AceGUI preview uses fixed, bundled regular/bold/italic/bold-italic Lato font faces to render bold and italic runs. Font paths are renderer-owned and cannot be supplied by a document. Underline and strike-through are drawn by the renderer as 1-pixel textures in the run color below or through each rendered segment (user-approved on 2026-12-06); they still require Retail visual verification. Missing font faces fall back to the default UI font and produce a visible notice. Empty color and empty double-delimiter placeholders do not create visible preview content or a style warning.

## Limits

- Default editable maximum: 16,384 Unicode code points and 65,536 UTF-8 bytes.
- Fixed parser budgets: maximum nesting depth 8, maximum 4,096 AST nodes, maximum rendered output 262,144 bytes, and maximum 100,000 parser operations.
- An embedding addon may lower document limits, but cannot disable fixed safety budgets. Configurations outside safe documented ranges are rejected.
- Parsing is linear in accepted source size under the operation budget. On limit exhaustion, source remains intact and the viewer shows an explicit truncation/error notice.
- Invalid UTF-8 remains retrievable as original bytes when set from legacy owner data; preview substitutes invalid sequences with U+FFFD. Editing an invalid sequence is rejected until the owner normalizes it.

## Compatibility

- Plain text is valid source and remains plain text when opened and saved without formatting changes.
- Renderer output is transient and MUST NOT be stored, synchronized, or treated as a canonical document.
- Existing Dibs season fields remain governed by their existing validators and revisioned services. Their existing maximum lengths may be lower than the library's general defaults.
