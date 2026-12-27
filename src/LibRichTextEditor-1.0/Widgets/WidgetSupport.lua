local LibStub = _G.LibStub
local lib = type(LibStub) == "table" and type(LibStub.GetLibrary) == "function"
  and LibStub:GetLibrary("LibRichTextEditor-1.0", true)
if not lib or lib._loadingMinor ~= 2 then return end

local AceGUI = type(LibStub) == "table" and type(LibStub.GetLibrary) == "function"
  and LibStub:GetLibrary("AceGUI-3.0", true)
if not AceGUI then return end

local Support = {}
lib.WidgetSupport = Support

function Support.Register(widgetType, constructor, version)
  if not AceGUI or type(AceGUI.RegisterWidgetType) ~= "function" then return false end
  AceGUI:RegisterWidgetType(widgetType, constructor, version)
  return true
end

function Support.MakeFrame(kind, parent, template)
  if type(_G.CreateFrame) ~= "function" then return nil end
  local ok, frame = pcall(_G.CreateFrame, kind, nil, parent or _G.UIParent, template)
  if ok then return frame end
  return nil
end

function Support.SetScript(frame, name, callback)
  if frame and type(frame.SetScript) == "function" then frame:SetScript(name, callback) end
end

function Support.SetText(region, text)
  if region and type(region.SetText) == "function" then region:SetText(tostring(text or "")) end
end

function Support.MakeHTMLFrame(parent)
  local frame = Support.MakeFrame("SimpleHTML", parent)
  if not frame then return nil end
  if frame.SetFontObject then
    local normal = _G.ChatFontNormal or _G.GameFontNormal
    for _, definition in ipairs({
      { "p", normal }, { "h1", _G.GameFontNormalLarge or normal },
      { "h2", _G.GameFontNormal or normal }, { "h3", _G.GameFontNormalSmall or normal },
    }) do
      if definition[2] then frame:SetFontObject(definition[1], definition[2]) end
      if frame.SetTextColor then frame:SetTextColor(definition[1], 0.94, 0.96, 0.98, 1) end
    end
  end
  if frame.SetHyperlinksEnabled then frame:SetHyperlinksEnabled(true) end
  return frame
end

function Support.MakeRichTextFrame(parent)
  return Support.MakeFrame("Frame", parent)
end

function Support.RenderDocument(frame, result, width, callbacks)
  if not lib.FontStringRenderer then return nil, "RENDER_FAILED" end
  return lib.FontStringRenderer.Render(frame, result.blocks, width, callbacks)
end

function Support.ClearDocument(frame)
  if lib.FontStringRenderer then lib.FontStringRenderer.Clear(frame) end
end

function Support.SetHTML(frame, markup)
  Support.SetText(frame, "<html><body>" .. tostring(markup or "") .. "</body></html>")
end

function Support.MakePanel(parent)
  local panel = Support.MakeFrame("Frame", parent, "BackdropTemplate")
  if not panel then return nil end
  if panel.SetBackdrop then
    panel:SetBackdrop({
      bgFile = [[Interface\Tooltips\UI-Tooltip-Background]],
      edgeFile = [[Interface\Tooltips\UI-Tooltip-Border]], edgeSize = 8,
      insets = { left = 2, right = 2, top = 2, bottom = 2 },
    })
    panel:SetBackdropColor(0.035, 0.055, 0.075, 1)
    panel:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
  end
  return panel
end

function Support.AddButton(frame, text, x, y, width, callback)
  local button = Support.MakeFrame("Button", frame, "UIPanelButtonTemplate")
  if not button then return nil end
  if button.SetSize then button:SetSize(width, 22) end
  if button.SetPoint then button:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y or 0) end
  local label = button.GetFontString and button:GetFontString()
  Support.SetText(label, text)
  if label then
    local measured = label.GetStringWidth and label:GetStringWidth() or #text * 7
    if button.SetWidth then button:SetWidth(math.max(width, measured + 20)) end
    if label.ClearAllPoints then label:ClearAllPoints() end
    Support.Anchor(label, "TOPLEFT", button, "TOPLEFT", 8, -2)
    Support.Anchor(label, "BOTTOMRIGHT", button, "BOTTOMRIGHT", -8, 2)
    if label.SetWordWrap then label:SetWordWrap(false) end
  end
  if button.SetScript then button:SetScript("OnClick", callback) end
  if button.SetMotionScriptsWhileDisabled then button:SetMotionScriptsWhileDisabled(true) end
  return button
end

function Support.Anchor(frame, point, relativeTo, relativePoint, x, y)
  if frame and frame.SetPoint then frame:SetPoint(point, relativeTo, relativePoint, x, y) end
end

function Support.SetSize(frame, width, height)
  if frame and frame.SetSize then frame:SetSize(width, height)
  elseif frame then
    if frame.SetWidth then frame:SetWidth(width) end
    if frame.SetHeight then frame:SetHeight(height) end
  end
end

function Support.Fire(widget, event, ...)
  if widget and type(widget.Fire) == "function" then widget:Fire(event, ...) end
end

-- Popups are lazily created singletons shared by every widget of this library instance.
local CLASS_ORDER = {
  "DEATHKNIGHT", "DEMONHUNTER", "DRUID", "EVOKER", "HUNTER", "MAGE", "MONK",
  "PALADIN", "PRIEST", "ROGUE", "SHAMAN", "WARLOCK", "WARRIOR",
}
local CLASS_FALLBACK = {
  DEATHKNIGHT = { "Death Knight", "C41E3A" }, DEMONHUNTER = { "Demon Hunter", "A330C9" },
  DRUID = { "Druid", "FF7C0A" }, EVOKER = { "Evoker", "33937F" }, HUNTER = { "Hunter", "AAD372" },
  MAGE = { "Mage", "3FC7EB" }, MONK = { "Monk", "00FF98" }, PALADIN = { "Paladin", "F48CBA" },
  PRIEST = { "Priest", "FFFFFF" }, ROGUE = { "Rogue", "FFF468" }, SHAMAN = { "Shaman", "0070DD" },
  WARLOCK = { "Warlock", "8788EE" }, WARRIOR = { "Warrior", "C69B6D" },
}
local QUALITY_PRESETS = {
  { "QUALITY_POOR", "9D9D9D" }, { "QUALITY_COMMON", "FFFFFF" }, { "QUALITY_UNCOMMON", "1EFF00" },
  { "QUALITY_RARE", "0070DD" }, { "QUALITY_EPIC", "A335EE" }, { "QUALITY_LEGENDARY", "FF8000" },
  { "COLOR_GOLD", "FFD100" }, { "COLOR_RED", "FF2020" },
}
local SWATCH_SIZE, SWATCH_GAP, SWATCH_COLUMNS = 22, 4, 7

function Support.ClassColorPresets()
  local presets = {}
  local classColors = _G.RAID_CLASS_COLORS
  local names = _G.LOCALIZED_CLASS_NAMES_MALE
  for _, classToken in ipairs(CLASS_ORDER) do
    local fallback = CLASS_FALLBACK[classToken]
    local color = classColors and classColors[classToken]
    local hex = color and type(color.colorStr) == "string" and color.colorStr:match("^%x%x(%x%x%x%x%x%x)$")
    presets[#presets + 1] = {
      key = classToken,
      label = names and names[classToken] or fallback[1],
      color = (hex or fallback[2]):upper(),
    }
  end
  return presets
end

function Support.GeneralColorPresets()
  local presets = {}
  for _, definition in ipairs(QUALITY_PRESETS) do
    presets[#presets + 1] = { key = definition[1], label = lib:GetLocale(definition[1]), color = definition[2] }
  end
  return presets
end

local function hexToRGB(hex)
  return tonumber(hex:sub(1, 2), 16) / 255, tonumber(hex:sub(3, 4), 16) / 255, tonumber(hex:sub(5, 6), 16) / 255
end

local function rgbToHex(r, g, b)
  local function channel(value)
    return math.max(0, math.min(255, math.floor((tonumber(value) or 0) * 255 + 0.5)))
  end
  return string.format("%02X%02X%02X", channel(r), channel(g), channel(b))
end

local function makePopup(width, height)
  local popup = Support.MakePanel(_G.UIParent)
  if not popup then return nil end
  if popup.SetFrameStrata then popup:SetFrameStrata("DIALOG") end
  if popup.SetToplevel then popup:SetToplevel(true) end
  if popup.EnableMouse then popup:EnableMouse(true) end
  Support.SetSize(popup, width, height)
  popup.title = popup.CreateFontString and popup:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  Support.Anchor(popup.title, "TOPLEFT", popup, "TOPLEFT", 10, -10)
  return popup
end

local function registerEscape(name, popup)
  if type(_G.UISpecialFrames) == "table" and name then
    _G[name] = popup
    for _, existing in ipairs(_G.UISpecialFrames) do
      if existing == name then return end
    end
    table.insert(_G.UISpecialFrames, name)
  end
end

function Support.ShowLinkCopy(url)
  if type(url) ~= "string" or url == "" then return false end
  local popup = Support.linkCopyPopup
  if not popup then
    popup = makePopup(440, 96)
    if not popup then return false end
    local editBox = Support.MakeFrame("EditBox", popup, "InputBoxTemplate")
    if not editBox then return false end
    if editBox.SetAutoFocus then editBox:SetAutoFocus(false) end
    if editBox.SetFontObject and _G.ChatFontNormal then editBox:SetFontObject(_G.ChatFontNormal) end
    Support.SetSize(editBox, 410, 22)
    Support.Anchor(editBox, "TOPLEFT", popup, "TOPLEFT", 16, -32)
    local function reselect()
      editBox:SetText(popup.url or "")
      if editBox.HighlightText then editBox:HighlightText() end
    end
    Support.SetScript(editBox, "OnTextChanged", function(_, userInput)
      if userInput then reselect() end
    end)
    Support.SetScript(editBox, "OnEscapePressed", function() popup:Hide() end)
    Support.SetScript(editBox, "OnEnterPressed", function() popup:Hide() end)
    Support.SetScript(editBox, "OnMouseUp", function() if editBox.HighlightText then editBox:HighlightText() end end)
    popup.editBox, popup.reselect = editBox, reselect
    popup.hint = popup.CreateFontString and popup:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    Support.Anchor(popup.hint, "BOTTOMLEFT", popup, "BOTTOMLEFT", 12, 12)
    popup.closeButton = Support.AddButton(popup, lib:GetLocale("CLOSE"), 340, -64, 90, function() popup:Hide() end)
    Support.linkCopyPopup = popup
    registerEscape("LibRichTextEditor10LinkCopyPopup", popup)
  end
  popup.url = url
  Support.SetText(popup.title, lib:GetLocale("LINK_COPY_TITLE"))
  Support.SetText(popup.hint, lib:GetLocale("LINK_COPY_INSTRUCTIONS"))
  if popup.ClearAllPoints then popup:ClearAllPoints() end
  Support.Anchor(popup, "CENTER", _G.UIParent, "CENTER", 0, 120)
  popup:Show()
  popup.reselect()
  if popup.editBox.SetFocus then popup.editBox:SetFocus() end
  return true
end

local function pickCustomColor(onPick)
  local picker = _G.ColorPickerFrame
  if not picker or type(picker.SetupColorPickerAndShow) ~= "function" then return false end
  local dragHandle = picker.DragBar or picker
  if Support.colorPickerDragHandle ~= dragHandle then
    picker:SetMovable(true)
    if picker.SetClampedToScreen then picker:SetClampedToScreen(true) end
    dragHandle:EnableMouse(true)
    dragHandle:RegisterForDrag("LeftButton")
    dragHandle:HookScript("OnDragStart", function() picker:StartMoving() end)
    dragHandle:HookScript("OnDragStop", function() picker:StopMovingOrSizing() end)
    Support.colorPickerDragHandle = dragHandle
  end
  local request = { onPick = onPick, color = "FFFFFF", cancelled = false }
  Support.colorRequest = request
  if not Support.colorPickerHooked and picker.HookScript then
    Support.colorPickerHooked = true
    picker:HookScript("OnHide", function()
      local pending = Support.colorRequest
      Support.colorRequest = nil
      if pending and not pending.cancelled then pending.onPick(pending.color) end
    end)
  end
  local r, g, b = hexToRGB(request.color)
  picker:SetupColorPickerAndShow({
    r = r, g = g, b = b, hasOpacity = false,
    swatchFunc = function()
      if Support.colorRequest == request and picker.GetColorRGB then
        request.color = rgbToHex(picker:GetColorRGB())
      end
    end,
    cancelFunc = function() request.cancelled = true end,
  })
  return true
end

local function resetColorPalette(palette)
  palette.owner, palette.onPick = nil, nil
  if palette.SetFrameStrata then palette:SetFrameStrata("DIALOG") end
end

function Support.HideColorPalette(owner)
  local palette = Support.colorPalette
  if palette and (owner == nil or palette.owner == owner) then
    resetColorPalette(palette)
    if palette.Hide then palette:Hide() end
  end
end

local function frameValue(frame, method)
  if frame and type(frame[method]) == "function" then return frame[method](frame) end
end

local function clamp(value, minimum, maximum)
  return math.max(minimum, math.min(value, maximum))
end

local function positionColorPalette(palette, owner, anchor)
  local uiParent = _G.UIParent
  local left = frameValue(anchor, "GetLeft")
  local top = frameValue(anchor, "GetTop")
  local bottom = frameValue(anchor, "GetBottom")
  local screenWidth = frameValue(uiParent, "GetWidth")
  local screenHeight = frameValue(uiParent, "GetHeight")
  local paletteWidth = frameValue(palette, "GetWidth")
  local paletteHeight = frameValue(palette, "GetHeight")
  local margin = 12

  if type(left) == "number" and type(top) == "number" and type(bottom) == "number"
    and type(screenWidth) == "number" and type(screenHeight) == "number"
    and type(paletteWidth) == "number" and type(paletteHeight) == "number" then
    local x = clamp(left, margin, math.max(margin, screenWidth - paletteWidth - margin))
    local spaceAbove, spaceBelow = screenHeight - top, bottom
    local y
    if spaceAbove >= paletteHeight + margin then y = top + margin
    elseif spaceBelow >= paletteHeight + margin then y = bottom - paletteHeight - margin
    elseif spaceAbove >= spaceBelow then y = top + margin
    else y = bottom - paletteHeight - margin end
    y = clamp(y, margin, math.max(margin, screenHeight - paletteHeight - margin))
    Support.Anchor(palette, "BOTTOMLEFT", uiParent, "BOTTOMLEFT", x, y)
  elseif anchor then
    Support.Anchor(palette, "BOTTOMLEFT", anchor, "TOPLEFT", 0, 8)
  elseif owner then
    Support.Anchor(palette, "BOTTOMLEFT", owner, "TOPLEFT", 0, 8)
  else
    Support.Anchor(palette, "CENTER", uiParent, "CENTER", 0, 0)
  end
end

local function raiseColorPalette(palette, anchor)
  if palette.SetFrameStrata then palette:SetFrameStrata("TOOLTIP") end

  local frameLevel = frameValue(anchor, "GetFrameLevel")
  if type(frameLevel) == "number" and palette.SetFrameLevel then
    palette:SetFrameLevel(frameLevel + 1)
  end
end

function Support.ShowColorPalette(owner, onPick, anchor)
  if type(onPick) ~= "function" then return false, "INVALID_CALLBACK" end
  local palette = Support.colorPalette
  if not palette then
    local classPresets, generalPresets = Support.ClassColorPresets(), Support.GeneralColorPresets()
    local rowsFor = function(count) return math.ceil(count / SWATCH_COLUMNS) end
    local step = SWATCH_SIZE + SWATCH_GAP
    local classHeight = rowsFor(#classPresets) * step
    local generalHeight = rowsFor(#generalPresets) * step
    local width = 20 + SWATCH_COLUMNS * step
    palette = makePopup(math.max(width, 220), 36 + 18 + classHeight + 18 + generalHeight + 34)
    if not palette then return false, "COLOR_PALETTE_UNAVAILABLE" end
    palette.swatches = {}
    local function addSection(label, presets, top)
      local header = palette.CreateFontString and palette:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      Support.SetText(header, label)
      Support.Anchor(header, "TOPLEFT", palette, "TOPLEFT", 10, -top)
      for index, preset in ipairs(presets) do
        local swatch = Support.MakeFrame("Button", palette)
        if swatch then
          local column, row = (index - 1) % SWATCH_COLUMNS, math.floor((index - 1) / SWATCH_COLUMNS)
          Support.SetSize(swatch, SWATCH_SIZE, SWATCH_SIZE)
          Support.Anchor(swatch, "TOPLEFT", palette, "TOPLEFT", 10 + column * step, -(top + 16 + row * step))
          local texture = swatch.CreateTexture and swatch:CreateTexture(nil, "ARTWORK")
          if texture then
            if texture.SetAllPoints then texture:SetAllPoints(swatch) end
            if texture.SetColorTexture then texture:SetColorTexture(hexToRGB(preset.color)) end
          end
          swatch.preset, swatch.texture = preset, texture
          Support.SetScript(swatch, "OnClick", function()
            local callback = palette.onPick
            Support.HideColorPalette()
            if callback then callback(preset.color) end
          end)
          Support.SetScript(swatch, "OnEnter", function(self)
            local tooltip = _G.GameTooltip
            if tooltip and tooltip.SetOwner then
              tooltip:SetOwner(self, "ANCHOR_TOP")
              tooltip:SetText(preset.label, hexToRGB(preset.color))
              tooltip:AddLine("#" .. preset.color, 1, 1, 1)
              tooltip:Show()
            end
          end)
          Support.SetScript(swatch, "OnLeave", function()
            if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
          end)
          palette.swatches[#palette.swatches + 1] = swatch
        end
      end
      return top + 16 + rowsFor(#presets) * step
    end
    local nextTop = addSection(lib:GetLocale("CLASS_COLORS"), classPresets, 30)
    nextTop = addSection(lib:GetLocale("OTHER_COLORS"), generalPresets, nextTop + 4)
    palette.customButton = Support.AddButton(palette, lib:GetLocale("CUSTOM_COLOR"), 10, -(nextTop + 6), 96, function()
      local callback = palette.onPick
      Support.HideColorPalette()
      if callback and not pickCustomColor(callback) then callback("FFFFFF") end
    end)
    palette.closeButton = Support.AddButton(palette, lib:GetLocale("CLOSE"), 112, -(nextTop + 6), 70, function()
      Support.HideColorPalette()
    end)
    Support.SetScript(palette, "OnHide", resetColorPalette)
    Support.colorPalette = palette
    registerEscape("LibRichTextEditor10ColorPalette", palette)
  end
  palette.owner, palette.onPick = owner, onPick
  Support.SetText(palette.title, lib:GetLocale("COLOR_PALETTE_TITLE"))
  if palette.ClearAllPoints then palette:ClearAllPoints() end
  local anchorFrame = anchor or owner
  raiseColorPalette(palette, anchorFrame)
  positionColorPalette(palette, owner, anchorFrame)
  palette:Show()
  return true
end

function Support.ClearFrame(frame)
  if not frame then return end
  for _, script in ipairs({ "OnTextChanged", "OnCursorChanged", "OnMouseDown", "OnMouseUp",
    "OnKeyDown", "OnKeyUp", "OnHyperlinkClick", "OnHyperlinkEnter", "OnHyperlinkLeave", "OnSizeChanged" }) do
    Support.SetScript(frame, script, nil)
  end
  if frame.ClearAllPoints then frame:ClearAllPoints() end
  if frame.SetParent then frame:SetParent(nil) end
  if frame.Hide then frame:Hide() end
end
