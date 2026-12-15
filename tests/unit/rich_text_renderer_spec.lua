local libraryLoader = require("helpers.rich_text_library")

describe("LibRichTextEditor renderer", function()
  local lib, gui
  before_each(function() lib, gui = libraryLoader.load() end)

  local function hasFont(frame, filename)
    for _, region in pairs(frame._richTextRegions or {}) do
      if region.fontFile and region.fontFile:sub(-#filename) == filename then return true end
    end
    for _, button in pairs(frame._richTextButtons or {}) do
      local region = button._richTextText
      if region and region.fontFile and region.fontFile:sub(-#filename) == filename then return true end
    end
    return false
  end

  it("renders nested list markers with a left margin and hanging indent", function()
    local parsed = assert_not_nil(lib.Parser.Parse("- a\n  - b\n\t\t- c\n      1. d"))
    assert_equal(0, parsed.blocks[1].level)
    assert_equal(1, parsed.blocks[2].level)
    assert_equal(2, parsed.blocks[3].level)
    assert_equal(2, parsed.blocks[4].level)
    local result = assert_not_nil(lib.Renderer.Render("- a\n  - b\n    - c"))
    assert_equal("• a\n  – b\n    · c", result.plainText)

    local viewer = assert_not_nil(gui:Create("RichTextViewer"))
    viewer:SetWidth(160)
    assert_true(viewer:SetText("- alpha bravo charlie delta echo foxtrot golf\n  - nested"))
    local first, nested, wrapped = nil, nil, {}
    for _, region in pairs(viewer.html._richTextRegions) do
      if region.shown and region.point then
        local text, x = region:GetText(), region.point[4]
        if text:find("^• ") then first = x
        elseif text:find("^– ") then nested = x
        elseif text:find("%a") then wrapped[#wrapped + 1] = x end
      end
    end
    assert_equal(12, first)
    assert_equal(30, nested)
    assert_true(#wrapped > 0)
    for _, x in ipairs(wrapped) do assert_equal(26, x) end
  end)

  it("numbers ordered lists sequentially and builds nested number paths", function()
    local source = "1. First\n1. Second\n  1. Child one\n  1. Child two\n1. Third"
    local result = assert_not_nil(lib.Renderer.Render(source))
    assert_equal("1. First\n2. Second\n  2.1 Child one\n  2.2 Child two\n3. Third", result.plainText)
    assert_not_nil(result.markup:find("<p>  2.1 Child one</p>", 1, true))
    local parsed = assert_not_nil(lib.Parser.Parse(source))
    assert_equal(source, parsed.source)
    assert_equal(1, result.blocks[2].number)
    assert_equal("2", result.blocks[2].displayNumber)

    local reset = assert_not_nil(lib.Renderer.Render("1. First\n\nText\n1. Restart\n- bullet\n1. Restart again"))
    assert_equal("1. First\nText\n1. Restart\n• bullet\n1. Restart again", reset.plainText)

    local viewer = assert_not_nil(gui:Create("RichTextViewer"))
    assert_true(viewer:SetText(source))
    local visible = {}
    for _, region in pairs(viewer.html._richTextRegions) do
      if region.shown then visible[#visible + 1] = region:GetText() end
    end
    assert_not_nil(table.concat(visible):find("2.1 Child one", 1, true))
  end)

  it("renders supported blocks and visibly identifies inline-style fallback", function()
    local result = assert_not_nil(lib.Renderer.Render("# Raid\n\n**Bring food**\n- Items"))
    assert_not_nil(result.markup:find("<h1>Raid</h1>", 1, true))
    assert_not_nil(result.markup:find("Bring food", 1, true))
    assert_true(result.hasRichStyles)
    assert_true(result.inlineFallback)
    assert_false(result.unsupportedInlineFallback)
    assert_nil(result.markup:find(lib:GetLocale("INLINE_STYLE_FALLBACK"), 1, true))
    assert_not_nil(result.markup:find("• Items", 1, true))
  end)

  it("renders multiline strong and combined emphasis without leaking delimiters", function()
    for _, delimiter in ipairs({ "**", "***" }) do
      local source = delimiter .. "\ntest test\ntest\ntest\n" .. delimiter
      local result = assert_not_nil(lib.Renderer.Render(source))
      assert_equal("\ntest test\ntest\ntest\n", result.plainText)
      assert_true(result.hasRichStyles)
      assert_true(result.inlineFallback)
      assert_false(result.unsupportedInlineFallback)
      assert_nil(result.markup:find(delimiter, 1, true))
      assert_not_nil(result.markup:find("test test<br/>test<br/>test", 1, true))
    end
  end)

  it("keeps paragraph breaks and block formatting separate from multiline text", function()
    local result = assert_not_nil(lib.Renderer.Render("first\nsecond\n\n# title\n- item"))
    assert_equal("first\nsecond\ntitle\n• item", result.plainText)
    assert_not_nil(result.markup:find("<p>first<br/>second</p>", 1, true))
    assert_not_nil(result.markup:find("<h1>title</h1>", 1, true))
    assert_not_nil(result.markup:find("<p>• item</p>", 1, true))
  end)

  it("preserves escaped closers, neighboring text, and CRLF inside a formatted paragraph", function()
    local source = "before **first \\** literal\r\nsecond** after"
    local result = assert_not_nil(lib.Renderer.Render(source))
    assert_equal("before first ** literal\nsecond after", result.plainText)
    assert_not_nil(result.markup:find("first ** literal<br/>second", 1, true))
    assert_true(result.hasRichStyles)
    assert_true(result.inlineFallback)
    assert_false(result.unsupportedInlineFallback)
  end)

  it("does not consume unclosed delimiters or cross block boundaries", function()
    local source = "**first\nsecond\n\n# title\n- item **"
    local result = assert_not_nil(lib.Renderer.Render(source))
    assert_equal("**first\nsecond\ntitle\n• item **", result.plainText)
    assert_false(result.inlineFallback)
    assert_false(result.unsupportedInlineFallback)
  end)

  it("keeps empty toolbar placeholders out of the preview without a style warning", function()
    local result = assert_not_nil(lib.Renderer.Render("TEST[[color=#FFFFFF|]] ____"))
    assert_equal("TEST ", result.plainText)
    assert_false(result.inlineFallback)
    assert_nil(result.markup:find("____", 1, true))
    assert_not_nil(assert_not_nil(lib.Renderer.Render("unfinished __text")).plainText:find("__text", 1, true))
  end)

  it("renders validated colors without allowing injected WoW markup", function()
    local result = assert_not_nil(lib.Renderer.Render(
      "[[color=#FF2200|Red |Hitem:1|hX|h and [[color=#00FF00|green]] again]]"))
    assert_equal("Red |Hitem:1|hX|h and green again", result.plainText)
    assert_not_nil(result.markup:find("|cffff2200", 1, true))
    assert_not_nil(result.markup:find("|cff00ff00", 1, true))
    assert_not_nil(result.markup:find("||Hitem:1||hX||h", 1, true))
    assert_not_nil(result.markup:find("|r|cffff2200 again|r", 1, true))
    assert_false(result.inlineFallback)
  end)

  it("accepts the escaped color separator returned by WoW edit boxes", function()
    local result = assert_not_nil(lib.Renderer.Render("[[color=#FF8000||orange]] and [[color=#00FF00||a [[color=#0000FF||b]]]]"))
    assert_equal("orange and a b", result.plainText)
    assert_not_nil(result.markup:find("|cffff8000orange|r", 1, true))
    assert_not_nil(result.markup:find("|cff0000ffb|r", 1, true))
  end)

  it("preserves escaped delimiters and malformed colors as inert text", function()
    local source = "A \\*literal\\* [[color=#GG2200|bad]] [[color=#ABCDEF|unfinished"
    local result = assert_not_nil(lib.Renderer.Render(source))
    assert_equal("A *literal* [[color=#GG2200|bad]] [[color=#ABCDEF|unfinished", result.plainText)
    assert_nil(result.markup:find("|cff", 1, true))
    local escaped = assert_not_nil(lib.Renderer.Render("[[color=#AA00AA|x\\]y]]"))
    assert_equal("x]y", escaped.plainText)
    assert_not_nil(escaped.markup:find("|cffaa00aax]y|r", 1, true))
  end)

  it("renders only generated hrefs for validated native references", function()
    local result = assert_not_nil(lib.Renderer.Render("[item](wow:item:123) [url](https://example.com)"))
    assert_not_nil(result.markup:find('href="dibs:item:123"', 1, true))
    assert_not_nil(result.markup:find("https://example.com", 1, true))
    assert_nil(result.markup:find('href="https://', 1, true))
  end)

  it("never passes user-authored tag attributes into the output", function()
    local result = assert_not_nil(lib.Renderer.Render('<a href="javascript:bad()">label</a>'))
    assert_nil(result.markup:find('<a href="javascript:bad()">', 1, true))
    assert_not_nil(result.markup:find("&lt;a href=", 1, true))
  end)

  it("uses the bundled regular, bold, italic, and combined font faces", function()
    local viewer = assert_not_nil(gui:Create("RichTextViewer"))
    assert_true(viewer:SetText("plain **bold** *italic* ***bold italic***"))
    assert_true(hasFont(viewer.html, "Lato-Regular.ttf"))
    assert_true(hasFont(viewer.html, "Lato-Bold.ttf"))
    assert_true(hasFont(viewer.html, "Lato-Italic.ttf"))
    assert_true(hasFont(viewer.html, "Lato-BoldItalic.ttf"))
    assert_false(viewer.notice.shown)
  end)

  it("wraps long words at UTF-8 code-point boundaries without losing text", function()
    local viewer = assert_not_nil(gui:Create("RichTextViewer"))
    viewer:SetWidth(22)
    local source = "é🙂é🙂é"
    assert_true(viewer:SetText(source))
    local output, linePositions = {}, {}
    for _, region in ipairs(viewer.html._richTextRegions) do
      if region:GetText() ~= "" then
        output[#output + 1] = region:GetText()
        linePositions[region.point[5]] = true
        local _, valid = lib.Document.CountCharacters(region:GetText())
        assert_true(valid)
        assert_true(region.width <= 14)
      end
    end
    assert_equal(source, table.concat(output))
    assert_equal(5, lib.Document.CountCharacters(table.concat(output)))
    local lineCount = 0
    for _ in pairs(linePositions) do lineCount = lineCount + 1 end
    assert_true(lineCount >= 3)
  end)

  it("surfaces missing font faces and falls back to the regular bundled face", function()
    local viewer = assert_not_nil(gui:Create("RichTextViewer"))
    lib.fonts.bold = "missing"
    assert_true(viewer:SetText("**bold**"))
    assert_true(viewer.notice.shown)
    assert_equal(lib:GetLocale("FONT_LOAD_FAILED"), viewer.notice:GetText())
    assert_true(hasFont(viewer.html, "Lato-Regular.ttf"))
  end)

  it("routes validated native link events through pooled buttons", function()
    local viewer = assert_not_nil(gui:Create("RichTextViewer"))
    local events = {}
    viewer:SetCallback("OnLinkEnter", function(_, _, kind, identifier)
      events[#events + 1] = { "enter", kind, identifier }
    end)
    viewer:SetCallback("OnLinkClick", function(_, _, kind, identifier)
      events[#events + 1] = { "click", kind, identifier }
    end)
    viewer:SetCallback("OnLinkLeave", function()
      events[#events + 1] = { "leave" }
    end)
    assert_true(viewer:SetText("[Loot](wow:item:42)"))
    local button = assert_not_nil(viewer.html._richTextButtons[1])
    button:RunScript("OnEnter")
    button:Click()
    button:RunScript("OnLeave")
    assert_equal("enter", events[1][1])
    assert_equal("item", events[1][2])
    assert_equal("42", events[1][3])
    assert_equal("click", events[2][1])
    assert_equal("leave", events[3][1])
  end)

  it("escapes untrusted WoW escape sequences before FontString display", function()
    local viewer = assert_not_nil(gui:Create("RichTextViewer"))
    assert_true(viewer:SetText("|cffff0000red|r |Hitem:42|h[forged]|h |Tbad:32|t"))
    local rendered = {}
    for _, region in pairs(viewer.html._richTextRegions) do
      rendered[#rendered + 1] = region:GetText()
    end
    local text = table.concat(rendered)
    assert_not_nil(text:find("||cffff0000", 1, true))
    assert_not_nil(text:find("||Hitem:42", 1, true))
    assert_not_nil(text:find("||Tbad:32", 1, true))
  end)

  it("clears partial regions and reports a bounded segment-limit failure", function()
    local viewer = assert_not_nil(gui:Create("RichTextViewer"))
    lib.MAX_RENDER_RUNS = 1
    assert_true(viewer:SetText("a **b**"))
    assert_equal("RENDER_RUN_LIMIT", viewer:GetValidationErrors()[1].code)
    assert_equal(0, viewer.html._richTextHeight)
    for _, region in pairs(viewer.html._richTextRegions) do assert_false(region.shown) end
  end)

  it("renders a readable bounded plain-text preview when the document exceeds its limit", function()
    local viewer = assert_not_nil(gui:Create("RichTextViewer"))
    local source = string.rep("x", 100)
    assert_true(viewer:SetMaxLetters(10))
    assert_true(viewer:SetText(source))
    assert_equal(source, viewer:GetText())
    assert_true(viewer.notice.shown)
    assert_equal(lib:GetLocale("PREVIEW_LIMIT"), viewer.notice:GetText())
    local visible = {}
    for _, region in pairs(viewer.html._richTextRegions) do
      visible[#visible + 1] = region:GetText():gsub("||", "|")
    end
    assert_equal(source, table.concat(visible))
  end)
end)
