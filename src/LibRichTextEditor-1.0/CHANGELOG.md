# LibRichTextEditor-1.0 changelog

## 1.0.0

- (2026-12-06) Generate sequential hierarchical numbers for ordered lists and
  fix the Color toolbar action on WoW's Lua runtime; report unavailable palettes.
  Bump the LibStub and AceGUI widget minors so updated code is registered.
- (2026-12-06) Anchor the color palette to its triggering control and keep it
  inside screen bounds, flipping below the control when there is not enough
  room above.
- (2026-12-06) Use `TOOLTIP` strata while the shared color palette is open,
  restore `DIALOG` on close, and raise its frame level above the active control
  on every open, including reuse.
- (2026-12-06) Make the Blizzard Custom color picker draggable by its frame
  title bar and clamp it to the screen.
- (2026-12-06) Preserve the editor's caret or selected range while the Blizzard
  Custom color picker has focus, and apply the chosen color there.
- (2026-12-06) Render HTTP(S) links as clickable labels that open a copy window
  with the URL selected; no browser or external action is invoked.
- (2026-12-06) Indent list items with hanging wrap alignment and support three
  nesting levels (tab or two spaces per level, bullets `•`, `–`, `·`); Tab and
  Shift+Tab change list levels in the editor.
- (2026-12-06) Replace the white-only Color action with a palette of WoW class
  colors, item-quality colors, and a Custom color picker.
- (2026-12-06) Draw underline and strike-through as 1-pixel lines in the run
  color in the FontString renderer; they no longer trigger the inline-style
  fallback notice.

- (2026-12-06) Accept the escaped `||` color separator returned by WoW edit boxes.

- (2026-12-06) Use measured viewer frame dimensions for AceGUI resize callbacks;
  full-width, relative-width, and full-height layout modes no longer reach
  numeric frame sizing APIs. Source and callback contracts are unchanged.
- (2026-12-05) Render bold, italic, and combined emphasis with the approved
  bundled Lato faces in the AceGUI preview. Add bounded UTF-8 wrapping, native
  link buttons, missing-font notices, and package fingerprint checks. Underline
  and strike-through remain explicitly unsupported; Retail visual checks remain
  pending.
- (2026-12-05) Render inline formatting across paragraph lines without exposing
  its delimiters, and apply heading and list markers at line starts. Multiline
  toolbar selections are formatted per line; saved source remains unchanged by
  previewing. SimpleHTML style fallback and Retail verification remain necessary.
- (2026-12-05) Keep style warnings outside preview content, suppress empty
  formatting placeholders, render validated nested colors, and restore editor
  focus after toolbar actions. Source storage is unchanged; in-client color,
  formatting, and selection verification remains pending.
- (2026-12-04) Separate source input and preview with visible borders, wrap
  toolbar buttons to the available width, and reserve enough height for both.
  Initialize SimpleHTML fonts and document roots so previews can display, and
  add an explicit preview refresh button. No storage or callback contract change;
  post-fix Retail confirmation remains pending.
- Initial standalone LibStub library with bounded Markdown-derived parsing,
  source editing, safe SimpleHTML preview, and AceGUI editor/viewer widgets.
- Added English/French labels, input and rendering limits, validated portable
  game references, diagnostics, and pooled-widget cleanup.
- Initial Dibs consumer integration uses existing season descriptions and
  raid-rule fields; it adds no persistence, synchronization, or authorization
  behavior.
