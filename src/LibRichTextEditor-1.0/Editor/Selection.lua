local LibStub = _G.LibStub
local lib = type(LibStub) == "table" and type(LibStub.GetLibrary) == "function"
  and LibStub:GetLibrary("LibRichTextEditor-1.0", true)
if not lib or lib._loadingMinor ~= 2 then return end

local Selection = {}
lib.Selection = Selection

function Selection.GetRange(editBox, source)
  local cached = editBox and editBox._richTextSelection
  if type(cached) == "table" and type(cached[1]) == "number" and type(cached[2]) == "number" then
    return cached
  end
  if type(editBox.GetTextHighlight) == "function" then
    local first, last = editBox:GetTextHighlight()
    if type(first) == "number" and type(last) == "number" then
      local startCharacter, endCharacter = math.min(first, last), math.max(first, last)
      return { startCharacter, endCharacter }
    end
  end
  if type(editBox.GetTextHighlight) ~= "function" then return nil, "SELECTION_UNAVAILABLE" end
  return nil, "SELECTION_UNAVAILABLE"
end

function Selection.GetCursor(editBox, source)
  if type(editBox.GetCursorPosition) ~= "function" then return nil, "SELECTION_UNAVAILABLE" end
  local position = tonumber(editBox:GetCursorPosition())
  if not position then return nil, "SELECTION_UNAVAILABLE" end
  local count, valid = lib.Document.CountCharacters(source)
  if not valid then return nil, "INVALID_UTF8" end
  return math.max(0, math.min(count, math.floor(position)))
end
