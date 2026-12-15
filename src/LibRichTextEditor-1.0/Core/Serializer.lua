local LibStub = _G.LibStub
local lib = type(LibStub) == "table" and type(LibStub.GetLibrary) == "function"
  and LibStub:GetLibrary("LibRichTextEditor-1.0", true)
if not lib or lib._loadingMinor ~= 2 then return end

local Serializer = {}
lib.Serializer = Serializer

function Serializer.Serialize(document)
  if type(document) == "string" then return document end
  if type(document) == "table" and type(document.source) == "string" then return document.source end
  return nil, "INVALID_DOCUMENT"
end
