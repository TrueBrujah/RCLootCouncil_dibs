local addonName = ...
local LibStub = _G.LibStub
if type(LibStub) ~= "table" or type(LibStub.NewLibrary) ~= "function" then return end

local lib, oldMinor = LibStub:NewLibrary("LibRichTextEditor-1.0", 2)
if not lib then return end

lib.MINOR = 2
lib._loadingMinor = 2
lib.MAX_BYTES = 65536
lib.MAX_CHARACTERS = 16384
lib.MAX_DEPTH = 8
lib.MAX_NODES = 4096
lib.MAX_RENDERED_BYTES = 262144
lib.MAX_OPERATIONS = 100000
lib.MAX_DIAGNOSTICS = 32
lib.MAX_LIST_LEVEL = 2
lib.HISTORY_ENTRIES = 50
lib.HISTORY_BYTES = 1048576
lib.locales = lib.locales or {}
lib.fonts = {
  regular = addonName and ("Interface\\AddOns\\" .. addonName .. "\\LibRichTextEditor-1.0\\Fonts\\Lato-Regular.ttf"),
  bold = addonName and ("Interface\\AddOns\\" .. addonName .. "\\LibRichTextEditor-1.0\\Fonts\\Lato-Bold.ttf"),
  italic = addonName and ("Interface\\AddOns\\" .. addonName .. "\\LibRichTextEditor-1.0\\Fonts\\Lato-Italic.ttf"),
  boldItalic = addonName and ("Interface\\AddOns\\" .. addonName .. "\\LibRichTextEditor-1.0\\Fonts\\Lato-BoldItalic.ttf"),
}
lib.MAX_RENDER_RUNS = 8192

function lib:GetLocale(key)
  local locale = type(_G.GetLocale) == "function" and _G.GetLocale() or "enUS"
  local active = self.locales[locale] or self.locales.enUS or {}
  local english = self.locales.enUS or {}
  return active[key] or english[key] or key
end

function lib:NewError(code, offset)
  return { code = code, offset = math.max(0, tonumber(offset) or 0) }
end
