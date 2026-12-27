local function read(path)
  if type(io.open) ~= "function" then return nil end
  local file, failure = io.open(path, "rb")
  assert_not_nil(file, failure or path)
  local content = file:read("*a")
  file:close()
  return content
end

describe("LibRichTextEditor package layout", function()
  it("contains the standalone demo, API, license, and every XML-loaded source", function()
    if type(io.open) ~= "function" then return end
    local root = os.getenv("RICH_TEXT_PACKAGE_ROOT") or "."
    local libraryRoot = root == "." and "src/LibRichTextEditor-1.0"
      or root .. "/LibRichTextEditor-1.0"
    local files = {
      libraryRoot .. "/LibRichTextEditor-1.0.lua",
      libraryRoot .. "/LibRichTextEditor-Finalize.lua",
      libraryRoot .. "/Core/Document.lua",
      libraryRoot .. "/Core/Parser.lua",
      libraryRoot .. "/Core/Serializer.lua",
      libraryRoot .. "/Core/Sanitizer.lua",
      libraryRoot .. "/Core/History.lua",
      libraryRoot .. "/Editor/Selection.lua",
      libraryRoot .. "/Editor/Commands.lua",
      libraryRoot .. "/Renderer/SimpleHTML.lua",
      libraryRoot .. "/Renderer/FontString.lua",
      libraryRoot .. "/Widgets/WidgetSupport.lua",
      libraryRoot .. "/Widgets/AceGUIWidget-RichTextEditor.lua",
      libraryRoot .. "/Widgets/AceGUIWidget-RichTextViewer.lua",
      libraryRoot .. "/Locales/enUS.lua",
      libraryRoot .. "/Locales/frFR.lua",
      libraryRoot .. "/LibRichTextEditor-1.0.xml",
      libraryRoot .. "/Fonts/Lato-Regular.ttf",
      libraryRoot .. "/Fonts/Lato-Bold.ttf",
      libraryRoot .. "/Fonts/Lato-Italic.ttf",
      libraryRoot .. "/Fonts/Lato-BoldItalic.ttf",
      libraryRoot .. "/Fonts/OFL.txt",
      libraryRoot .. "/Fonts/PROVENANCE.txt",
      libraryRoot .. "/README.md",
      libraryRoot .. "/API.md",
      libraryRoot .. "/LICENSE",
      libraryRoot .. "/CHANGELOG.md",
    }
    for _, path in ipairs(files) do read(path) end

    local tocPath = root == "." and "examples/LibRichTextEditorDemo/LibRichTextEditorDemo.toc"
      or root .. "/LibRichTextEditorDemo.toc"
    local demoPath = root == "." and "examples/LibRichTextEditorDemo/LibRichTextEditorDemo.lua"
      or root .. "/LibRichTextEditorDemo.lua"
    local toc, demo = read(tocPath), read(demoPath)
    assert_not_nil(toc:find("LibRichTextEditor-1.0/LibRichTextEditor-1.0.xml", 1, true))
    assert_not_nil(toc:find("LibRichTextEditorDemo.lua", 1, true))
    assert_not_nil(demo:find('libStub("AceGUI-3.0"', 1, true))
    assert_nil(demo:find("_G.Dibs", 1, true))
  end)
end)
