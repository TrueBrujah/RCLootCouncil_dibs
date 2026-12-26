local LibStub = _G.LibStub
local lib = type(LibStub) == "table" and type(LibStub.GetLibrary) == "function"
  and LibStub:GetLibrary("LibRichTextEditor-1.0", true)
if not lib or lib._loadingMinor ~= 2 then return end

local Parser = {}
lib.Parser = Parser

local function addDiagnostic(state, code, offset)
  if #state.diagnostics < lib.MAX_DIAGNOSTICS then
    state.diagnostics[#state.diagnostics + 1] = { code = code, offset = math.max(0, offset or 0) }
  end
end

local function consume(state, amount)
  state.operations = state.operations + (amount or 1)
  if state.operations > lib.MAX_OPERATIONS then
    state.exhausted = true
    return false
  end
  return true
end

local function closingDelimiter(text, delimiter, first, state)
  local search = first
  while search <= #text do
    local at = text:find(delimiter, search, true)
    if not consume(state, (at or #text + 1) - search + 1) then return nil end
    if not at then return nil end
    local before, escapes = at - 1, 0
    while before >= first and text:sub(before, before) == "\\" do
      if not consume(state, 1) then return nil end
      before, escapes = before - 1, escapes + 1
    end
    if escapes % 2 == 0 then return at end
    search = at + 1
  end
  return nil
end

-- WoW edit boxes return a typed "|" as the escaped "||", so both separators are accepted.
local function colorOpening(text, index)
  if text:sub(index, index + 8) ~= "[[color=#" then return nil end
  local color = text:sub(index + 9, index + 14)
  if not color:match("^%x%x%x%x%x%x$") or text:sub(index + 15, index + 15) ~= "|" then return nil end
  if text:sub(index + 16, index + 16) == "|" then return color, index + 17 end
  return color, index + 16
end

local function appendText(nodes, text)
  if text == "" then return end
  local last = nodes[#nodes]
  if last and last.type == "text" then
    last.text = last.text .. text
  else
    nodes[#nodes + 1] = { type = "text", text = text }
  end
end

local parseInline

local function tryInline(text, index, depth, state)
  if depth >= lib.MAX_DEPTH then
    if text:sub(index, index + 1) == "**" or text:sub(index, index) == "*"
      or text:sub(index, index + 1) == "__" or text:sub(index, index + 1) == "~~"
      or text:sub(index, index + 1) == "[[" or text:sub(index, index) == "[" then
      addDiagnostic(state, "NESTING_LIMIT", index - 1)
    end
    return nil
  end
  do
    local color, contentStart = colorOpening(text, index)
    if color then
      local position, nesting = contentStart, 1
      while position <= #text do
        local special = text:find("[\\%[%]]", position)
        if not special then
          consume(state, #text - position + 1)
          break
        end
        if not consume(state, special - position + 1) then return nil end
        position = special
        if text:sub(position, position) == "\\" then
          position = position + 2
        elseif text:byte(position + 1) == 91 and colorOpening(text, position) then
          local _, nestedStart = colorOpening(text, position)
          nesting, position = nesting + 1, nestedStart
        elseif text:sub(position, position + 1) == "]]" then
          nesting = nesting - 1
          if nesting == 0 then
            return {
              type = "color",
              color = color:upper(),
              children = parseInline(text:sub(contentStart, position - 1), depth + 1, state),
            }, position + 2
          end
          position = position + 2
        else
          position = position + 1
        end
      end
    end
  end

  local empty = text:sub(index, index + 3)
  if empty == "____" or empty == "~~~~" or empty == "****" then
    return { type = "text", text = "" }, index + 4
  end

  local formats = {
    { "***", "strongEmphasis" }, { "**", "strong" }, { "__", "underline" },
    { "~~", "strike" }, { "*", "emphasis" },
  }
  for _, format in ipairs(formats) do
    local delimiter, nodeType = format[1], format[2]
    if text:sub(index, index + #delimiter - 1) == delimiter then
      local close = closingDelimiter(text, delimiter, index + #delimiter, state)
      if state.exhausted then return nil end
      if close and close > index + #delimiter then
        return {
          type = nodeType,
          children = parseInline(text:sub(index + #delimiter, close - 1), depth + 1, state),
        }, close + #delimiter
      end
    end
  end

  if text:sub(index, index) == "[" then
    local labelEnd = text:find("](", index + 1, true)
    local destinationEnd = labelEnd and text:find(")", labelEnd + 2, true)
    if not consume(state, ((destinationEnd or #text + 1) - index) + 1) then return nil end
    if labelEnd and destinationEnd then
      return {
        type = "link",
        destination = text:sub(labelEnd + 2, destinationEnd - 1),
        children = parseInline(text:sub(index + 1, labelEnd - 1), depth + 1, state),
      }, destinationEnd + 1
    end
  end
  return nil
end

parseInline = function(text, depth, state)
  local nodes, index = {}, 1
  while index <= #text do
    if not consume(state, 1) then
      addDiagnostic(state, "OPERATION_LIMIT", index - 1)
      appendText(nodes, text:sub(index))
      break
    end
    local current = text:sub(index, index)
    if current ~= "\\" and current ~= "[" and current ~= "*" and current ~= "_" and current ~= "~" then
      local nextSpecial = text:find("[\\%[%*_~]", index + 1) or (#text + 1)
      if not consume(state, nextSpecial - index - 1) then
        addDiagnostic(state, "OPERATION_LIMIT", index - 1)
        appendText(nodes, text:sub(index))
        break
      end
      appendText(nodes, text:sub(index, nextSpecial - 1))
      index = nextSpecial
    elseif current == "\\" and index < #text then
      local nextCharacter = text:sub(index + 1, index + 1)
      if nextCharacter == "[" or nextCharacter == "]" or nextCharacter == "*"
        or nextCharacter == "_" or nextCharacter == "~" or nextCharacter == "#"
        or nextCharacter == "|" or nextCharacter == "\\" then
        appendText(nodes, nextCharacter)
        index = index + 2
      else
        appendText(nodes, current)
        index = index + 1
      end
    else
      local node, nextIndex = tryInline(text, index, depth, state)
      if node then
        state.nodes = state.nodes + 1
        if state.nodes > lib.MAX_NODES then
          state.exhausted = true
          addDiagnostic(state, "NODE_LIMIT", index - 1)
          appendText(nodes, text:sub(index))
          break
        end
        nodes[#nodes + 1] = node
        index = nextIndex
      else
        if state.exhausted then
          appendText(nodes, text:sub(index))
          break
        end
        appendText(nodes, current)
        index = index + 1
      end
    end
  end
  return nodes
end

local function listLevel(indent)
  local tabs = select(2, indent:gsub("\t", ""))
  local level = tabs + math.floor((#indent - tabs) / 2)
  return math.min(lib.MAX_LIST_LEVEL or 2, level)
end

local function parseLine(line, offset, state)
  if line:match("^%s*$") then return nil end
  local hashes, heading = line:match("^(#+)%s+(.*)$")
  if hashes and #hashes <= 3 then
    return { type = "heading", level = #hashes, inline = heading, offset = offset }
  end
  if hashes and #hashes > 3 then addDiagnostic(state, "UNSUPPORTED_HEADING", offset) end
  local indent, bullet = line:match("^([ \t]*)[-+]%s+(.*)$")
  if bullet then
    return { type = "list", ordered = false, level = listLevel(indent), inline = bullet, offset = offset }
  end
  local numberIndent, number, ordered = line:match("^([ \t]*)(%d+)%.%s+(.*)$")
  if number then
    return { type = "list", ordered = true, level = listLevel(numberIndent), number = tonumber(number),
      inline = ordered, offset = offset }
  end
  return { type = "paragraph", inline = line, offset = offset }
end

local function assignDisplayNumbers(blocks)
  local counters, previousOrdered = {}, nil
  for _, block in ipairs(blocks) do
    if block.type ~= "list" then
      counters, previousOrdered = {}, nil
    else
      local ordered = block.ordered == true
      if previousOrdered ~= ordered then counters = {} end
      if ordered then
        local level = math.max(0, math.min(lib.MAX_LIST_LEVEL or 2, block.level or 0))
        for parent = 0, level - 1 do
          if counters[parent] == nil then counters[parent] = 1 end
        end
        counters[level] = (counters[level] or 0) + 1
        for child = level + 1, lib.MAX_LIST_LEVEL or 2 do counters[child] = nil end
        local path = {}
        for index = 0, level do path[#path + 1] = tostring(counters[index]) end
        block.displayNumber = table.concat(path, ".")
      else
        local level = math.max(0, math.min(lib.MAX_LIST_LEVEL or 2, block.level or 0))
        for child = level, lib.MAX_LIST_LEVEL or 2 do counters[child] = nil end
      end
      previousOrdered = ordered
    end
  end
end

local function scanColorDepth(source, state)
  local index, depth, reported = 1, 0, false
  while index <= #source do
    local special = source:find("[%[%]]", index)
    if not special then
      if not consume(state, #source - index + 1) then
        addDiagnostic(state, "OPERATION_LIMIT", index - 1)
      end
      break
    end
    if not consume(state, special - index + 1) then
      addDiagnostic(state, "OPERATION_LIMIT", index - 1)
      break
    end
    index = special
    local _, colorContent = colorOpening(source, index)
    if colorContent then
      depth = depth + 1
      if depth > lib.MAX_DEPTH and not reported then
        addDiagnostic(state, "NESTING_LIMIT", index - 1)
        reported = true
      end
      index = colorContent
    elseif source:sub(index, index + 1) == "]]" and depth > 0
      and source:sub(index - 1, index - 1) ~= "\\" then
      depth = depth - 1
      index = index + 2
    else
      index = index + 1
    end
  end
end

function Parser.Parse(source)
  if type(source) ~= "string" then return nil, "INVALID_TYPE" end
  local valid, code, offset = lib.Document.Validate(source)
  if not valid then return nil, code, { { code = code, offset = offset or 0 } } end

  local state = { operations = 0, nodes = 0, exhausted = false, diagnostics = {} }
  scanColorDepth(source, state)
  local blocks, start, paragraph = {}, 1, nil
  local function appendBlock(block)
    block.children = parseInline(block.inline, 0, state)
    block.inline = nil
    state.nodes = state.nodes + 1
    if state.nodes > lib.MAX_NODES then
      state.exhausted = true
      addDiagnostic(state, "NODE_LIMIT", block.offset)
      return
    end
    blocks[#blocks + 1] = block
  end
  local function flushParagraph()
    if paragraph then
      local block = { type = "paragraph", offset = paragraph.offset, inline = table.concat(paragraph.lines, "\n") }
      paragraph = nil
      appendBlock(block)
    end
  end
  while start <= #source + 1 do
    local finish = source:find("\n", start, true) or (#source + 1)
    local line = source:sub(start, finish - 1)
    if line:sub(-1) == "\r" then line = line:sub(1, -2) end
    local node = parseLine(line, start - 1, state)
    if node and node.type == "paragraph" then
      if not paragraph then paragraph = { offset = node.offset, lines = {} } end
      paragraph.lines[#paragraph.lines + 1] = node.inline
    else
      flushParagraph()
      if node and not state.exhausted then appendBlock(node) end
    end
    if state.exhausted or finish > #source then break end
    start = finish + 1
    if not consume(state, 1) then
      addDiagnostic(state, "OPERATION_LIMIT", finish - 1)
      state.exhausted = true
      break
    end
  end
  flushParagraph()
  assignDisplayNumbers(blocks)

  return {
    source = source,
    blocks = blocks,
    diagnostics = state.diagnostics,
    operationCount = state.operations,
    truncated = state.exhausted,
  }, state.diagnostics
end
