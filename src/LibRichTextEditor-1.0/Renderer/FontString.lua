local LibStub = _G.LibStub
local lib = type(LibStub) == "table" and type(LibStub.GetLibrary) == "function"
  and LibStub:GetLibrary("LibRichTextEditor-1.0", true)
if not lib or lib._loadingMinor ~= 2 then return end

local Renderer = {}
lib.FontStringRenderer = Renderer

local DEFAULT_WIDTH = 480
local BODY_SIZE = 13
local LINE_GAP = 5
local LIST_BASE_INDENT = 12
local LIST_LEVEL_INDENT = 18

local function utf8LengthAt(text, index)
  local first = text:byte(index)
  if not first then return 0 end
  if first < 0x80 then return 1 end
  if first < 0xE0 then return 2 end
  if first < 0xF0 then return 3 end
  return 4
end

local function copyStyle(style, changes)
  local result = {
    bold = style.bold,
    italic = style.italic,
    color = style.color,
    link = style.link,
    underline = style.underline,
    strike = style.strike,
  }
  for key, value in pairs(changes) do result[key] = value end
  return result
end

local function sameStyle(left, right)
  if not left or not right then return false end
  local leftLink, rightLink = left.link, right.link
  return left.bold == right.bold and left.italic == right.italic and left.color == right.color
    and left.underline == right.underline and left.strike == right.strike
    and (leftLink and leftLink.kind or nil) == (rightLink and rightLink.kind or nil)
    and (leftLink and leftLink.identifier or nil) == (rightLink and rightLink.identifier or nil)
end

local function collect(nodes, style, spans, state)
  for _, node in ipairs(nodes or {}) do
    if node.type == "text" then
      if node.text and node.text ~= "" then
        spans[#spans + 1] = { text = node.text, style = style }
      end
    elseif node.type == "strong" then
      if not collect(node.children, copyStyle(style, { bold = true }), spans, state) then return false end
    elseif node.type == "emphasis" then
      if not collect(node.children, copyStyle(style, { italic = true }), spans, state) then return false end
    elseif node.type == "strongEmphasis" then
      if not collect(node.children, copyStyle(style, { bold = true, italic = true }), spans, state) then return false end
    elseif node.type == "underline" or node.type == "strike" then
      if not collect(node.children, copyStyle(style, { [node.type] = true }), spans, state) then return false end
    elseif node.type == "color" and type(node.color) == "string" and node.color:match("^%x%x%x%x%x%x$") then
      if not collect(node.children, copyStyle(style, { color = node.color }), spans, state) then return false end
    elseif node.type == "link" then
      local link = node.kind == "url" and { kind = "url", identifier = node.destination }
        or { kind = node.kind, identifier = node.identifier }
      if not collect(node.children, copyStyle(style, { link = link }), spans, state) then return false end
    else
      if not collect(node.children, style, spans, state) then return false end
    end
  end
  return true
end

local function fontPath(style)
  if style.bold and style.italic then return lib.fonts and lib.fonts.boldItalic end
  if style.bold then return lib.fonts and lib.fonts.bold end
  if style.italic then return lib.fonts and lib.fonts.italic end
  return lib.fonts and lib.fonts.regular
end

local function colorComponents(style)
  local color = style.color
  if type(color) == "string" and color:match("^%x%x%x%x%x%x$") then
    local value = tonumber(color, 16)
    return math.floor(value / 65536) / 255, math.floor(value / 256) % 256 / 255, value % 256 / 255
  end
  if style.link then return 0.35, 0.75, 1 end
  return 0.94, 0.96, 0.98
end

local function applyColor(region, color)
  if type(color) ~= "string" or not color:match("^%x%x%x%x%x%x$") then return end
  local value = tonumber(color, 16)
  region:SetTextColor(math.floor(value / 65536) / 255,
    math.floor(value / 256) % 256 / 255, value % 256 / 255, 1)
end

local function escapeWoWSequences(text)
  return (text:gsub("|", "||"))
end

local function setFont(region, style, size, state)
  local path = fontPath(style)
  local function tryPath(candidate)
    if not candidate or type(region.SetFont) ~= "function" then return false end
    local ok, success = pcall(region.SetFont, region, candidate, size, "")
    return ok and success ~= false
  end
  if tryPath(path) then return end
  state.fontUnavailable = true
  if path ~= (lib.fonts and lib.fonts.regular) and tryPath(lib.fonts and lib.fonts.regular) then return end
  local fallback = _G.ChatFontNormal or _G.GameFontNormal
  if region.SetFontObject and fallback then region:SetFontObject(fallback) end
end

local function fontSize(block)
  if block.type ~= "heading" then return BODY_SIZE end
  return ({ [1] = 18, [2] = 16, [3] = 14 })[block.level] or BODY_SIZE
end

local function measureWidth(region, text, style, size, state)
  setFont(region, style, size, state)
  region:SetText(escapeWoWSequences(text))
  if type(region.GetStringWidth) == "function" then
    local width = region:GetStringWidth()
    if type(width) == "number" then return width end
  end
  return (lib.Document.CountCharacters(text) or #text) * 7
end

local function resetPool(frame)
  frame._richTextRegions = frame._richTextRegions or {}
  frame._richTextButtons = frame._richTextButtons or {}
  for _, region in ipairs(frame._richTextRegions) do
    if region.SetText then region:SetText("") end
    if region.Hide then region:Hide() end
  end
  for _, button in ipairs(frame._richTextButtons) do
    button._richTextLink = nil
    if button.Hide then button:Hide() end
  end
  frame._richTextRules = frame._richTextRules or {}
  for _, rule in ipairs(frame._richTextRules) do
    if rule.Hide then rule:Hide() end
  end
end

-- FontStrings cannot underline or strike text, so both are drawn as thin textures.
local function drawRule(frame, segment, line, offset, state)
  if type(frame.CreateTexture) ~= "function" then return end
  state.ruleCount = state.ruleCount + 1
  local rule = frame._richTextRules[state.ruleCount]
  if not rule then
    rule = frame:CreateTexture(nil, "OVERLAY")
    if not rule then return end
    frame._richTextRules[state.ruleCount] = rule
  end
  if rule.ClearAllPoints then rule:ClearAllPoints() end
  rule:SetPoint("TOPLEFT", frame, "TOPLEFT", segment.x, -(line.y + offset))
  rule:SetSize(math.max(segment.width, 1), 1)
  local red, green, blue = colorComponents(segment.style)
  if rule.SetColorTexture then rule:SetColorTexture(red, green, blue, 1) end
  if rule.Show then rule:Show() end
end

local function acquireRegion(frame, parent, index)
  local region = frame._richTextRegions[index]
  if not region then
    if not parent or type(parent.CreateFontString) ~= "function" then return nil end
    region = parent:CreateFontString(nil, "ARTWORK")
    if not region then return nil end
    frame._richTextRegions[index] = region
  elseif region.SetParent then
    region:SetParent(parent)
  end
  if region.ClearAllPoints then region:ClearAllPoints() end
  return region
end

local function acquireButton(frame, index)
  local button = frame._richTextButtons[index]
  if button then return button end
  if type(_G.CreateFrame) ~= "function" then return nil end
  button = _G.CreateFrame("Button", nil, frame)
  if not button then return nil end
  button._richTextText = button.CreateFontString and button:CreateFontString(nil, "ARTWORK")
  button:SetScript("OnClick", function(self)
    local link, callbacks = self._richTextLink, frame._richTextCallbacks
    if not link then return end
    if link.kind == "url" then
      if lib.WidgetSupport and lib.WidgetSupport.ShowLinkCopy then lib.WidgetSupport.ShowLinkCopy(link.identifier) end
    elseif callbacks and callbacks.onLinkClick then
      callbacks.onLinkClick(link.kind, link.identifier)
    end
  end)
  button:SetScript("OnEnter", function(self)
    local link, callbacks = self._richTextLink, frame._richTextCallbacks
    if not link then return end
    if link.kind == "url" then
      local tooltip = _G.GameTooltip
      if tooltip and tooltip.SetOwner then
        tooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        tooltip:SetText(link.identifier, 0.35, 0.75, 1)
        tooltip:AddLine(lib:GetLocale("LINK_COPY_HINT"), 1, 1, 1, true)
        tooltip:Show()
      end
    elseif callbacks and callbacks.onLinkEnter then
      callbacks.onLinkEnter(link.kind, link.identifier)
    end
  end)
  button:SetScript("OnLeave", function(self)
    local link, callbacks = self._richTextLink, frame._richTextCallbacks
    if link and link.kind == "url" then
      if _G.GameTooltip and _G.GameTooltip.Hide then _G.GameTooltip:Hide() end
    elseif callbacks and callbacks.onLinkLeave then
      callbacks.onLinkLeave()
    end
  end)
  frame._richTextButtons[index] = button
  return button
end

local function drawSegment(frame, segment, line, state)
  local parent, button, region = frame, nil, nil
  if segment.style.link then
    button = acquireButton(frame, state.buttonCount + 1)
    if not button or not button._richTextText then return nil end
    state.buttonCount = state.buttonCount + 1
    button._richTextLink = segment.style.link
    button:ClearAllPoints()
    button:SetPoint("TOPLEFT", frame, "TOPLEFT", segment.x, -line.y)
    button:SetSize(math.max(segment.width, 1), line.height)
    button:Show()
    parent, region = button, button._richTextText
    if region.ClearAllPoints then region:ClearAllPoints() end
    region:SetPoint("TOPLEFT", button, "TOPLEFT", 0, 0)
  else
    state.regionCount = state.regionCount + 1
    region = acquireRegion(frame, frame, state.regionCount)
    if not region then return nil end
    region:SetPoint("TOPLEFT", frame, "TOPLEFT", segment.x, -line.y)
  end
  setFont(region, segment.style, segment.size, state)
  region:SetText(escapeWoWSequences(segment.text))
  region:SetSize(math.max(segment.width, 1), line.height)
  if region.SetWordWrap then region:SetWordWrap(false) end
  if segment.style.color then applyColor(region, segment.style.color)
  elseif segment.style.link then region:SetTextColor(0.35, 0.75, 1, 1)
  elseif region.SetTextColor then region:SetTextColor(0.94, 0.96, 0.98, 1) end
  if not button and region.Show then region:Show() end
  if segment.style.underline then drawRule(frame, segment, line, segment.size + 1, state) end
  if segment.style.strike then drawRule(frame, segment, line, math.floor(segment.size * 0.6 + 0.5), state) end
  return true
end

function Renderer.Clear(frame)
  if not frame then return end
  frame._richTextCallbacks = nil
  resetPool(frame)
  frame._richTextHeight = 0
  frame._richTextRunCount = 0
  if frame.SetHeight then frame:SetHeight(0) end
end

function Renderer.Render(frame, blocks, width, callbacks)
  if not frame or type(blocks) ~= "table" then return nil, "INVALID_RENDER_TARGET" end
  if type(frame.CreateFontString) ~= "function" then return nil, "RENDER_FAILED" end
  width = math.max(1, tonumber(width) or DEFAULT_WIDTH)
  frame._richTextCallbacks = nil
  resetPool(frame)
  frame._richTextCallbacks = callbacks or {}

  local measure = frame._richTextMeasure
  if not measure then
    measure = frame:CreateFontString(nil, "ARTWORK")
    if not measure then return nil, "RENDER_FAILED" end
    frame._richTextMeasure = measure
    if measure.Hide then measure:Hide() end
  end

  local state = { runs = 0, regionCount = 0, buttonCount = 0, ruleCount = 0, fontUnavailable = false }
  local characterWidths = {}
  local function measureCharacterWidth(character, style, size)
    local font = fontPath(style) or ""
    local bySize = characterWidths[font]
    if not bySize then
      bySize = {}
      characterWidths[font] = bySize
    end
    local byCharacter = bySize[size]
    if not byCharacter then
      byCharacter = {}
      bySize[size] = byCharacter
    end
    local characterWidth = byCharacter[character]
    if characterWidth == nil then
      characterWidth = measureWidth(measure, character, style, size, state)
      byCharacter[character] = characterWidth
    end
    return characterWidth
  end
  local lines, current
  local hangIndent, available = 0, width
  local function beginLine(size, gap, indent)
    indent = indent or 0
    current = { segments = {}, width = indent, indent = indent, height = size + 5, gapBefore = gap or 0 }
    lines[#lines + 1] = current
  end
  local function nextLine(size, gap)
    beginLine(size or BODY_SIZE, gap, hangIndent)
  end
  local function appendToken(text, style, size)
    local tokenWidth = measureWidth(measure, text, style, size, state)
    local function appendPiece(piece, pieceWidth)
      local last = current.segments[#current.segments]
      if last and sameStyle(last.style, style) then
        last.text = last.text .. piece
        last.width = last.width + pieceWidth
      else
        state.runs = state.runs + 1
        if state.runs > lib.MAX_RENDER_RUNS then return false end
        current.segments[#current.segments + 1] = {
          text = piece, style = style, width = pieceWidth,
          x = current.width, size = size,
        }
      end
      current.width = current.width + pieceWidth
      current.height = math.max(current.height, size + 5)
      return true
    end

    if tokenWidth <= available then
      if current.width > current.indent and current.width + tokenWidth > width then nextLine(size) end
      return appendPiece(text, tokenWidth)
    end

    if current.width > current.indent then nextLine(size) end
    local firstByte = text:byte(1)
    if firstByte and firstByte < 128 then
      local firstCharacter = string.char(firstByte)
      local escaped = firstCharacter:gsub("([%(%)%.%%%+%-%*%?%[%]%^%$])", "%%%1")
      if not text:find("[^" .. escaped .. "]") then
        local characterWidth = measureCharacterWidth(firstCharacter, style, size)
        local capacity = characterWidth > 0 and math.max(1, math.floor(available / characterWidth)) or #text
        local position = 1
        while position <= #text do
          local count = math.min(capacity, #text - position + 1)
          local piece = text:sub(position, position + count - 1)
          local pieceWidth = measureWidth(measure, piece, style, size, state)
          while count > 1 and pieceWidth > available do
            count = count - 1
            piece = text:sub(position, position + count - 1)
            pieceWidth = measureWidth(measure, piece, style, size, state)
          end
          if current.width > current.indent and current.width + pieceWidth > width then nextLine(size) end
          if not appendPiece(piece, pieceWidth) then return false end
          position = position + count
          if position <= #text then nextLine(size) end
        end
        return true
      end
    end
    local position, part, partWidth = 1, "", 0
    while position <= #text do
      local length = utf8LengthAt(text, position)
      local character = text:sub(position, position + length - 1)
      local characterWidth = measureCharacterWidth(character, style, size)
      if part ~= "" and partWidth + characterWidth > available then
        if not appendPiece(part, partWidth) then return false end
        nextLine(size)
        part, partWidth = "", 0
      end
      if part == "" and characterWidth > available then
        if not appendPiece(character, characterWidth) then return false end
        if position + length <= #text then nextLine(size) end
      else
        part, partWidth = part .. character, partWidth + characterWidth
      end
      position = position + length
    end
    if part ~= "" and not appendPiece(part, partWidth) then return false end
    return true
  end
  local function appendChunk(text, style, size)
    local position = 1
    while position <= #text do
      local first = text:sub(position, position)
      local isSpace = first == " " or first == "\t"
      local finish
      if isSpace then finish = text:find("[^ \t]", position + 1)
      else finish = text:find("[ \t]", position) end
      finish = finish or (#text + 1)
      if not appendToken(text:sub(position, finish - 1), style, size) then return false end
      position = finish
    end
    return true
  end
  local function appendSpan(text, style, size)
    local position = 1
    while position <= #text do
      local newline = text:find("\n", position, true)
      local finish = newline or (#text + 1)
      local chunk = text:sub(position, finish - 1)
      if chunk ~= "" and not appendChunk(chunk, style, size) then return false end
      if newline then nextLine(size) end
      position = finish + 1
    end
    return true
  end

  lines = {}
  for blockIndex, block in ipairs(blocks) do
    local size = fontSize(block)
    local listIndent = block.type == "list"
      and (LIST_BASE_INDENT + LIST_LEVEL_INDENT * lib.Renderer.ListLevel(block)) or 0
    hangIndent = listIndent
    available = math.max(1, width - listIndent)
    if blockIndex == 1 then beginLine(size, 0, listIndent)
    else beginLine(size, LINE_GAP, listIndent) end
    local style = { bold = block.type == "heading", italic = false, color = nil }
    if block.type == "list" then
      if not appendSpan(lib.Renderer.ListPrefix(block), style, size) then
        Renderer.Clear(frame)
        return nil, "RENDER_RUN_LIMIT"
      end
      hangIndent = math.min(current.width, width - 1)
      available = math.max(1, width - hangIndent)
    end
    local spans = {}
    if not collect(block.children, style, spans, state) then
      Renderer.Clear(frame)
      return nil, "RENDER_RUN_LIMIT"
    end
    for _, span in ipairs(spans) do
      if not appendSpan(span.text, span.style, size) then
        Renderer.Clear(frame)
        return nil, "RENDER_RUN_LIMIT"
      end
    end
  end

  local y, maxWidth = 0, 0
  for _, line in ipairs(lines) do
    y = y + line.gapBefore
    line.y = y
    for _, segment in ipairs(line.segments) do
      if not drawSegment(frame, segment, line, state) then
        Renderer.Clear(frame)
        return nil, "RENDER_FAILED"
      end
    end
    y = y + line.height
    maxWidth = math.max(maxWidth, line.width)
  end
  local height = math.max(BODY_SIZE + 5, y)
  frame._richTextHeight = height
  frame._richTextRunCount = state.runs
  frame._richTextFontUnavailable = state.fontUnavailable
  if frame.SetWidth then frame:SetWidth(math.max(width, maxWidth)) end
  if frame.SetHeight then frame:SetHeight(height) end
  frame:Show()
  return height, nil, state.fontUnavailable
end
