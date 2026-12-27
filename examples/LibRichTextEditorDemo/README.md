# LibRichTextEditor demo addon

This example demonstrates `RichTextEditor` and `RichTextViewer` without loading
RCLootCouncil_Dibs. It requires a shared provider for LibStub and AceGUI-3.0
(normally supplied by Ace3 or another addon embedding those libraries).

## Install locally

1. From the repository root, run
   `.\scripts\Build-RichTextEditorDemo.ps1`.
2. Copy the generated `dist\LibRichTextEditorDemo` folder into
   `World of Warcraft\_retail_\Interface\AddOns\`.
3. Ensure a LibStub/AceGUI-3.0 provider is installed and loaded.
4. Enable **LibRichTextEditor Demo** and enter `/rtedemo`.

The demo edits Markdown source, updates a separate safe preview, can reset the
example, and demonstrates rejected oversized input. It deliberately does not
save to SavedVariables or open external links.

The builder refuses to overwrite an existing destination and writes only under
the repository's ignored `dist\` directory. It verifies the approved Lato font
hashes and includes their SIL OFL license and provenance record. The output
contains the first-party library and demo only; it does not copy Ace3, LibStub,
or other third-party code.

See the library [`API.md`](../../src/LibRichTextEditor-1.0/API.md),
[`README.md`](../../src/LibRichTextEditor-1.0/README.md), and format contract
for API and limitation details.
