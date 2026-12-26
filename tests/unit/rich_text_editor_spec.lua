local libraryLoader = require("helpers.rich_text_library")

describe("LibRichTextEditor editor", function()
  local lib, gui
  before_each(function() lib, gui = libraryLoader.load() end)

  it("inserts and formats selected text while preserving UTF-8", function()
    local editor = assert_not_nil(gui:Create("RichTextEditor"))
    assert_true(editor:SetText("Aé🙂"))
    editor.editBox._richTextSelection = { 1, 2 }
    assert_true(editor:ApplyFormatting("bold"))
    assert_equal("A**é**🙂", editor:GetText())
    assert_equal(7, editor:GetCharacterCount())
    editor.editBox._richTextSelection = nil
    editor.editBox:SetCursorPosition(2)
    assert_true(editor:InsertText("!"))
    assert_equal("A*!*é**🙂", editor:GetText())
  end)

  it("rejects invalid or over-limit replacement without discarding the old value", function()
    local editor = assert_not_nil(gui:Create("RichTextEditor"))
    assert_true(editor:SetText("safe"))
    local ok, code = editor:SetText("bad\255text")
    assert_false(ok)
    assert_equal("INVALID_UTF8", code)
    assert_equal("safe", editor:GetText())
    assert_true(editor:SetMaxLetters(5))
    ok, code = editor:InsertText("🙂🙂")
    assert_false(ok)
    assert_equal("CHARACTER_LIMIT", code)
    assert_equal("safe", editor:GetText())
  end)

  it("supports bounded undo and redo snapshots", function()
    local editor = assert_not_nil(gui:Create("RichTextEditor"))
    assert_true(editor:SetText("one"))
    editor.editBox:SetCursorPosition(3)
    assert_true(editor:InsertText(" two"))
    assert_equal("one two", editor:GetText())
    assert_true(editor:Undo())
    assert_equal("one", editor:GetText())
    assert_true(editor:Redo())
    assert_equal("one two", editor:GetText())
  end)

  it("keeps viewer and disabled state distinct from read-only state", function()
    local editor = assert_not_nil(gui:Create("RichTextEditor"))
    editor:SetReadOnly(true)
    assert_false(editor:InsertText("no"))
    assert_true(editor:SetDisabled(true))
    assert_true(editor:SetDisabled(false))
    assert_true(editor.readOnly)
    assert_false(editor.editBox.keyboardEnabled)
  end)

  it("inserts valid empty formatting pairs at the caret", function()
    local editor = assert_not_nil(gui:Create("RichTextEditor"))
    assert_true(editor:SetText("ab"))
    editor.editBox:SetCursorPosition(1)
    assert_true(editor:ApplyFormatting("italic"))
    assert_equal("a**b", editor:GetText())
    assert_equal(2, editor.editBox.cursor)
  end)

  it("places heading and list markers at the beginning of the current line", function()
    local source, cursor = lib.Commands.ApplyFormatting("équipe\nsecond", "heading", 12, 12)
    assert_equal("équipe\n# second", source)
    assert_equal(14, cursor)
    local rendered = assert_not_nil(lib.Renderer.Render(source))
    assert_not_nil(rendered.markup:find("<h1>second</h1>", 1, true))
    assert_equal("- first\nsecond", lib.Commands.ApplyFormatting("first\nsecond", "bullet", 3, 3))
  end)

  it("formats only selected lines as blocks when the selection ends at a line boundary", function()
    local source = "alpha\nbravo\ncharlie"
    local formatted = lib.Commands.ApplyFormatting(source, "numbered", 2, 12)
    assert_equal("1. alpha\n1. bravo\ncharlie", formatted)
    assert_equal("# élan\r\n# deux\r\nfin",
      lib.Commands.ApplyFormatting("élan\r\ndeux\r\nfin", "heading", 2, 12))
  end)

  it("formats multiline selections one line at a time without leaking markers", function()
    local source = "first\n\nsecond"
    local formatted = lib.Commands.ApplyFormatting(source, "underline", 0, 13)
    assert_equal("__first__\n\n__second__", formatted)
    local rendered = assert_not_nil(lib.Renderer.Render(formatted))
    assert_equal("first\nsecond", rendered.plainText)
    assert_true(rendered.inlineFallback)
    assert_equal("é**lan**\r\n**de**ux", lib.Commands.ApplyFormatting("élan\r\ndeux", "bold", 1, 8))
  end)

  it("indents and outdents list lines with Tab and Shift+Tab up to three levels", function()
    local editor = assert_not_nil(gui:Create("RichTextEditor"))
    assert_true(editor:SetText("intro\n- item"))
    editor.editBox:SetCursorPosition(9)
    editor.editBox:RunScript("OnTabPressed")
    assert_equal("intro\n  - item", editor:GetText())
    assert_equal(11, editor.editBox.cursor)
    editor.editBox:RunScript("OnTabPressed")
    editor.editBox:RunScript("OnTabPressed")
    assert_equal("intro\n    - item", editor:GetText())
    _G.IsShiftKeyDown = function() return true end
    editor.editBox:RunScript("OnTabPressed")
    assert_equal("intro\n  - item", editor:GetText())
    assert_true(editor:Undo())
    assert_equal("intro\n    - item", editor:GetText())
    editor.editBox:SetCursorPosition(2)
    assert_false(editor:IndentList(1))
    assert_equal("  1. a\n\t\t2. b\nplain", (lib.Commands.IndentLines("1. a\n\t\t2. b\nplain", 0, 12, 1)))
  end)

  it("applies class and custom colors from the palette", function()
    _G.RAID_CLASS_COLORS = { MAGE = { colorStr = "ff3fc7eb" } }
    local editor = assert_not_nil(gui:Create("RichTextEditor"))
    assert_true(editor:SetText("hello"))
    editor.editBox:HighlightText(0, 5)
    assert_true(editor:OpenColorPalette())
    local palette = assert_not_nil(lib.WidgetSupport.colorPalette)
    assert_true(palette.shown)
    local mage
    for _, swatch in ipairs(palette.swatches) do
      if swatch.preset.key == "MAGE" then mage = swatch end
    end
    assert_equal(21, #palette.swatches)
    assert_equal("3FC7EB", assert_not_nil(mage).preset.color)
    mage:Click()
    assert_false(palette.shown)
    assert_equal("DIALOG", palette:GetFrameStrata())
    assert_equal("[[color=#3FC7EB|hello]]", editor:GetText())
    assert_equal("[[color=#00FF98|x]]", lib.Commands.ApplyFormatting("x", "color", 0, 1, "#00ff98"))
    local invalid, code = lib.Commands.ApplyFormatting("x", "color", 0, 1, "#GGGGGG")
    assert_nil(invalid)
    assert_equal("INVALID_COLOR", code)
    _G.RAID_CLASS_COLORS = nil
  end)

  it("makes the Blizzard custom color picker draggable", function()
    local previousPicker = _G.ColorPickerFrame
    local picker = { scripts = {} }
    local dragBar = { scripts = {} }
    function picker:SetMovable(value) self.movable = value end
    function picker:SetClampedToScreen(value) self.clampedToScreen = value end
    function picker:HookScript(name, callback) self.scripts[name] = callback end
    function picker:StartMoving() self.moving = true end
    function picker:StopMovingOrSizing() self.moving = false; self.stoppedMoving = true end
    function picker:SetupColorPickerAndShow(options) self.options = options end
    function dragBar:EnableMouse(value) self.mouseEnabled = value end
    function dragBar:RegisterForDrag(button) self.dragButton = button end
    function dragBar:HookScript(name, callback)
      local previous = self.scripts[name]
      if previous then
        self.scripts[name] = function(...)
          previous(...)
          callback(...)
        end
      else
        self.scripts[name] = callback
      end
    end
    dragBar.scripts.OnDragStart = function(self) self.templateDragStarted = true end
    picker.DragBar = dragBar
    _G.ColorPickerFrame = picker

    local editor = assert_not_nil(gui:Create("RichTextEditor"))
    assert_true(editor:OpenColorPalette())
    local palette = assert_not_nil(lib.WidgetSupport.colorPalette)
    palette.customButton:Click()

    assert_true(picker.movable)
    assert_true(picker.clampedToScreen)
    assert_true(dragBar.mouseEnabled)
    assert_equal("LeftButton", dragBar.dragButton)
    dragBar.scripts.OnDragStart(dragBar)
    assert_true(dragBar.templateDragStarted)
    assert_true(picker.moving)
    dragBar.scripts.OnDragStop(dragBar)
    assert_false(picker.moving)
    assert_true(picker.stoppedMoving)
    _G.ColorPickerFrame = previousPicker
  end)

  it("applies custom color at the captured selection or caret after focus moves", function()
    local previousPicker = _G.ColorPickerFrame
    local picker = { scripts = {}, color = { 0.2, 0.4, 0.6 } }
    local dragBar = { scripts = {} }
    function picker:SetMovable() end
    function picker:SetClampedToScreen() end
    function picker:HookScript(name, callback) self.scripts[name] = callback end
    function picker:StartMoving() end
    function picker:StopMovingOrSizing() end
    function picker:SetupColorPickerAndShow(options) self.options = options end
    function picker:GetColorRGB() return self.color[1], self.color[2], self.color[3] end
    function dragBar:EnableMouse() end
    function dragBar:RegisterForDrag() end
    function dragBar:HookScript(name, callback) self.scripts[name] = callback end
    picker.DragBar = dragBar
    _G.ColorPickerFrame = picker

    local function chooseCustomColor(editor)
      assert_true(editor:OpenColorPalette())
      local palette = assert_not_nil(lib.WidgetSupport.colorPalette)
      palette.customButton:Click()
      picker.options.swatchFunc()
      picker.scripts.OnHide()
    end

    local selectedEditor = assert_not_nil(gui:Create("RichTextEditor"))
    assert_true(selectedEditor:SetText("before selected after"))
    selectedEditor.editBox:SetCursorPosition(7)
    selectedEditor.editBox:RunScript("OnMouseDown")
    selectedEditor.editBox:SetCursorPosition(15)
    selectedEditor.editBox:HighlightText(7, 15)
    selectedEditor.editBox:RunScript("OnMouseUp")
    selectedEditor.editBox:HighlightText()
    selectedEditor.editBox._richTextSelection = nil
    selectedEditor.editBox:SetCursorPosition(21)
    chooseCustomColor(selectedEditor)
    assert_equal("before [[color=#336699|selected]] after", selectedEditor:GetText())

    local caretEditor = assert_not_nil(gui:Create("RichTextEditor"))
    assert_true(caretEditor:SetText("before after"))
    caretEditor.editBox:SetCursorPosition(6)
    caretEditor.editBox:RunScript("OnCursorChanged")
    caretEditor.editBox:SetCursorPosition(12)
    chooseCustomColor(caretEditor)
    assert_equal("before[[color=#336699|]] after", caretEditor:GetText())
    _G.ColorPickerFrame = previousPicker
  end)

  it("opens the color palette from the Color toolbar button", function()
    local editor = assert_not_nil(gui:Create("RichTextEditor"))
    assert_true(editor:SetText("text"))
    editor.editBox:HighlightText(0, 4)
    local colorButton = editor.buttons[5]
    colorButton:SetFrameLevel(60)
    colorButton:SetFrameStrata("DIALOG")
    _G.UIParent.GetWidth = function() return 800 end
    _G.UIParent.GetHeight = function() return 800 end
    colorButton.GetLeft = function() return 650 end
    colorButton.GetTop = function() return 100 end
    colorButton.GetBottom = function() return 78 end
    colorButton:Click()

    local palette = assert_not_nil(lib.WidgetSupport.colorPalette)
    assert_true(palette.shown)
    assert_equal("BOTTOMLEFT", palette.point[1])
    assert_equal(_G.UIParent, palette.point[2])
    assert_equal("BOTTOMLEFT", palette.point[3])
    assert_equal(568, palette.point[4])
    assert_equal(112, palette.point[5])
    assert_equal("TOOLTIP", palette:GetFrameStrata())
    assert_equal(61, palette:GetFrameLevel())

    colorButton.GetTop = function() return 780 end
    colorButton.GetBottom = function() return 758 end
    assert_true(editor:OpenColorPalette(colorButton))
    assert_equal(536, palette.point[5])

    local otherEditor = assert_not_nil(gui:Create("RichTextEditor"))
    assert_true(otherEditor:SetText("other"))
    otherEditor.editBox:HighlightText(0, 5)
    local otherColorButton = otherEditor.buttons[5]
    otherColorButton:SetFrameLevel(85)
    otherColorButton:SetFrameStrata("FULLSCREEN_DIALOG")
    otherColorButton.GetLeft = function() return 650 end
    otherColorButton.GetTop = function() return 780 end
    otherColorButton.GetBottom = function() return 758 end
    assert_true(otherEditor:OpenColorPalette(otherColorButton))
    assert_equal(_G.UIParent, palette.point[2])
    assert_equal("TOOLTIP", palette:GetFrameStrata())
    assert_equal(86, palette:GetFrameLevel())

    palette.swatches[1]:Click()
    assert_false(palette.shown)
    assert_equal("DIALOG", palette:GetFrameStrata())
    assert_equal("text", editor:GetText())
    assert_equal("[[color=#C41E3A|other]]", otherEditor:GetText())

    assert_true(editor:OpenColorPalette(colorButton))
    assert_equal("TOOLTIP", palette:GetFrameStrata())
    assert_equal(61, palette:GetFrameLevel())
    palette.closeButton:Click()
    assert_false(palette.shown)
    assert_equal("DIALOG", palette:GetFrameStrata())

    assert_true(editor:OpenColorPalette(colorButton))
    assert_equal("TOOLTIP", palette:GetFrameStrata())
    palette:Hide()
    assert_false(palette.shown)
    assert_equal("DIALOG", palette:GetFrameStrata())
  end)

  it("reports when the color palette cannot be created", function()
    local editor = assert_not_nil(gui:Create("RichTextEditor"))
    _G.CreateFrame = nil
    editor.buttons[5]:Click()
    assert_equal(lib:GetLocale("COLOR_PALETTE_UNAVAILABLE"), editor.previewNotice:GetText())
    assert_true(editor.previewNotice.shown)
  end)
end)
