# Quickstart: LibRichTextEditor-1.0

## Prerequisites

- Windows PowerShell from the repository root.
- The repository's existing dependencies and Fengari runner.
- Retail client access only for the separately identified manual checks.

## Targeted automated validation

Build an isolated package under ignored `dist/`, then run all targeted suites
against the source and generated package:

```powershell
$packagePath = Join-Path (Join-Path $PWD 'dist') ('LibRichTextEditorDemo-validation-' + [guid]::NewGuid().ToString('N'))
.\scripts\Build-RichTextEditorDemo.ps1 -OutputPath $packagePath
$previousTestFiles = $env:DIBS_TEST_FILES
$previousPackageRoot = $env:RICH_TEXT_PACKAGE_ROOT
try {
    $env:RICH_TEXT_PACKAGE_ROOT = $packagePath
    $env:DIBS_TEST_FILES = 'tests\unit\rich_text_document_spec.lua;tests\unit\rich_text_editor_spec.lua;tests\unit\rich_text_sanitizer_spec.lua;tests\unit\rich_text_renderer_spec.lua;tests\unit\rich_text_links_spec.lua;tests\integration\rich_text_editor_widget_spec.lua;tests\integration\rich_text_widget_lifecycle_spec.lua;tests\integration\rich_text_dibs_integration_spec.lua;tests\integration\rich_text_package_spec.lua;tests\performance\rich_text_performance_spec.lua;tests\integration\seasonal_roster_completion_ui_spec.lua'
    npx.cmd --yes --package=fengari-node-cli fengari tests\run.lua
    if ($LASTEXITCODE -ne 0) { throw "Fengari failed (exit $LASTEXITCODE)." }
} finally {
    $env:DIBS_TEST_FILES = $previousTestFiles
    $env:RICH_TEXT_PACKAGE_ROOT = $previousPackageRoot
}
.\scripts\Test-DibsAddonFiles.ps1 -SourcePath .\src
git diff --check
```

Expected: all selected suites pass; the package spec checks the generated
standalone tree; parser fixtures reject or inertly display hostile inputs;
release/reacquire tests show no state leakage; Dibs tests show edits remain
local until the existing season save/publish boundary.

## Performance validation

The benchmark parses and lays out exactly 10,000 Unicode code points at maximum
nesting for 25 iterations and reports median, p95, runtime, processor (when available),
source bytes, and nesting depth. Its acceptance threshold is p95 at most 100 ms.
The benchmark result recorded here must come from the combined parser and
FontString layout path. **2026-12-09:** median 72.688 ms and p95 89.195 ms over
25 iterations (Lua 5.3); the run stayed below the 100 ms threshold. The prior
recorded run was median 52.484 ms and p95 69.163 ms (Lua 5.3; Intel64 Family 6
Model 183 Stepping 1, GenuineIntel). Fengari results are local-runtime evidence,
not a Retail performance result.

## Standalone demonstration

Install the demo and the documented Ace3/LibStub provider into an isolated test addon directory. The demo must load without RCLootCouncil_Dibs and expose editor/viewer creation, text set/get, formatting, read-only mode, invalid input handling, and release/reacquire.

## Manual Retail checks

**Status: Pending — these checks require the World of Warcraft Retail client.**

- Verify editor keyboard/mouse selection and formatting commands for ASCII, accented text, emoji, multiline selections, and IME input.
- Verify existing `**` and `***` delimiters spanning paragraph lines are hidden in the preview, and heading/list buttons affect the correct lines when the caret is mid-line. Confirm the separate unsupported-style notice remains visible.
- Verify ordered lists increment automatically, nested labels follow the parent
  path (for example `2.1`, `2.2`), and numbering restarts after a paragraph or
  list-type change. Confirm the Color button opens the palette visibly above the
  editor, beside the button, that it remains on-screen near each screen edge,
  and that selecting a swatch applies it.
- Close the palette with a swatch, its Close button, and Escape; confirm it
  returns to the normal `DIALOG` strata before opening it from another editor.
- Choose Custom and drag the Blizzard color picker by its title bar; verify it
  remains within the screen bounds.
- Choose a custom color with text selected, then with only a caret placed in the
  text; verify each choice is applied there rather than at the document end.
- Verify copy and paste through the target client's native EditBox behavior.
- Verify item/spell/quest/player hyperlink display, tooltips, copy-only URL behavior, and Shift-click insertion where implemented.
- Verify protected-frame behavior and that widgets remain usable or defer non-critical preview work appropriately in combat.
- Verify FontString font loading/fallback, source escaping, scrolling, resize behavior, and widget pooling at multiple UI scales.
- Verify French/English strings and the English fallback.
- Retest in a clean addon package without RCLootCouncil and with a newer LibStub/AceGUI provider present.

No Retail result may be inferred from Fengari, a Lua syntax check, or packaging validation.

## Advanced-feature viability assessment (FR-017)

| Feature | Initial decision | Evidence/status |
|---|---|---|
| Tables, checkboxes, block quotes, separators, and alignment | Not implemented | Outside the bounded initial grammar; no corresponding parser or renderer nodes. |
| Keyboard shortcuts and find/replace | Not implemented | Native text-editing behavior only; custom shortcuts/find/replace have no verified Retail interaction yet. |
| Fullscreen | Not implemented | No separate fullscreen shell or focus lifecycle. |
| Resizing | AceGUI width/height setters supported | Widget layout responds to dimensions; actual Retail scale and resize behavior remains unverified. |
| Configurable themes/toolbars | Toolbar show/hide only | No theme system or per-command toolbar configuration is exposed. |
| Import/export | Source get/set only | The owner can store or transport the plain text; no file picker or external format conversion is provided. |
| Deferred rendering | Not implemented | Rendering is synchronous and bounded by fixed byte, node, depth, and operation budgets. |
| WYSIWYG editing | Explicitly not viable for this implementation | The EditBox edits source and SimpleHTML has restricted inline styling; the separate preview is not WYSIWYG. |

Game references are limited to validated item, spell, quest, and name-realm
player identifiers plus copy-only HTTP(S) display. Textures, atlases, raid
markers, role icons, and class-color references remain unsupported pending an
allowlist design and separate Retail verification.
