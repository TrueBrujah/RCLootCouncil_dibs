local LibStub = _G.LibStub
local lib = type(LibStub) == "table" and type(LibStub.GetLibrary) == "function"
  and LibStub:GetLibrary("LibRichTextEditor-1.0", true)
if not lib or lib._loadingMinor ~= 2 then return end

local History = {}
lib.History = History

function History.New(maxEntries, maxBytes)
  return {
    undo = {},
    redo = {},
    maxEntries = math.max(1, math.min(tonumber(maxEntries) or lib.HISTORY_ENTRIES, lib.HISTORY_ENTRIES)),
    maxBytes = math.max(1024, math.min(tonumber(maxBytes) or lib.HISTORY_BYTES, lib.HISTORY_BYTES)),
    retainedBytes = 0,
  }
end

local function trim(history, stack)
  while #stack > history.maxEntries or history.retainedBytes > history.maxBytes do
    local removed = table.remove(stack, 1)
    if removed then history.retainedBytes = history.retainedBytes - #removed end
  end
end

function History.Record(history, source)
  if type(source) ~= "string" then return false, "INVALID_TYPE" end
  history.redo = {}
  if #source > history.maxBytes then return false, "HISTORY_LIMIT" end
  history.undo[#history.undo + 1] = source
  history.retainedBytes = history.retainedBytes + #source
  trim(history, history.undo)
  return true
end

local function pop(history, from, to, current)
  local previous = table.remove(from)
  if not previous then return nil, "HISTORY_EMPTY" end
  history.retainedBytes = math.max(0, history.retainedBytes - #previous)
  to[#to + 1] = current
  history.retainedBytes = history.retainedBytes + #current
  trim(history, to)
  return previous
end

function History.Undo(history, current)
  return pop(history, history.undo, history.redo, current)
end

function History.Redo(history, current)
  return pop(history, history.redo, history.undo, current)
end

function History.Reset(history)
  history.undo, history.redo, history.retainedBytes = {}, {}, 0
end
