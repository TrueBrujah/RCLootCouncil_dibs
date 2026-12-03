local previousDibs = _G.Dibs
local probeDibs = {}
_G.Dibs = probeDibs
local loaded, loadError = pcall(function() assert(loadfile("src/modules/SeasonCalendar.lua"))() end)
_G.Dibs = previousDibs
assert(loaded, loadError)
local available, reason = probeDibs.SeasonCalendar.GetLocalWriteAvailability()
assert(type(available) == "boolean")
if not available then assert(reason == "ROSTER_FRESHNESS_UNAVAILABLE") end

return function(name, body)
  if available then
    it(name, body)
  else
    io.write("BLOCKED local-write scenario: " .. name .. " (" .. reason .. ")\n")
  end
end
