local libraryLoader = require("helpers.rich_text_library")

describe("LibRichTextEditor sanitizer", function()
  local lib
  before_each(function() lib = libraryLoader.load() end)

  it("keeps raw HTML and WoW escapes as inert text", function()
    local result = assert_not_nil(lib.Renderer.Render('<script>|cffff0000|Hitem:1|h[bad]|h|Tbad:32|t</script>'))
    assert_nil(result.markup:find("<script", 1, true))
    assert_not_nil(result.markup:find("&lt;script&gt;", 1, true))
    assert_not_nil(result.markup:find("||cffff", 1, true))
    local withoutEscapedPipes = result.markup:gsub("||", "")
    assert_nil(withoutEscapedPipes:find("|cffff", 1, true))
    assert_nil(withoutEscapedPipes:find("|Hitem:", 1, true))
    assert_nil(withoutEscapedPipes:find("|Tbad", 1, true))
  end)

  it("rejects executable, unknown, and malformed link schemes", function()
    local tree, diagnostics = lib.Sanitizer.Parse(
      "[bad](javascript:alert(1)) [ftp](ftp://example.org) [item](wow:item:0)")
    assert_not_nil(tree)
    assert_true(#diagnostics >= 2)
    local result = assert_not_nil(lib.Renderer.Render(tree.source))
    assert_nil(result.markup:find('href="javascript:', 1, true))
    assert_nil(result.markup:find('href="ftp:', 1, true))
    assert_nil(result.markup:find("wow:item:0", 1, true))
    assert_not_nil(result.markup:find("bad", 1, true))
  end)

  it("renders invalid UTF-8 through a replacement character without changing its source", function()
    local _, gui = libraryLoader.load()
    local viewer = assert_not_nil(gui:Create("RichTextViewer"))
    local source = "a\255b"
    assert_true(viewer:SetText(source))
    assert_equal(source, viewer:GetText())
    assert_equal("INVALID_UTF8", viewer:GetValidationErrors()[1].code)
    local rendered = {}
    for _, region in pairs(viewer.html._richTextRegions) do
      rendered[#rendered + 1] = region:GetText()
    end
    assert_not_nil(table.concat(rendered):find("\239\191\189", 1, true))
  end)

  it("returns bounded errors for oversized and excessively nested documents", function()
    local result = assert_not_nil(lib.Renderer.Render(string.rep("x", lib.MAX_BYTES + 1)))
    assert_true(result.truncated)
    local opener = "[[color=#FFFFFF|"
    local nested = string.rep(opener, lib.MAX_DEPTH + 3) .. "deep" .. string.rep("]]", lib.MAX_DEPTH + 3)
    local tree = assert_not_nil(lib.Sanitizer.Parse(nested))
    local found = false
    for _, diagnostic in ipairs(tree.diagnostics) do
      if diagnostic.code == "NESTING_LIMIT" then found = true end
    end
    assert_true(found, "expected nesting diagnostic, got " .. tostring(#tree.diagnostics))
  end)

  it("preserves text at the maximum supported nesting depth", function()
    local opener = "[[color=#FFFFFF|"
    local source = string.rep(opener, lib.MAX_DEPTH) .. "deep" .. string.rep("]]", lib.MAX_DEPTH)
    local result = assert_not_nil(lib.Renderer.Render(source))
    assert_equal("deep", result.plainText)
    for _, diagnostic in ipairs(result.diagnostics) do
      assert_true(diagnostic.code ~= "NESTING_LIMIT")
    end
  end)
end)
