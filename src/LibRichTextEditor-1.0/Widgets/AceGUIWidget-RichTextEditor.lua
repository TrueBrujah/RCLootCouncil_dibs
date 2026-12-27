local LibStub = _G.LibStub
local lib = type(LibStub) == "table" and type(LibStub.GetLibrary) == "function"
  and LibStub:GetLibrary("LibRichTextEditor-1.0", true)
if not lib or lib._loadingMinor ~= 2 or not lib.WidgetSupport then return end

local AceGUI = type(LibStub) == "table" and type(LibStub.GetLibrary) == "function"
  and LibStub:GetLibrary("AceGUI-3.0", true)
if not AceGUI then return end

local Type, Version = "RichTextEditor", 2
if (AceGUI:GetWidgetVersion(Type) or 0) >= Version then return end

local Support = lib.WidgetSupport
local layout

local function safeCall(object, method, ...)
  if object and type(object[method]) == "function" then
    local ok, result = pcall(object[method], object, ...)
    if ok then return result end
  end
end

local function cursorPosition(widget)
  local position = lib.Selection.GetCursor(widget.editBox, widget.source)
  return position or 0
end

local function colorApplyRange(widget)
  local selection = widget.selection
  if not selection then selection = lib.Selection.GetRange(widget.editBox, widget.source) end
  if selection then return { selection[1], selection[2] } end
  local cursor = widget.caretPosition
  if type(cursor) ~= "number" then cursor = cursorPosition(widget) end
  return { cursor, cursor }
end

local function updateCounter(widget)
  local count = lib.Document.CountCharacters(widget.source)
  Support.SetText(widget.counter, string.format(lib:GetLocale("CHARACTER_COUNT"),
    count or 0, widget.maxCharacters))
end

local function showDiagnostic(widget, code, suffix)
  local message = lib:GetLocale(code or "RENDER_FAILED")
  if message == code then message = lib:GetLocale("RENDER_FAILED") end
  if suffix and suffix ~= "" then message = message .. " " .. suffix end
  Support.SetText(widget.previewNotice, message)
  if widget.previewNotice.Show then widget.previewNotice:Show() end
end

local function renderPreview(widget)
  if not widget.previewEnabled then return end
  local result, code = lib.Renderer.Render(widget.source, { maxCharacters = widget.maxCharacters })
  if result then
    widget.renderResult = result
    local width = safeCall(widget.previewScroll, "GetWidth") or (widget.width or 500) - 32
    local renderedHeight, renderCode, fontUnavailable = Support.RenderDocument(widget.preview, result,
      math.max(1, width), {
        onLinkClick = function(kind, identifier)
          if not widget.disabled then Support.Fire(widget, "OnLinkClick", kind, identifier) end
        end,
        onLinkEnter = function(kind, identifier)
          if not widget.disabled then Support.Fire(widget, "OnLinkEnter", kind, identifier) end
        end,
        onLinkLeave = function()
          if not widget.disabled then Support.Fire(widget, "OnLinkLeave") end
        end,
      })
    if not renderedHeight then
      Support.ClearDocument(widget.preview)
      widget.renderedHeight = 0
      widget.renderResult = nil
      widget.preview._richTextMarkup = nil
      widget.validationErrors = { { code = renderCode or "RENDER_FAILED", offset = 0 } }
      showDiagnostic(widget, renderCode or "RENDER_FAILED")
      Support.Fire(widget, "OnValidationError", renderCode or "RENDER_FAILED", 0)
      layout(widget)
      return
    end
    widget.preview._richTextMarkup = result.markup
    widget.renderedHeight = renderedHeight
    widget.validationErrors = result.diagnostics or {}
    local notices = {}
    if result.unsupportedInlineFallback then
      notices[#notices + 1] = lib:GetLocale("INLINE_STYLE_FALLBACK")
    end
    if fontUnavailable then notices[#notices + 1] = lib:GetLocale("FONT_LOAD_FAILED") end
    local suffix = table.concat(notices, " ")
    if result.truncated then
      showDiagnostic(widget, "PREVIEW_LIMIT", suffix)
    elseif #widget.validationErrors > 0 then
      showDiagnostic(widget, widget.validationErrors[1].code, suffix)
      Support.Fire(widget, "OnValidationError", widget.validationErrors[1].code,
        widget.validationErrors[1].offset or 0)
    elseif suffix ~= "" then
      Support.SetText(widget.previewNotice, suffix)
      if widget.previewNotice.Show then widget.previewNotice:Show() end
    else
      if widget.previewNotice.Hide then widget.previewNotice:Hide() end
    end
  else
    widget.validationErrors = { { code = code or "RENDER_FAILED", offset = 0 } }
    Support.ClearDocument(widget.preview)
    showDiagnostic(widget, code or "RENDER_FAILED")
    Support.Fire(widget, "OnValidationError", code or "RENDER_FAILED", 0)
  end
  layout(widget)
end

local function refresh(widget)
  updateCounter(widget)
  renderPreview(widget)
end

local function setWidgetText(widget, source, resetHistory)
  local valid, result, offset = lib.Document.Validate(source, { maxCharacters = widget.maxCharacters })
  if not valid then
    local code = result
    widget.validationErrors = { { code = code, offset = offset or 0 } }
    showDiagnostic(widget, code)
    Support.Fire(widget, "OnValidationError", code, offset or 0)
    return false, code
  end
  widget.source = source
  if resetHistory then lib.History.Reset(widget.history) end
  widget._settingText = true
  safeCall(widget.editBox, "SetText", source)
  safeCall(widget.editBox, "SetCursorPosition", result)
  widget._settingText = false
  widget.selection, widget.selectionAnchor, widget.editBox._richTextSelection = nil, nil, nil
  widget.caretPosition = result
  refresh(widget)
  return true
end

local function applyInteractionState(widget)
  local enabled = not widget.disabled
  safeCall(widget.editBox, "SetEnabled", enabled)
  safeCall(widget.editBox, "EnableMouse", enabled)
  safeCall(widget.editBox, "EnableKeyboard", enabled and not widget.readOnly)
  if widget.frame and widget.frame.SetAlpha then widget.frame:SetAlpha(widget.disabled and 0.65 or 1) end
end

layout = function(widget)
  local frame = widget.frame
  if not frame or widget._layingOut then return end
  widget._layingOut = true
  local width = safeCall(frame, "GetWidth") or widget.width or 500
  local height = safeCall(frame, "GetHeight") or widget.height or 320
  width = math.max(240, width)
  local offset, row = 0, 0
  for _, button in ipairs(widget.buttons) do
    local buttonWidth = safeCall(button, "GetWidth") or 80
    if offset > 0 and offset + buttonWidth > width - 8 then offset, row = 0, row + 1 end
    if button.ClearAllPoints then button:ClearAllPoints() end
    Support.Anchor(button, "TOPLEFT", widget.toolbar, "TOPLEFT", offset, -26 * row)
    offset = offset + buttonWidth + 4
  end
  local toolbarHeight = widget.toolbarEnabled and (row + 1) * 26 or 0
  local sourceLabelTop = 20 + toolbarHeight + 8
  local sourceTop = sourceLabelTop + 18
  local previewSpace = widget.previewEnabled and (8 + 26 + 72) or 0
  local minimumHeight = sourceTop + 80 + previewSpace + 56
  height = math.max(minimumHeight, height)
  widget.height, frame.height = height, height
  if frame:GetHeight() ~= height then frame:SetHeight(height) end
  local extra = height - minimumHeight
  local editorHeight = 80 + (widget.previewEnabled and math.floor(extra / 2) or extra)
  Support.Anchor(widget.sourceLabel, "TOPLEFT", frame, "TOPLEFT", 0, -sourceLabelTop)
  Support.Anchor(widget.toolbar, "TOPLEFT", frame, "TOPLEFT", 0, -20)
  Support.SetSize(widget.toolbar, width - 8, toolbarHeight)
  Support.Anchor(widget.sourcePanel, "TOPLEFT", frame, "TOPLEFT", 0, -sourceTop)
  Support.SetSize(widget.sourcePanel, width, editorHeight)
  Support.Anchor(widget.scrollFrame, "TOPLEFT", widget.sourcePanel, "TOPLEFT", 6, -6)
  Support.SetSize(widget.scrollFrame, width - 32, editorHeight - 12)
  Support.SetSize(widget.editBox, width - 32, editorHeight - 12)
  local previewHeaderTop = sourceTop + editorHeight + 8
  local previewTop = previewHeaderTop + 26
  local previewHeight = height - previewTop - 56
  Support.Anchor(widget.previewLabel, "TOPLEFT", frame, "TOPLEFT", 0, -previewHeaderTop - 4)
  if widget.previewButton.ClearAllPoints then widget.previewButton:ClearAllPoints() end
  Support.Anchor(widget.previewButton, "TOPRIGHT", frame, "TOPRIGHT", 0, -previewHeaderTop)
  Support.Anchor(widget.previewPanel, "TOPLEFT", frame, "TOPLEFT", 0, -previewTop)
  Support.SetSize(widget.previewPanel, width, math.max(72, previewHeight))
  Support.Anchor(widget.previewScroll, "TOPLEFT", widget.previewPanel, "TOPLEFT", 6, -6)
  Support.SetSize(widget.previewScroll, width - 32, math.max(60, previewHeight - 12))
  if widget.preview.ClearAllPoints then widget.preview:ClearAllPoints() end
  Support.Anchor(widget.preview, "TOPLEFT", widget.previewScroll, "TOPLEFT", 0, 0)
  if widget.preview.SetWidth then widget.preview:SetWidth(width - 32) end
  local contentHeight = widget.renderedHeight or 0
  if widget.preview.SetHeight then widget.preview:SetHeight(math.max(60, contentHeight)) end
  if widget.previewNotice.SetWidth then widget.previewNotice:SetWidth(width) end
  Support.Anchor(widget.counter, "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 1)
  widget._layingOut = false
end

local function updateSelection(widget)
  local cursor = cursorPosition(widget)
  widget.caretPosition = cursor
  local first, last
  if type(widget.editBox.GetTextHighlight) == "function" then
    first, last = widget.editBox:GetTextHighlight()
  end
  if type(first) == "number" and type(last) == "number" and first ~= last then
    widget.selection = { math.min(first, last), math.max(first, last) }
    widget.editBox._richTextSelection = widget.selection
    return
  end
  local shift = type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown()
  if widget.selectionAnchor ~= nil and shift then
    if cursor ~= widget.selectionAnchor then
      widget.selection = { math.min(cursor, widget.selectionAnchor), math.max(cursor, widget.selectionAnchor) }
      widget.editBox._richTextSelection = widget.selection
    else
      widget.selection = nil
      widget.editBox._richTextSelection = nil
    end
  elseif widget.selectionAnchor == nil then
    widget.selection = nil
    widget.editBox._richTextSelection = nil
  end
end

local function onTextChanged(widget, userInput)
  if widget._settingText or userInput ~= true then return end
  local source = safeCall(widget.editBox, "GetText") or ""
  if widget.disabled or widget.readOnly then
    setWidgetText(widget, widget.source, false)
    return
  end
  local valid, code, offset = lib.Document.Validate(source, { maxCharacters = widget.maxCharacters })
  if not valid then
    widget.validationErrors = { { code = code, offset = offset or 0 } }
    setWidgetText(widget, widget.source, false)
    showDiagnostic(widget, code)
    Support.Fire(widget, "OnValidationError", code, offset or 0)
    return
  end
  if source == widget.source then return end
  lib.History.Record(widget.history, widget.source)
  widget.source = source
  widget.selection, widget.selectionAnchor, widget.editBox._richTextSelection = nil, nil, nil
  widget.caretPosition = cursorPosition(widget)
  refresh(widget)
  Support.Fire(widget, "OnTextChanged", source)
end

local function commitCommand(widget, nextSource, cursor)
  if not nextSource then return false, cursor end
  local valid, code = lib.Document.Validate(nextSource, { maxCharacters = widget.maxCharacters })
  if not valid then
    widget.validationErrors = { { code = code, offset = 0 } }
    showDiagnostic(widget, code)
    Support.Fire(widget, "OnValidationError", code, 0)
    return false, code
  end
  lib.History.Record(widget.history, widget.source)
  widget.source = nextSource
  widget._settingText = true
  safeCall(widget.editBox, "SetText", nextSource)
  safeCall(widget.editBox, "SetCursorPosition", cursor)
  widget._settingText = false
  widget.selection, widget.selectionAnchor, widget.editBox._richTextSelection = nil, nil, nil
  widget.caretPosition = cursor
  refresh(widget)
  Support.Fire(widget, "OnTextChanged", nextSource)
  return true
end

local function createToolbar(widget)
  local definitions = {
    { "BOLD", "bold", 54 }, { "ITALIC", "italic", 56 }, { "UNDERLINE", "underline", 76 },
    { "STRIKE", "strike", 66 }, { "COLOR", "color", 62 }, { "HEADING", "heading", 70 },
    { "BULLET_LIST", "bullet", 86 }, { "NUMBERED_LIST", "numbered", 94 },
    { "LINK", "link", 48 }, { "UNDO", "undo", 54 }, { "REDO", "redo", 54 },
  }
  local offset, row = 0, 0
  for _, definition in ipairs(definitions) do
    local action = definition[2]
    if offset + definition[3] > 490 then offset, row = 0, row + 1 end
    local button = Support.AddButton(widget.toolbar, lib:GetLocale(definition[1]), offset, -22 * row, definition[3], function(buttonFrame)
      local success
      if action == "undo" then success = widget:Undo()
      elseif action == "redo" then success = widget:Redo()
      elseif action == "color" then
        local opened, code = widget:OpenColorPalette(buttonFrame)
        if not opened and code == "COLOR_PALETTE_UNAVAILABLE" then showDiagnostic(widget, code) end
        return
      else success = widget:ApplyFormatting(action) end
      if success then safeCall(widget.editBox, "SetFocus") end
    end)
    if button then widget.buttons[#widget.buttons + 1] = button end
    offset = offset + definition[3] + 3
  end
end

local methods = {
  OnAcquire = function(self)
    self.source, self.readOnly, self.disabled = "", false, false
    self.maxCharacters, self.toolbarEnabled, self.previewEnabled = lib.MAX_CHARACTERS, true, true
    self.format, self.selection, self.selectionAnchor, self.caretPosition = "markdown", nil, nil, 0
    self.history, self.validationErrors, self.renderResult = lib.History.New(), {}, nil
    self._settingText = true
    safeCall(self.editBox, "SetText", "")
    self._settingText = false
    applyInteractionState(self)
    self:SetToolbarEnabled(true)
    self:SetPreviewEnabled(true)
    self:SetWidth(500)
    self:SetHeight(320)
    self:SetText("")
  end,

  OnRelease = function(self)
    Support.HideColorPalette(self.frame)
    if self.editBox then
      self.editBox._richTextSelection = nil
      safeCall(self.editBox, "SetText", "")
      safeCall(self.editBox, "ClearFocus")
    end
    if self.preview then
      Support.ClearDocument(self.preview)
      self.preview._richTextMarkup = nil
    end
    self.source, self.selection, self.selectionAnchor, self.caretPosition = nil, nil, nil, nil
    self.history, self.validationErrors, self.renderResult = nil, {}, nil
    self.renderedHeight = 0
    self.readOnly, self.disabled, self.toolbarEnabled, self.previewEnabled = nil, nil, nil, nil
    self.maxCharacters, self.format = nil, nil
    self.events = {}
  end,

  OnWidthSet = function(self) layout(self); renderPreview(self) end,
  OnHeightSet = function(self) layout(self) end,

  SetText = function(self, source)
    return setWidgetText(self, source, true)
  end,

  GetText = function(self) return self.source or "" end,

  SetReadOnly = function(self, enabled)
    self.readOnly = enabled == true
    applyInteractionState(self)
    return true
  end,

  SetDisabled = function(self, enabled)
    self.disabled = enabled == true
    applyInteractionState(self)
    return true
  end,

  SetMaxLetters = function(self, count)
    count = tonumber(count)
    if not count or count < 0 or count ~= math.floor(count) or count > lib.MAX_CHARACTERS then
      return false, "INVALID_LIMIT"
    end
    local current = lib.Document.CountCharacters(self.source)
    if current > count then return false, "LIMIT_BELOW_CONTENT" end
    self.maxCharacters = count
    refresh(self)
    return true
  end,

  GetCharacterCount = function(self)
    return lib.Document.CountCharacters(self.source)
  end,

  GetValidationErrors = function(self)
    local result = {}
    for _, error in ipairs(self.validationErrors or {}) do
      result[#result + 1] = { code = error.code, offset = error.offset }
    end
    return result
  end,

  SetToolbarEnabled = function(self, enabled)
    self.toolbarEnabled = enabled == true
    if self.toolbarEnabled then self.toolbar:Show() else self.toolbar:Hide() end
    layout(self)
    return true
  end,

  SetPreviewEnabled = function(self, enabled)
    self.previewEnabled = enabled == true
    if self.previewEnabled then
      self.preview:Show()
      self.previewPanel:Show()
      self.previewLabel:Show()
      self.previewButton:Show()
      renderPreview(self)
    else
      self.preview:Hide()
      self.previewPanel:Hide()
      self.previewLabel:Hide()
      self.previewButton:Hide()
      self.previewNotice:Hide()
      layout(self)
    end
    return true
  end,

  SetFormat = function(self, format)
    if format ~= "markdown" then return false, "UNSUPPORTED_FORMAT" end
    self.format = format
    return true
  end,

  InsertText = function(self, text)
    if self.disabled or self.readOnly then return false, "READ_ONLY" end
    if type(text) ~= "string" then return false, "INVALID_TYPE" end
    local selection = lib.Selection.GetRange(self.editBox, self.source)
    local first, last
    if selection then first, last = selection[1], selection[2] end
    if not first then
      first, last = cursorPosition(self), cursorPosition(self)
    end
    local nextSource, cursor = lib.Commands.InsertText(self.source, text, first, last)
    if not nextSource then return false, cursor end
    local valid, code = lib.Document.Validate(nextSource, { maxCharacters = self.maxCharacters })
    if not valid then
      self.validationErrors = { { code = code, offset = 0 } }
      showDiagnostic(self, code)
      Support.Fire(self, "OnValidationError", code, 0)
      return false, code
    end
    lib.History.Record(self.history, self.source)
    self.source = nextSource
    self._settingText = true
    safeCall(self.editBox, "SetText", nextSource)
    safeCall(self.editBox, "SetCursorPosition", cursor)
    self._settingText = false
    self.selection, self.selectionAnchor, self.editBox._richTextSelection = nil, nil, nil
    self.caretPosition = cursor
    refresh(self)
    Support.Fire(self, "OnTextChanged", nextSource)
    return true
  end,

  InsertItemLink = function(self, link)
    local portable, code = lib.Commands.ConvertGameLink(link, "item")
    if not portable then return false, code end
    return self:InsertText(portable)
  end,

  InsertSpellLink = function(self, link)
    local portable, code = lib.Commands.ConvertGameLink(link, "spell")
    if not portable then return false, code end
    return self:InsertText(portable)
  end,

  ApplyFormatting = function(self, format, option, range)
    if self.disabled or self.readOnly then return false, "READ_ONLY" end
    local first, last
    if type(range) == "table" then first, last = range[1], range[2] end
    if not first then
      local selection = lib.Selection.GetRange(self.editBox, self.source)
      if selection then first, last = selection[1], selection[2] end
    end
    if not first then first, last = cursorPosition(self), cursorPosition(self) end
    local nextSource, cursor = lib.Commands.ApplyFormatting(self.source, format, first, last, option)
    return commitCommand(self, nextSource, cursor)
  end,

  ApplyColor = function(self, color, range)
    return self:ApplyFormatting("color", color, range)
  end,

  IndentList = function(self, delta)
    if self.disabled or self.readOnly then return false, "READ_ONLY" end
    local selection = lib.Selection.GetRange(self.editBox, self.source)
    local first, last
    if selection then first, last = selection[1], selection[2] end
    if not first then first, last = cursorPosition(self), cursorPosition(self) end
    local nextSource, cursor = lib.Commands.IndentLines(self.source, first, last, delta)
    return commitCommand(self, nextSource, cursor)
  end,

  OpenColorPalette = function(self, anchor)
    if self.disabled or self.readOnly then return false, "READ_ONLY" end
    local range = colorApplyRange(self)
    local opened, code = Support.ShowColorPalette(self.frame, function(color)
      if self:ApplyColor(color, range) then safeCall(self.editBox, "SetFocus") end
    end, anchor)
    if not opened then return false, code or "COLOR_PALETTE_UNAVAILABLE" end
    return true
  end,

  Undo = function(self)
    local previous, code = lib.History.Undo(self.history, self.source)
    if not previous then return false, code end
    self.source = previous
    self._settingText = true
    safeCall(self.editBox, "SetText", previous)
    self._settingText = false
    self.selection, self.selectionAnchor, self.editBox._richTextSelection = nil, nil, nil
    self.caretPosition = cursorPosition(self)
    refresh(self)
    Support.Fire(self, "OnTextChanged", previous)
    return true
  end,

  Redo = function(self)
    local nextSource, code = lib.History.Redo(self.history, self.source)
    if not nextSource then return false, code end
    self.source = nextSource
    self._settingText = true
    safeCall(self.editBox, "SetText", nextSource)
    self._settingText = false
    self.selection, self.selectionAnchor, self.editBox._richTextSelection = nil, nil, nil
    self.caretPosition = cursorPosition(self)
    refresh(self)
    Support.Fire(self, "OnTextChanged", nextSource)
    return true
  end,

  Clear = function(self)
    if self.disabled or self.readOnly then return false, "READ_ONLY" end
    if self.source == "" then return true end
    lib.History.Record(self.history, self.source)
    self.source = ""
    self._settingText = true
    safeCall(self.editBox, "SetText", "")
    self._settingText = false
    self.selection, self.selectionAnchor, self.editBox._richTextSelection = nil, nil, nil
    self.caretPosition = 0
    refresh(self)
    Support.Fire(self, "OnTextChanged", "")
    return true
  end,
}

local function Constructor()
  local frame = Support.MakeFrame("Frame", _G.UIParent)
  local toolbar = Support.MakeFrame("Frame", frame)
  local sourcePanel = Support.MakePanel(frame)
  local scrollFrame = Support.MakeFrame("ScrollFrame", sourcePanel, "UIPanelScrollFrameTemplate")
  local editBox = Support.MakeFrame("EditBox", scrollFrame)
  local previewPanel = Support.MakePanel(frame)
  local previewScroll = Support.MakeFrame("ScrollFrame", previewPanel, "UIPanelScrollFrameTemplate")
  local preview = Support.MakeRichTextFrame(previewScroll)
  if not frame or not toolbar or not sourcePanel or not scrollFrame or not editBox
    or not previewPanel or not previewScroll or not preview then return nil end

  if editBox.SetMultiLine then editBox:SetMultiLine(true) end
  if editBox.SetAutoFocus then editBox:SetAutoFocus(false) end
  if editBox.SetFontObject and _G.ChatFontNormal then editBox:SetFontObject(_G.ChatFontNormal) end
  if editBox.SetTextInsets then editBox:SetTextInsets(4, 4, 4, 4) end
  if scrollFrame.SetScrollChild then scrollFrame:SetScrollChild(editBox) end
  if previewScroll.SetScrollChild then previewScroll:SetScrollChild(preview) end

  local title = frame.CreateFontString and frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  local sourceLabel = frame.CreateFontString and frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  local previewLabel = frame.CreateFontString and frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  local counter = frame.CreateFontString and frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  local previewNotice = frame.CreateFontString and frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  Support.SetText(title, lib:GetLocale("EDITOR_TITLE"))
  Support.SetText(sourceLabel, lib:GetLocale("SOURCE_LABEL"))
  Support.SetText(previewLabel, lib:GetLocale("PREVIEW"))
  Support.Anchor(title, "TOPLEFT", frame, "TOPLEFT", 0, 0)
  Support.Anchor(previewNotice, "BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 18)
  local widget = {
    type = Type, frame = frame, toolbar = toolbar, scrollFrame = scrollFrame, editBox = editBox,
    preview = preview, title = title, previewLabel = previewLabel, counter = counter,
    previewNotice = previewNotice, buttons = {}, sourceLabel = sourceLabel, sourcePanel = sourcePanel,
    previewPanel = previewPanel, previewScroll = previewScroll,
  }
  widget.previewButton = Support.AddButton(frame, lib:GetLocale("UPDATE_PREVIEW"), 0, 0, 150,
    function() if not widget.disabled then renderPreview(widget) end end)
  for name, method in pairs(methods) do widget[name] = method end
  createToolbar(widget)
  Support.SetScript(editBox, "OnTextChanged", function(_, userInput) onTextChanged(widget, userInput) end)
  Support.SetScript(editBox, "OnCursorChanged", function() updateSelection(widget) end)
  Support.SetScript(editBox, "OnMouseDown", function()
    local cursor = cursorPosition(widget)
    widget.caretPosition = cursor
    widget.selectionAnchor = cursor
    widget.selection, editBox._richTextSelection = nil, nil
  end)
  Support.SetScript(editBox, "OnMouseUp", function()
    local first, last = widget.selectionAnchor, cursorPosition(widget)
    widget.caretPosition = last
    if first and first ~= last then
      widget.selection = { math.min(first, last), math.max(first, last) }
      editBox._richTextSelection = widget.selection
    else
      widget.selection, editBox._richTextSelection = nil, nil
    end
    widget.selectionAnchor = nil
  end)
  Support.SetScript(editBox, "OnKeyDown", function(_, key)
    if key == "LSHIFT" or key == "RSHIFT" then
      widget.selectionAnchor = cursorPosition(widget)
    else
      widget.selectionAnchor = nil
      widget.selection, editBox._richTextSelection = nil, nil
    end
  end)
  Support.SetScript(editBox, "OnKeyUp", function(_, key)
    if key == "LSHIFT" or key == "RSHIFT" then
      updateSelection(widget)
      widget.selectionAnchor = nil
    end
  end)
  Support.SetScript(editBox, "OnTabPressed", function()
    local shift = type(_G.IsShiftKeyDown) == "function" and _G.IsShiftKeyDown()
    widget:IndentList(shift and -1 or 1)
  end)
  Support.SetScript(frame, "OnSizeChanged", function()
    if widget._layingOut then return end
    layout(widget)
    renderPreview(widget)
  end)
  for name, method in pairs(methods) do widget[name] = method end
  return AceGUI:RegisterAsWidget(widget)
end

Support.Register(Type, Constructor, Version)
