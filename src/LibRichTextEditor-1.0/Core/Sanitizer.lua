local LibStub = _G.LibStub
local lib = type(LibStub) == "table" and type(LibStub.GetLibrary) == "function"
  and LibStub:GetLibrary("LibRichTextEditor-1.0", true)
if not lib or lib._loadingMinor ~= 2 then return end

local Sanitizer = {}
lib.Sanitizer = Sanitizer

local function validPlayerName(value)
  if #value < 3 or #value > 48 or value:find("[^%a%-']") then return false end
  local dash = value:find("-", 1, true)
  if not dash or dash == 1 or dash == #value then return false end
  if value:find("-", dash + 1, true) then return false end
  return value:sub(1, 1):match("%a") ~= nil and value:sub(dash + 1, dash + 1):match("%a") ~= nil
end

local function inlineText(nodes, result)
  for _, node in ipairs(nodes or {}) do
    if node.type == "text" then result[#result + 1] = node.text or ""
    else inlineText(node.children, result) end
  end
end

function Sanitizer.ValidateLink(destination)
  if type(destination) ~= "string" or #destination == 0 or #destination > 2048 then return nil end
  if destination:find("[%z\1-\32\127\"'<>\\]") then return nil end

  local kind, identifier = destination:match("^wow:(item):(%d+)$")
  if not kind then kind, identifier = destination:match("^wow:(spell):(%d+)$") end
  if not kind then kind, identifier = destination:match("^wow:(quest):(%d+)$") end
  if kind then
    local number = tonumber(identifier)
    if number and number > 0 and number <= 2147483647 then return kind, tostring(number) end
    return nil
  end
  local player = destination:match("^wow:player:(.+)$")
  if player and validPlayerName(player) then return "player", player end
  if destination:match("^https?://[%w%.%-]+[%w%.%-/%%?&#=_+:%-]*$") then
    local host = destination:match("^https?://([^/:%?#]+)")
    if host and host ~= "" and not host:match("^%.") and not host:match("%.$") then return "url", destination end
  end
  return nil
end

local function copyNode(node, state, depth)
  local isBlock = node.type == "paragraph" or node.type == "heading" or node.type == "list"
  local nodeDepth = depth + (node.type ~= "text" and not isBlock and 1 or 0)
  if nodeDepth > lib.MAX_DEPTH then
    state.diagnostics[#state.diagnostics + 1] = { code = "NESTING_LIMIT", offset = node.offset or 0 }
    local text = {}
    inlineText({ node }, text)
    return { type = "text", text = table.concat(text) }
  end
  local copy = { type = node.type, offset = node.offset }
  if node.type == "text" then
    copy.text = node.text
  elseif node.type == "link" then
    local kind, identifier = Sanitizer.ValidateLink(node.destination)
    if not kind then
      state.diagnostics[#state.diagnostics + 1] = { code = "INVALID_LINK", offset = node.offset or 0 }
      copy.type = "text"
      local text = {}
      inlineText(node.children, text)
      copy.text = table.concat(text)
    else
      copy.kind, copy.identifier, copy.destination = kind, identifier, node.destination
      copy.children = {}
      for _, child in ipairs(node.children or {}) do
        copy.children[#copy.children + 1] = copyNode(child, state, nodeDepth)
      end
    end
  else
    copy.level, copy.ordered, copy.number, copy.displayNumber, copy.color =
      node.level, node.ordered, node.number, node.displayNumber, node.color
    copy.children = {}
    for _, child in ipairs(node.children or {}) do
      copy.children[#copy.children + 1] = copyNode(child, state, nodeDepth)
    end
  end
  return copy
end

function Sanitizer.Parse(source, options)
  local valid, code, offset = lib.Document.Validate(source, options)
  if not valid then return nil, code, { { code = code, offset = offset or 0 } } end
  local tree, diagnostics, parseDetails = lib.Parser.Parse(source)
  if not tree then return nil, diagnostics, parseDetails end
  local state = { diagnostics = {} }
  local safe = { source = source, blocks = {}, diagnostics = {}, truncated = tree.truncated }
  for _, block in ipairs(tree.blocks) do
    local copy = copyNode(block, state, 0)
    safe.blocks[#safe.blocks + 1] = copy
  end
  for _, diagnostic in ipairs(diagnostics or {}) do
    if #state.diagnostics < lib.MAX_DIAGNOSTICS then state.diagnostics[#state.diagnostics + 1] = diagnostic end
  end
  safe.diagnostics = state.diagnostics
  return safe, state.diagnostics
end
