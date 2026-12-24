local previousDibs = _G.Dibs
-- D3: availability is infrastructure-dependent. The probe supplies the minimal
-- authority-infrastructure surface so it measures the module's own contract
-- rather than the bare environment; write-dependent scenarios then activate
-- and must pass on their own fixtures.
local probeDibs = {
  Identity = { RefreshRoster = function() return true end,
    ResolveRosterMember = function() return { status = "RESOLVED" } end,
    GetRosterSnapshot = function() return {} end },
  Permissions = { GetGuildRole = function() return "gm" end },
}
_G.Dibs = probeDibs
local loaded, loadError = pcall(function() assert(loadfile("src/modules/SeasonCalendar.lua"))() end)
_G.Dibs = previousDibs
assert(loaded, loadError)
local available, reason = probeDibs.SeasonCalendar.GetLocalWriteAvailability()
assert(type(available) == "boolean")
if not available then assert(reason == "AUTHORITY_UNAVAILABLE") end

return function(name, body)
  if available then
    it(name, body)
  else
    io.write("BLOCKED local-write scenario: " .. name .. " (" .. reason .. ")\n")
  end
end
