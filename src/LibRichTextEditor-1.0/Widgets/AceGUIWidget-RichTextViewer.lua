local LibStub = _G.LibStub
local lib = type(LibStub) == "table" and type(LibStub.GetLibrary) == "function"
  and LibStub:GetLibrary("LibRichTextEditor-1.0", true)
if not lib or lib._loadingMinor ~= 2 or not lib.WidgetSupport then return end

local AceGUI = type(LibStub) == "table" and type(LibStub.GetLibrary) == "function"
  and LibStub:GetLibrary("AceGUI-3.0", true)
if not AceGUI then return end

local Type, Version = "RichTextViewer", 2
if (AceGUI:GetWidgetVersion(Type) or 0) >= Version then return end

local Support = lib.WidgetSupport

local function showDiagnostic(widget, code, suffix)
  local message = lib:GetLocale(code or "RENDER_FAILED")
  if message == code then message = lib:GetLocale("RENDER_FAILED") end
  if suffix and suffix ~= "" then message = message .. " " .. suffix end
  Support.SetText(widget.notice, message)
  if widget.notice.Show then widget.notice:Show() end
end

local function setPreview(widget)
  local source, renderSource = widget.source, widget.source
  local diagnostics = {}
  local _, valid = lib.Document.CountCharacters(renderSource)
  if not valid then
    renderSource = lib.Document.ReplaceInvalidUtf8(renderSource)
    diagnostics[1] = { code = "INVALID_UTF8", offset = 0 }
  end
  local result, code = lib.Renderer.Render(renderSource, { maxCharacters = widget.maxCharacters })
  if result then
    local width = widget.scrollFrame and widget.scrollFrame.GetWidth
      and widget.scrollFrame:GetWidth() or widget.width or 500
    local renderedHeight, renderCode, fontUnavailable = Support.RenderDocument(widget.html, result,
      math.max(1, width - 8), {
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
      Support.ClearDocument(widget.html)
      widget.renderResult = nil
      widget.html._richTextMarkup = nil
      widget.validationErrors = { { code = renderCode or "RENDER_FAILED", offset = 0 } }
      showDiagnostic(widget, renderCode or "RENDER_FAILED")
      Support.Fire(widget, "OnValidationError", renderCode or "RENDER_FAILED", 0)
      return source
    end
    widget.renderResult = result
    widget.html._richTextMarkup = result.markup
    widget.html:SetHeight(renderedHeight)
    widget.validationErrors = diagnostics
    for _, diagnostic in ipairs(result.diagnostics or {}) do
      if #widget.validationErrors < lib.MAX_DIAGNOSTICS then
        widget.validationErrors[#widget.validationErrors + 1] =
          { code = diagnostic.code, offset = diagnostic.offset }
      end
    end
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
      Support.SetText(widget.notice, suffix)
      if widget.notice.Show then widget.notice:Show() end
    elseif widget.notice.Hide then
      widget.notice:Hide()
    end
  else
    widget.validationErrors = { { code = code or "RENDER_FAILED", offset = 0 } }
    widget.renderResult = nil
    widget.html._richTextMarkup = nil
    Support.ClearDocument(widget.html)
    showDiagnostic(widget, code or "RENDER_FAILED")
    Support.Fire(widget, "OnValidationError", code or "RENDER_FAILED", 0)
  end
  return source
end

local methods = {
  OnAcquire = function(self)
    self.source, self.disabled, self.maxCharacters, self.format = "", false, lib.MAX_CHARACTERS, "markdown"
    self.validationErrors, self.renderResult = {}, nil
    self:SetWidth(500)
    self:SetHeight(220)
    self:SetText("")
  end,

  OnRelease = function(self)
    if self.html then Support.ClearDocument(self.html) end
    self.source, self.disabled, self.maxCharacters, self.format = nil, nil, nil, nil
    if self.html then self.html._richTextMarkup = nil end
    self.validationErrors, self.renderResult = {}, nil
    self.events = {}
  end,

  OnWidthSet = function(self, width)
    width = width or self.frame:GetWidth()
    Support.SetSize(self.scrollFrame, width, math.max(1, self.frame:GetHeight() - 48))
    Support.SetSize(self.html, width, self.html._richTextHeight or 1)
    setPreview(self)
  end,

  OnHeightSet = function(self, height)
    Support.SetSize(self.scrollFrame, self.frame:GetWidth(), math.max(1, (height or self.frame:GetHeight()) - 48))
    setPreview(self)
  end,

  SetText = function(self, source)
    if type(source) ~= "string" then return false, "INVALID_TYPE" end
    self.source = source
    setPreview(self)
    return true
  end,

  GetText = function(self) return self.source or "" end,

  SetReadOnly = function(self, enabled)
    if enabled == true then return true end
    return false, "READ_ONLY"
  end,

  SetDisabled = function(self, enabled)
    self.disabled = enabled == true
    if self.frame and self.frame.SetAlpha then self.frame:SetAlpha(self.disabled and 0.65 or 1) end
    return true
  end,

  SetFormat = function(self, format)
    if format ~= "markdown" then return false, "UNSUPPORTED_FORMAT" end
    self.format = format
    return true
  end,

  SetMaxLetters = function(self, count)
    count = tonumber(count)
    if not count or count < 0 or count ~= math.floor(count) or count > lib.MAX_CHARACTERS then
      return false, "INVALID_LIMIT"
    end
    self.maxCharacters = count
    setPreview(self)
    return true
  end,

  GetValidationErrors = function(self)
    local result = {}
    for _, error in ipairs(self.validationErrors or {}) do
      result[#result + 1] = { code = error.code, offset = error.offset }
    end
    return result
  end,
}

local function Constructor()
  local frame = Support.MakeFrame("Frame", _G.UIParent)
  local scrollFrame = Support.MakeFrame("ScrollFrame", frame, "UIPanelScrollFrameTemplate")
  local html = Support.MakeRichTextFrame(scrollFrame)
  if not frame or not scrollFrame or not html then return nil end
  local title = frame.CreateFontString and frame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  local notice = frame.CreateFontString and frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  Support.SetText(title, lib:GetLocale("VIEWER_TITLE"))
  Support.Anchor(title, "TOPLEFT", frame, "TOPLEFT", 0, 0)
  Support.Anchor(scrollFrame, "TOPLEFT", frame, "TOPLEFT", 0, -24)
  Support.Anchor(scrollFrame, "BOTTOMRIGHT", frame, "BOTTOMRIGHT", -4, 24)
  Support.Anchor(html, "TOPLEFT", scrollFrame, "TOPLEFT", 0, 0)
  if scrollFrame.SetScrollChild then scrollFrame:SetScrollChild(html) end
  Support.Anchor(notice, "BOTTOMLEFT", frame, "BOTTOMLEFT", 0, 0)
  local widget = { type = Type, frame = frame, scrollFrame = scrollFrame, html = html, notice = notice, title = title }
  for name, method in pairs(methods) do widget[name] = method end
  Support.SetScript(frame, "OnSizeChanged", function() setPreview(widget) end)
  return AceGUI:RegisterAsWidget(widget)
end

Support.Register(Type, Constructor, Version)
