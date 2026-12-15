local LibStub = _G.LibStub
local lib = type(LibStub) == "table" and type(LibStub.GetLibrary) == "function"
  and LibStub:GetLibrary("LibRichTextEditor-1.0", true)
if not lib or lib._loadingMinor ~= 2 then return end

local Renderer = {}
lib.Renderer = Renderer

local BULLETS = { [0] = "• ", [1] = "– ", [2] = "· " }

function Renderer.ListLevel(block)
  local level = math.floor(tonumber(block and block.level) or 0)
  return math.max(0, math.min(lib.MAX_LIST_LEVEL or 2, level))
end

function Renderer.ListPrefix(block)
  if block.ordered then
    if block.displayNumber then
      return block.displayNumber .. (Renderer.ListLevel(block) == 0 and ". " or " ")
    end
    return tostring(block.number or 1) .. ". "
  end
  return BULLETS[Renderer.ListLevel(block)]
end

local function escapeText(text)
  return tostring(text or ""):gsub("&", "&amp;"):gsub("<", "&lt;"):gsub(">", "&gt;"):gsub("|", "||")
end

local function flatten(nodes, output)
  for _, node in ipairs(nodes or {}) do
    if node.type == "text" then
      output[#output + 1] = node.text or ""
    elseif node.type == "link" then
      flatten(node.children, output)
    else
      flatten(node.children, output)
    end
  end
end

local function renderInline(nodes, state, activeColor)
  local output = {}
  for _, node in ipairs(nodes or {}) do
    if node.type == "text" then
      output[#output + 1] = escapeText(node.text):gsub("\n", "<br/>")
    elseif node.type == "link" then
      local label = renderInline(node.children, state, activeColor)
      if node.kind == "url" then
        output[#output + 1] = label .. " (" .. escapeText(node.destination) .. ")"
      else
        local href = "dibs:" .. node.kind .. ":" .. node.identifier
        output[#output + 1] = '<a href="' .. href .. '">' .. label .. "</a>"
      end
    elseif node.type == "color" and type(node.color) == "string"
      and node.color:match("^%x%x%x%x%x%x$") then
      local color = node.color:lower()
      local contents = renderInline(node.children, state, color)
      if contents ~= "" then
        output[#output + 1] = "|cff" .. color .. contents .. "|r"
        if activeColor then output[#output + 1] = "|cff" .. activeColor end
      end
    else
      if node.type == "strong" or node.type == "emphasis" or node.type == "strongEmphasis"
        or node.type == "underline" or node.type == "strike" then
        state.hasRichStyles = true
        state.inlineFallback = true
      end
      output[#output + 1] = renderInline(node.children, state, activeColor)
    end
  end
  return table.concat(output)
end

local function plainFallback(source, notice)
  local safe, count = lib.Document.ReplaceInvalidUtf8(source)
  if #safe > 8192 then
    local offset = lib.Document.ByteOffset(safe, 4096) or 8192
    safe = safe:sub(1, offset)
    count = 4096
  end
  local displayText = safe:gsub("\r\n", "\n"):gsub("\r", "\n")
  local escaped = escapeText(displayText):gsub("\n", "<br/>")
  local markup = "<p>" .. escaped .. "</p>"
  if notice then markup = "<p>" .. escapeText(notice) .. "</p>" .. markup end
  return {
    markup = markup,
    plainText = safe,
    blocks = { { type = "paragraph", children = { { type = "text", text = displayText } } } },
    hasRichStyles = false,
    inlineFallback = false,
    unsupportedInlineFallback = false,
    diagnostics = { { code = "PREVIEW_LIMIT", offset = 0 } },
    truncated = true,
    characterCount = count,
  }
end

function Renderer.Render(source, options)
  options = options or {}
  if type(source) ~= "string" then return nil, "INVALID_TYPE" end
  local valid, code = lib.Document.Validate(source, options)
  if not valid then
    if code == "DOCUMENT_TOO_LARGE" or code == "CHARACTER_LIMIT" then
      return plainFallback(source, lib:GetLocale("PREVIEW_LIMIT"))
    end
    return nil, code
  end

  local safeTree, diagnostics = lib.Sanitizer.Parse(source, options)
  if not safeTree then return nil, diagnostics end
  local state, html, plain = {
    inlineFallback = false, unsupportedInlineFallback = false, hasRichStyles = false,
  }, {}, {}
  for _, block in ipairs(safeTree.blocks) do
    local text = renderInline(block.children, state)
    local plainBlock = {}
    flatten(block.children, plainBlock)
    local rawText = table.concat(plainBlock)
    if block.type == "heading" then
      html[#html + 1] = "<h" .. tostring(block.level) .. ">" .. text .. "</h" .. tostring(block.level) .. ">"
    elseif block.type == "list" then
      local prefix = Renderer.ListPrefix(block)
      local indent = string.rep("  ", Renderer.ListLevel(block))
      html[#html + 1] = "<p>" .. escapeText(indent .. prefix) .. text .. "</p>"
      plain[#plain + 1] = indent .. prefix .. rawText
    else
      html[#html + 1] = "<p>" .. text .. "</p>"
    end
    if block.type ~= "list" then plain[#plain + 1] = rawText end
  end

  local markup = table.concat(html)
  if #markup > lib.MAX_RENDERED_BYTES then
    return plainFallback(source, lib:GetLocale("PREVIEW_LIMIT"))
  end
  return {
    markup = markup,
    plainText = table.concat(plain, "\n"),
    inlineFallback = state.inlineFallback,
    unsupportedInlineFallback = state.unsupportedInlineFallback,
    hasRichStyles = state.hasRichStyles,
    blocks = safeTree.blocks,
    diagnostics = diagnostics or {},
    truncated = safeTree.truncated == true,
  }
end

Renderer.EscapeText = escapeText
