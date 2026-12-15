local M = {}

local function makeRegion()
  local region = { text = "" }
  function region:SetText(value) self.text = tostring(value or "") end
  function region:GetText() return self.text end
  function region:SetPoint(...) self.point = { ... } end
  function region:SetAllPoints(target) self.allPoints = target end
  function region:SetWidth(value) self.width = value end
  function region:SetHeight(value) self.height = value end
  function region:SetSize(width, height) self.width, self.height = width, height end
  function region:Show() self.shown = true end
  function region:Hide() self.shown = false end
  function region:SetTextColor(...) self.color = { ... } end
  function region:SetFont(file, size, flags) self.fontFile, self.fontSize, self.fontFlags = file, size, flags; return file ~= "missing" end
  function region:SetFontObject(value) self.fontObject = value end
  function region:SetParent(value) self.parent = value end
  function region:ClearAllPoints() self.point = nil end
  function region:GetStringWidth() return #(self.text:gsub("[\128-\191]", "")) * 7 end
  function region:SetWordWrap(value) self.wordWrap = value end
  return region
end

local function makeFrame(kind, parent)
  local frame = {
    kind = kind,
    parent = parent,
    scripts = {},
    children = {},
    frameLevel = parent and parent.GetFrameLevel and parent:GetFrameLevel() + 1 or 1,
    frameStrata = parent and parent.GetFrameStrata and parent:GetFrameStrata() or "MEDIUM",
    width = 500,
    height = 320,
    text = "",
    enabled = true,
    shown = true,
  }
  function frame:SetScript(name, callback) self.scripts[name] = callback end
  function frame:RunScript(name, ...) if self.scripts[name] then return self.scripts[name](self, ...) end end
  function frame:SetPoint(...) self.point = { ... } end
  function frame:ClearAllPoints() self.point = nil end
  function frame:SetSize(width, height)
    assert(type(width) == "number" and type(height) == "number", "SetSize requires numeric dimensions")
    self.width, self.height = width, height
  end
  function frame:SetWidth(width) self.width = width end
  function frame:SetHeight(height) self.height = height end
  function frame:GetWidth() return self.width end
  function frame:GetHeight() return self.height end
  function frame:SetFrameLevel(level) self.frameLevel = level end
  function frame:GetFrameLevel() return self.frameLevel end
  function frame:SetFrameStrata(strata) self.frameStrata = strata end
  function frame:GetFrameStrata() return self.frameStrata end
  function frame:SetParent(value) self.parent = value end
  function frame:SetText(value)
    self.text = tostring(value or "")
    if self.kind == "SimpleHTML" then
      self.renderedText = self.fonts and self.fonts.p and self.text:match("^<html><body>.*</body></html>$")
        and self.text or ""
    end
  end
  function frame:GetText() return self.text end
  function frame:SetMultiLine(value) self.multiline = value end
  function frame:SetAutoFocus(value) self.autoFocus = value end
  function frame:SetFontObject(element, value)
    if self.kind == "SimpleHTML" then
      self.fonts = self.fonts or {}
      self.fonts[element] = value
    else
      self.font = element
    end
  end
  function frame:SetBackdrop(value) self.backdrop = value end
  function frame:SetBackdropColor(...) self.backdropColor = { ... } end
  function frame:SetBackdropBorderColor(...) self.borderColor = { ... } end
  function frame:SetTextInsets(...) self.insets = { ... } end
  function frame:SetCursorPosition(value) self.cursor = value end
  function frame:GetCursorPosition() return self.cursor or 0 end
  function frame:GetTextHighlight() return self.highlightStart, self.highlightEnd end
  function frame:HighlightText(first, last) self.highlightStart, self.highlightEnd = first, last end
  function frame:SetScrollChild(child) self.scrollChild = child end
  function frame:SetEnabled(value) self.enabled = value end
  function frame:EnableMouse(value) self.mouseEnabled = value end
  function frame:EnableKeyboard(value) self.keyboardEnabled = value end
  function frame:SetAlpha(value) self.alpha = value end
  function frame:Show() self.shown = true end
  function frame:Hide()
    local wasShown = self.shown
    self.shown = false
    if wasShown and self.scripts and self.scripts.OnHide then self.scripts.OnHide(self) end
  end
  function frame:SetTextColor() end
  function frame:SetMotionScriptsWhileDisabled() end
  function frame:GetFontString() self.fontString = self.fontString or makeRegion(); return self.fontString end
  function frame:CreateFontString()
    local region = makeRegion()
    region.parent = self
    return region
  end
  function frame:CreateTexture(_, layer)
    local texture = makeRegion()
    texture.parent, texture.layer = self, layer
    function texture:SetColorTexture(...) self.colorTexture = { ... } end
    return texture
  end
  function frame:SetHyperlinksEnabled(value) self.hyperlinksEnabled = value end
  function frame:ClearFocus() self.focused = false end
  function frame:SetFocus() self.focused = true end
  function frame:Insert(value)
    local offset = self.cursor or #self.text
    self.text = self.text:sub(1, offset) .. value .. self.text:sub(offset + 1)
    self.cursor = offset + #value
    self:RunScript("OnTextChanged", true)
  end
  function frame:Click()
    self:RunScript("OnClick")
  end
  return frame
end

local function makeAceGUI()
  local gui = { versions = {}, constructors = {}, released = {}, pools = {} }
  function gui:GetWidgetVersion(name) return self.versions[name] end
  function gui:RegisterWidgetType(name, constructor, version)
    if (self.versions[name] or 0) < version then
      self.versions[name], self.constructors[name] = version, constructor
    end
  end
  function gui:RegisterAsWidget(widget)
    widget.events = {}
    function widget:SetWidth(value) self.width = value; self.frame:SetWidth(value); if self.OnWidthSet then self:OnWidthSet(value) end end
    function widget:SetHeight(value) self.height = value; self.frame:SetHeight(value); if self.OnHeightSet then self:OnHeightSet(value) end end
    function widget:SetFullWidth(value) self.width = value and "fill" or nil end
    function widget:SetFullHeight(value) self.height = value and "fill" or nil end
    function widget:SetRelativeWidth(value) self.relWidth, self.width = value, "relative" end
    function widget:SetCallback(name, callback) self.events[name] = callback end
    function widget:Fire(name, ...)
      local callback = self.events[name]
      if callback then return callback(self, name, ...) end
      return false
    end
    function widget:Release() return gui:Release(self) end
    return widget
  end
  function gui:Create(name)
    local constructor = self.constructors[name]
    if not constructor then return nil end
    self.pools[name] = self.pools[name] or {}
    local widget = table.remove(self.pools[name]) or constructor()
    if widget and widget.OnAcquire then widget:OnAcquire() end
    if widget and widget.frame then widget.frame:Show() end
    return widget
  end
  function gui:Release(widget)
    if widget.OnRelease then widget:OnRelease() end
    widget.events = {}
    self.released[#self.released + 1] = widget
    if widget.frame then widget.frame:Hide() end
    self.pools[widget.type] = self.pools[widget.type] or {}
    self.pools[widget.type][#self.pools[widget.type] + 1] = widget
  end
  return gui
end

function M.load(options)
  options = options or {}
  _G.Dibs = nil
  _G.UIParent = {}
  _G.ChatFontNormal = {}
  _G.GetLocale = function() return options.locale or "enUS" end
  _G.IsShiftKeyDown = function() return false end
  _G.CreateFrame = function(kind, _, parent) return makeFrame(kind, parent) end

  local gui = makeAceGUI()
  local libraries = {}
  if options.withAceGUI ~= false then libraries["AceGUI-3.0"] = gui end
  local stub = { libs = libraries, minors = {} }
  if options.existingMinor then
    stub.minors["LibRichTextEditor-1.0"] = options.existingMinor
    libraries["LibRichTextEditor-1.0"] = options.existingLibrary or { MINOR = options.existingMinor }
  end
  function stub:NewLibrary(name, minor)
    if self.minors[name] and self.minors[name] >= minor then return nil end
    local previous = self.minors[name]
    self.minors[name] = minor
    self.libs[name] = self.libs[name] or {}
    return self.libs[name], previous
  end
  function stub:GetLibrary(name, silent)
    local library = self.libs[name]
    if library then return library end
    if not silent then error("unknown library: " .. tostring(name)) end
    return nil
  end
  setmetatable(stub, { __call = function(self, name, silent) return self:GetLibrary(name, silent) end })
  _G.LibStub = stub

  local files = {
    "src/LibRichTextEditor-1.0/LibRichTextEditor-1.0.lua",
    "src/LibRichTextEditor-1.0/Locales/enUS.lua",
    "src/LibRichTextEditor-1.0/Locales/frFR.lua",
    "src/LibRichTextEditor-1.0/Core/Document.lua",
    "src/LibRichTextEditor-1.0/Core/Parser.lua",
    "src/LibRichTextEditor-1.0/Core/Serializer.lua",
    "src/LibRichTextEditor-1.0/Core/Sanitizer.lua",
    "src/LibRichTextEditor-1.0/Core/History.lua",
    "src/LibRichTextEditor-1.0/Editor/Selection.lua",
    "src/LibRichTextEditor-1.0/Editor/Commands.lua",
    "src/LibRichTextEditor-1.0/Renderer/SimpleHTML.lua",
    "src/LibRichTextEditor-1.0/Renderer/FontString.lua",
    "src/LibRichTextEditor-1.0/Widgets/WidgetSupport.lua",
    "src/LibRichTextEditor-1.0/Widgets/AceGUIWidget-RichTextEditor.lua",
    "src/LibRichTextEditor-1.0/Widgets/AceGUIWidget-RichTextViewer.lua",
    "src/LibRichTextEditor-1.0/LibRichTextEditor-Finalize.lua",
  }
  for _, path in ipairs(files) do
    local chunk, failure = loadfile(path)
    if not chunk then error("failed loading " .. path .. ": " .. tostring(failure)) end
    chunk(options.addonName or "TestAddon")
  end
  return stub("LibRichTextEditor-1.0", true), gui, stub
end

return M
