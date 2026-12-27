local addonName = ...
local demo
local sample = "# Raid plan\n\nBring **food**, *water*, and __potions__.\n\n1. Check assignments\n2. Confirm ready"

local function report(text)
  if demo and demo.status then demo.status:SetText(text) end
end

local function openDemo()
  if demo then
    demo.frame:Show()
    return
  end

  local libStub = _G.LibStub
  local aceGUI = libStub and libStub("AceGUI-3.0", true)
  local library = libStub and libStub("LibRichTextEditor-1.0", true)
  if not aceGUI or not library then
    print("|cffff5555" .. addonName .. ":|r Install a shared LibStub and AceGUI-3.0 provider first.")
    return
  end

  local frame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
  frame:SetSize(1180, 620)
  frame:SetPoint("CENTER")
  frame:SetFrameStrata("DIALOG")
  frame:SetMovable(true)
  frame:EnableMouse(true)
  frame:RegisterForDrag("LeftButton")
  frame:SetScript("OnDragStart", frame.StartMoving)
  frame:SetScript("OnDragStop", frame.StopMovingOrSizing)

  local title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -14)
  title:SetText("LibRichTextEditor-1.0 — source editor and safe preview")

  local status = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  status:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 18, 14)
  status:SetText("Markdown source is not WYSIWYG. Inline styles may appear as plain text.")

  local editor = aceGUI:Create("RichTextEditor")
  local viewer = aceGUI:Create("RichTextViewer")
  if not editor or not viewer then
    if editor then editor:Release() end
    if viewer then viewer:Release() end
    frame:Hide()
    print("|cffff5555" .. addonName .. ":|r AceGUI did not register the library widgets.")
    return
  end
  editor.frame:SetParent(frame)
  editor.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", 18, -48)
  editor:SetWidth(560)
  editor:SetHeight(520)
  viewer.frame:SetParent(frame)
  viewer.frame:SetPoint("TOPLEFT", frame, "TOPLEFT", 600, -48)
  viewer:SetWidth(560)
  viewer:SetHeight(520)
  viewer:SetReadOnly(true)

  local function reset()
    editor:SetText(sample)
    viewer:SetText(sample)
    report("Ready. The viewer is read-only; external URLs are never opened automatically.")
  end

  editor:SetCallback("OnTextChanged", function(_, _, source)
    local ok, code = viewer:SetText(source)
    if not ok then
      report("Viewer rejected the document: " .. tostring(code))
    else
      report("Updated preview. " .. (#viewer:GetValidationErrors() > 0
        and "Review the visible validation notice." or "No validation errors."))
    end
  end)

  local resetButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  resetButton:SetSize(130, 24)
  resetButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -158, 10)
  resetButton:SetText("Reset example")
  resetButton:SetScript("OnClick", reset)

  local errorButton = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
  errorButton:SetSize(130, 24)
  errorButton:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -18, 10)
  errorButton:SetText("Try invalid input")
  errorButton:SetScript("OnClick", function()
    local ok, code = editor:SetText(string.rep("x", library.MAX_CHARACTERS + 1))
    report(ok and "Unexpectedly accepted the oversized example."
      or ("Rejected oversized input: " .. tostring(code) .. ". Existing source was preserved."))
  end)

  demo = { frame = frame, editor = editor, viewer = viewer, status = status }
  frame:SetScript("OnHide", function()
    if not demo then return end
    demo.editor:Release()
    demo.viewer:Release()
    demo = nil
  end)
  reset()
end

SLASH_LIBRICHTEXTEDITORDEMO1 = "/rtedemo"
SlashCmdList.LIBRICHTEXTEDITORDEMO = openDemo
