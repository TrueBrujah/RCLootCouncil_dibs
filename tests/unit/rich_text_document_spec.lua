local libraryLoader = require("helpers.rich_text_library")

describe("LibRichTextEditor document", function()
  local lib
  before_each(function() lib = libraryLoader.load() end)

  it("preserves source exactly through set/get serialization", function()
    local source = "# Raid plan\r\n\nBring **food** and [[color=#aabbcc|potions]]."
    local document, code = lib.Document.New(source)
    assert_not_nil(document, code)
    assert_equal(source, lib.Serializer.Serialize(document))
    local parsed = assert_not_nil(lib.Parser.Parse(source))
    assert_equal(source, lib.Serializer.Serialize(parsed))
  end)

  it("counts multibyte code points without splitting UTF-8", function()
    local count, valid = lib.Document.CountCharacters("Aé🙂")
    assert_true(valid)
    assert_equal(3, count)
    local offset = lib.Document.ByteOffset("Aé🙂", 2)
    assert_equal(3, offset)
    assert_equal(2, lib.Document.CharacterOffset("Aé🙂", 3))
  end)

  it("rejects malformed UTF-8 and respects fixed byte and character limits", function()
    local ok, code = lib.Document.Validate("bad\255text")
    assert_false(ok)
    assert_equal("INVALID_UTF8", code)
    ok, code = lib.Document.Validate(string.rep("x", lib.MAX_BYTES + 1))
    assert_false(ok)
    assert_equal("DOCUMENT_TOO_LARGE", code)
    ok, code = lib.Document.Validate("🙂🙂", { maxCharacters = 1 })
    assert_false(ok)
    assert_equal("CHARACTER_LIMIT", code)
  end)

  it("replaces invalid bytes only for safe preview text", function()
    local safe, count, changed = lib.Document.ReplaceInvalidUtf8("a\255b")
    assert_true(changed > 0)
    assert_equal(3, count)
    assert_equal("a\239\191\189b", safe)
  end)

  it("preserves at least 990 of 1,000 deterministic UTF-8 fixtures", function()
    local _, gui = libraryLoader.load()
    local samples = {
      function(index) return "Plain raid note " .. index .. " — café 🙂" end,
      function(index) return "# Raid " .. index .. "\n\nBring **food " .. index .. "** and *water*." end,
      function(index) return "- Main " .. index .. "\n- Alt " .. index .. "\n\n__Potions__ ready." end,
      function(index) return "1. Check " .. index .. "\n2. Confirm [[color=#AABBCC|Équipement]] 🙂" end,
      function(index) return "[Item " .. index .. "](wow:item:275658) and [quest](wow:quest:42)." end,
    }
    local preserved = 0
    for index = 1, 1000 do
      local source = samples[(index - 1) % #samples + 1](index)
      local editor = assert_not_nil(gui:Create("RichTextEditor"))
      assert_true(editor:SetText(source))
      local text = editor:GetText()
      local parsed = assert_not_nil(lib.Parser.Parse(text))
      local serialized = lib.Serializer.Serialize(parsed)
      local reparsed = assert_not_nil(lib.Parser.Parse(serialized))
      if text == source and lib.Serializer.Serialize(reparsed) == source then preserved = preserved + 1 end
      editor:Release()
    end
    assert_true(preserved >= 990, string.format("exactly preserved %d of 1,000 fixtures", preserved))
  end)
end)
