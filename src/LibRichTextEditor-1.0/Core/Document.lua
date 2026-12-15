local LibStub = _G.LibStub
local lib = type(LibStub) == "table" and type(LibStub.GetLibrary) == "function"
  and LibStub:GetLibrary("LibRichTextEditor-1.0", true)
if not lib or lib._loadingMinor ~= 2 then return end

local Document = {}
lib.Document = Document

local REPLACEMENT = "\239\191\189"

local function sequenceLength(source, index)
  local first = source:byte(index)
  if first < 0x80 then return 1 end
  if first >= 0xC2 and first <= 0xDF then
    local second = source:byte(index + 1)
    if second and second >= 0x80 and second <= 0xBF then return 2 end
    return nil
  end
  if first >= 0xE0 and first <= 0xEF then
    local second, third = source:byte(index + 1, index + 2)
    if not second or not third or third < 0x80 or third > 0xBF then return nil end
    if first == 0xE0 then
      if second < 0xA0 or second > 0xBF then return nil end
    elseif first == 0xED then
      if second < 0x80 or second > 0x9F then return nil end
    elseif second < 0x80 or second > 0xBF then
      return nil
    end
    return 3
  end
  if first >= 0xF0 and first <= 0xF4 then
    local second, third, fourth = source:byte(index + 1, index + 3)
    if not second or not third or not fourth
      or third < 0x80 or third > 0xBF or fourth < 0x80 or fourth > 0xBF then return nil end
    if first == 0xF0 then
      if second < 0x90 or second > 0xBF then return nil end
    elseif first == 0xF4 then
      if second < 0x80 or second > 0x8F then return nil end
    elseif second < 0x80 or second > 0xBF then
      return nil
    end
    return 4
  end
  return nil
end

function Document.CountCharacters(source)
  if type(source) ~= "string" then return nil, false, 0 end
  local count, index = 0, 1
  while index <= #source do
    local length = sequenceLength(source, index)
    if not length then return count, false, index - 1 end
    index = index + length
    count = count + 1
  end
  return count, true
end

function Document.ReplaceInvalidUtf8(source)
  if type(source) ~= "string" then return nil, 0, 0 end
  local parts, count, index, changed = {}, 0, 1, false
  while index <= #source do
    local length = sequenceLength(source, index)
    if length then
      parts[#parts + 1] = source:sub(index, index + length - 1)
      index = index + length
    else
      parts[#parts + 1] = REPLACEMENT
      index = index + 1
      changed = true
    end
    count = count + 1
  end
  if not changed then return source, count, 0 end
  return table.concat(parts), count, 1
end

function Document.ByteOffset(source, characterOffset)
  local wanted = math.max(0, math.floor(tonumber(characterOffset) or 0))
  local index, count = 1, 0
  while index <= #source and count < wanted do
    local length = sequenceLength(source, index)
    if not length then return nil, "INVALID_UTF8" end
    index, count = index + length, count + 1
  end
  return index - 1
end

function Document.CharacterOffset(source, byteOffset)
  local wanted = math.max(0, math.floor(tonumber(byteOffset) or 0))
  local index, count = 1, 0
  while index <= #source and index - 1 < wanted do
    local length = sequenceLength(source, index)
    if not length then return nil, "INVALID_UTF8" end
    if index + length - 1 > wanted then return nil, "INVALID_BOUNDARY" end
    index, count = index + length, count + 1
  end
  return count
end

function Document.Validate(source, options)
  if type(source) ~= "string" then return false, "INVALID_TYPE" end
  options = options or {}
  local maxBytes = math.min(tonumber(options.maxBytes) or lib.MAX_BYTES, lib.MAX_BYTES)
  local maxCharacters = math.min(tonumber(options.maxCharacters) or lib.MAX_CHARACTERS, lib.MAX_CHARACTERS)
  if #source > maxBytes then return false, "DOCUMENT_TOO_LARGE", maxBytes end
  local count, valid, offset = Document.CountCharacters(source)
  if not valid then return false, "INVALID_UTF8", offset end
  if count > maxCharacters then return false, "CHARACTER_LIMIT", maxCharacters end
  return true, count
end

function Document.New(source)
  local valid, result, offset = Document.Validate(source)
  if not valid then return nil, result, offset end
  return { source = source, characterCount = result, byteCount = #source }
end
