local LibStub = _G.LibStub
local lib = type(LibStub) == "table" and type(LibStub.GetLibrary) == "function"
  and LibStub:GetLibrary("LibRichTextEditor-1.0", true)
if not lib or lib._loadingMinor ~= 2 then return end

local Commands = {}
lib.Commands = Commands

local FORMATS = {
  bold = { open = "**", close = "**" },
  italic = { open = "*", close = "*" },
  underline = { open = "__", close = "__" },
  strike = { open = "~~", close = "~~" },
  color = { open = "[[color=#FFFFFF|", close = "]]" },
  link = { open = "[", close = "](https://)" },
}

local BLOCK_FORMATS = {
  heading = "# ",
  bullet = "- ",
  numbered = "1. ",
}

local function replaceRange(source, startCharacter, endCharacter, replacement, cursorInReplacement)
  local startByte, startError = lib.Document.ByteOffset(source, startCharacter)
  local endByte, endError = lib.Document.ByteOffset(source, endCharacter)
  if not startByte or not endByte then return nil, startError or endError end
  local result = source:sub(1, startByte) .. replacement .. source:sub(endByte + 1)
  local cursorOffset = lib.Document.CharacterOffset(replacement, cursorInReplacement or #replacement)
  if not cursorOffset then return nil, "INVALID_BOUNDARY" end
  local cursor = startCharacter + cursorOffset
  return result, cursor
end

function Commands.ApplyFormatting(source, format, startCharacter, endCharacter, option)
  if type(source) ~= "string" then return nil, "INVALID_TYPE" end
  local definition = FORMATS[format]
  if format == "color" and option ~= nil then
    if type(option) ~= "string" or not option:match("^#?%x%x%x%x%x%x$") then return nil, "INVALID_COLOR" end
    definition = { open = "[[color=#" .. option:gsub("^#", ""):upper() .. "|", close = "]]" }
  end
  startCharacter = math.max(0, math.floor(tonumber(startCharacter) or 0))
  endCharacter = math.max(startCharacter, math.floor(tonumber(endCharacter) or startCharacter))
  if not definition then
    local prefix = BLOCK_FORMATS[format]
    if not prefix then return nil, "UNSUPPORTED_FORMAT" end
    local startByte, startError = lib.Document.ByteOffset(source, startCharacter)
    local endByte, endError = lib.Document.ByteOffset(source, endCharacter)
    if not startByte or not endByte then return nil, startError or endError end
    local lineStartByte = source:sub(1, startByte):match(".*()\n") or 0
    local lineStart, boundaryError = lib.Document.CharacterOffset(source, lineStartByte)
    if not lineStart then return nil, boundaryError end
    if startCharacter == endCharacter then
      local result, code = replaceRange(source, lineStart, lineStart, prefix, #prefix)
      if not result then return nil, code end
      return result, startCharacter + #prefix
    end
    local selected = source:sub(lineStartByte + 1, endByte)
    local trailingNewline = selected:sub(-1) == "\n"
    if trailingNewline then selected = selected:sub(1, -2) end
    local replacement = prefix .. selected:gsub("\n", "\n" .. prefix)
      .. (trailingNewline and "\n" or "")
    return replaceRange(source, lineStart, endCharacter, replacement, #replacement)
  end
  local selected = source:sub((lib.Document.ByteOffset(source, startCharacter) or #source) + 1,
    lib.Document.ByteOffset(source, endCharacter) or #source)
  local replacement
  if startCharacter == endCharacter then
    replacement = definition.open .. definition.close
    return replaceRange(source, startCharacter, endCharacter, replacement, #definition.open)
  end
  if selected:find("\n", 1, true) or selected:find("\r", 1, true) then
    local replacement = selected:gsub("([^\r\n]+)", function(line)
      return definition.open .. line .. definition.close
    end)
    return replaceRange(source, startCharacter, endCharacter, replacement, #replacement)
  end
  if format == "link" then
    replacement = definition.open .. selected .. definition.close
    return replaceRange(source, startCharacter, endCharacter, replacement,
      #definition.open + #selected + 10)
  end
  replacement = definition.open .. selected .. definition.close
  return replaceRange(source, startCharacter, endCharacter, replacement, #replacement)
end

local LIST_LINE = { "^([ \t]*)[-+]%s", "^([ \t]*)%d+%.%s" }
local INDENT_UNIT = "  "

local function listIndent(line)
  for _, pattern in ipairs(LIST_LINE) do
    local indent = line:match(pattern)
    if indent then return indent end
  end
  return nil
end

local function indentLevel(indent)
  local tabs = select(2, indent:gsub("\t", ""))
  return tabs + math.floor((#indent - tabs) / 2)
end

-- Changes the nesting of list lines touched by the range; other lines are left untouched.
function Commands.IndentLines(source, startCharacter, endCharacter, delta)
  if type(source) ~= "string" then return nil, "INVALID_TYPE" end
  if delta ~= 1 and delta ~= -1 then return nil, "INVALID_INDENT" end
  startCharacter = math.max(0, math.floor(tonumber(startCharacter) or 0))
  endCharacter = math.max(startCharacter, math.floor(tonumber(endCharacter) or startCharacter))
  local startByte, startError = lib.Document.ByteOffset(source, startCharacter)
  local endByte, endError = lib.Document.ByteOffset(source, endCharacter)
  if not startByte or not endByte then return nil, startError or endError end
  local lineStartByte = source:sub(1, startByte):match(".*()\n") or 0
  local lineEndByte = source:find("\n", endByte + 1, true)
  lineEndByte = lineEndByte and (lineEndByte - 1) or #source
  if endByte > startByte and source:sub(endByte, endByte) == "\n" then lineEndByte = endByte - 1 end
  local block = source:sub(lineStartByte + 1, lineEndByte)
  local changed, cursorShift, firstLine = false, 0, true
  local maxLevel = lib.MAX_LIST_LEVEL or 2
  local replacement = block:gsub("[^\n]*", function(line)
    local indent = listIndent(line)
    local shift = 0
    if indent then
      if delta > 0 and indentLevel(indent) < maxLevel then
        line, shift = INDENT_UNIT .. line, #INDENT_UNIT
      elseif delta < 0 and indent ~= "" then
        local removed = indent:sub(1, 1) == "\t" and 1 or math.min(#INDENT_UNIT, #(indent:match("^ *")))
        line, shift = line:sub(removed + 1), -removed
      end
    end
    if shift ~= 0 then changed = true end
    if firstLine then cursorShift, firstLine = shift, false end
    return line
  end)
  if not changed then return nil, "NO_CHANGE" end
  local result = source:sub(1, lineStartByte) .. replacement .. source:sub(lineEndByte + 1)
  local lineStart = lib.Document.CharacterOffset(source, lineStartByte) or 0
  local cursor
  if startCharacter == endCharacter then
    cursor = math.max(lineStart, startCharacter + cursorShift)
  else
    cursor = (lib.Document.CharacterOffset(result, lineStartByte + #replacement) or startCharacter)
  end
  return result, cursor
end

function Commands.InsertText(source, text, startCharacter, endCharacter)
  if type(source) ~= "string" or type(text) ~= "string" then return nil, "INVALID_TYPE" end
  return replaceRange(source, startCharacter or 0, endCharacter or startCharacter or 0, text, #text)
end

function Commands.ConvertGameLink(link, expectedKind)
  if type(link) ~= "string" then return nil, "INVALID_LINK" end
  local kind, id = link:match("|H(item):(%d+)[^|]*|h.-|h")
  if not kind then kind, id = link:match("|H(spell):(%d+)[^|]*|h.-|h") end
  if kind ~= expectedKind or not tonumber(id) or tonumber(id) <= 0 or tonumber(id) > 2147483647 then
    return nil, "INVALID_LINK"
  end
  return "[link](wow:" .. kind .. ":" .. tostring(tonumber(id)) .. ")"
end
