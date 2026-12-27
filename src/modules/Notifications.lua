--[[
Module: Dibs.Notifications
Layer: Local player presentation
Purpose: Emit bounded, localized, idempotent notifications for the local player.
Responsibilities: Per-character enablement, event deduplication, and safe message formatting.
Non-responsibilities: It never changes ledger, request, Vault, sync, or RCLootCouncil state.
SavedVariables: Existing per-character SavedVariables only.
]]

local Dibs = _G.Dibs
Dibs.Notifications = Dibs.Notifications or {}
local Notifications = Dibs.Notifications

local MESSAGE_KEYS = {
  PREDIB_CONFIRMED = "NOTIFY_PREDIB_CONFIRMED",
  PREDIB_CANCELLED = "NOTIFY_PREDIB_CANCELLED",
  AWARD_FINALIZED = "NOTIFY_AWARD_FINALIZED",
  DIB_CONSUMED = "NOTIFY_DIB_CONSUMED",
  REQUEST_RESOLVED = "NOTIFY_REQUEST_RESOLVED",
  REQUEST_REPLY = "NOTIFY_REQUEST_REPLY",
  REQUEST_DUE = "NOTIFY_REQUEST_DUE",
  VAULT_RECORDED = "NOTIFY_VAULT_RECORDED",
}
local MAX_SEEN = 128
local READY_CHECK_PROFILE_KEYS = {
  enabled = true,
  visibility = true,
  visual = true,
  sound = true,
}
local READY_CHECK_VISIBILITIES = {
  PERSONAL = true,
  AUTHORIZED_DETAILS = true,
  RAID_GENERIC = true,
}

local function localState()
  local root = Dibs.GetLocalDB and Dibs.GetLocalDB() or {}
  root.notifications = root.notifications or { enabled = true, seen = {} }
  root.notifications.seen = root.notifications.seen or {}
  if root.notifications.enabled == nil then root.notifications.enabled = true end
  return root.notifications
end

local function readyCheckState()
  local state = localState()
  state.readyCheck = type(state.readyCheck) == "table" and state.readyCheck or {}
  state.readyCheck.characterDefault =
    type(state.readyCheck.characterDefault) == "table" and state.readyCheck.characterDefault or {}
  state.readyCheck.guildProfiles =
    type(state.readyCheck.guildProfiles) == "table" and state.readyCheck.guildProfiles or {}
  return state.readyCheck
end

local function copyReadyCheckProfile(profile)
  local copy = {}
  for key, value in pairs(profile) do copy[key] = value end
  return copy
end

local function validReadyCheckProfile(profile)
  if type(profile) ~= "table" then return false end
  for key, value in pairs(profile) do
    if not READY_CHECK_PROFILE_KEYS[key] then return false end
    if (key == "enabled" or key == "visual" or key == "sound") and type(value) ~= "boolean" then
      return false
    end
    if key == "visibility" and (type(value) ~= "string" or not READY_CHECK_VISIBILITIES[value]) then
      return false
    end
  end
  return true
end

local function guildReadyCheckProfiles(state)
  local guildKey = Dibs.GetGuildKey and Dibs.GetGuildKey()
  if type(guildKey) ~= "string" or guildKey == "" then return nil end
  local profiles = state.guildProfiles[guildKey]
  if type(profiles) ~= "table" then
    profiles = { seasons = {}, raidGroups = {} }
    state.guildProfiles[guildKey] = profiles
  end
  profiles.seasons = type(profiles.seasons) == "table" and profiles.seasons or {}
  profiles.raidGroups = type(profiles.raidGroups) == "table" and profiles.raidGroups or {}
  return profiles
end

local function samePlayer(first, second)
  if not first or not second then return false end
  return string.lower(tostring(first)) == string.lower(tostring(second))
end

local function bounded(value, limit)
  local text = tostring(value or ""):match("^%s*(.-)%s*$") or ""
  if #text > limit then text = text:sub(1, limit) end
  return text
end

local function messageFor(kind, payload)
  local key = MESSAGE_KEYS[kind]
  local template = key and Dibs.L and Dibs.L[key]
  if not template then return nil end
  local item = bounded(payload.itemName or payload.itemLink or payload.itemID or "item", 96)
  return string.format(template, item)
end

local function readyCheckRecords(requests, seasonId, includePlayer)
  local items = {}
  for _, request in ipairs(requests) do
    if type(request) == "table" and request.seasonId == seasonId
      and (request.status == "pending" or request.status == "confirmed") then
      local itemName = bounded(request.itemName or request.itemLink or request.itemID or "item", 96)
      if includePlayer then
        local playerName = bounded(request.playerName, 64)
        if playerName ~= "" then itemName = playerName .. ": " .. itemName end
      end
      items[#items + 1] = itemName
      if #items >= 8 then break end
    end
  end
  return items
end

local function readyCheckText(key, items)
  local template = Dibs.L and Dibs.L[key]
  if type(template) ~= "string" then return nil end
  local value = #items > 0 and table.concat(items, ", ")
    or (Dibs.L and Dibs.L.NOTIFY_READY_CHECK_NONE) or "none"
  return string.format(template, value)
end

local function playReadyCheckSound()
  local soundKit = type(SOUNDKIT) == "table" and SOUNDKIT.IG_MAINMENU_OPTION
  if type(PlaySound) ~= "function" or not soundKit then return false, "SOUND_UNAVAILABLE" end
  PlaySound(soundKit, "Master")
  return true
end

function Notifications.IsEnabled()
  return localState().enabled ~= false
end

function Notifications.SetEnabled(enabled)
  local state = localState()
  state.enabled = enabled == true
  return state.enabled
end

function Notifications.SetReadyCheckProfile(scope, scopeId, profile)
  if not validReadyCheckProfile(profile) then return false, "INVALID_PROFILE" end
  if scope == "character" then
    if scopeId ~= nil then return false, "INVALID_SCOPE" end
    readyCheckState().characterDefault = copyReadyCheckProfile(profile)
    return true
  end
  if (scope ~= "season" and scope ~= "raidGroup")
    or type(scopeId) ~= "string" or scopeId == "" or #scopeId > 128 then
    return false, "INVALID_SCOPE"
  end

  local profiles = guildReadyCheckProfiles(readyCheckState())
  if not profiles then return false, "GUILD_UNAVAILABLE" end
  local scopedProfiles = scope == "season" and profiles.seasons or profiles.raidGroups
  scopedProfiles[scopeId] = copyReadyCheckProfile(profile)
  return true
end

function Notifications.GetReadyCheckProfile(context)
  context = type(context) == "table" and context or {}
  local state = readyCheckState()
  local profiles = guildReadyCheckProfiles(state)
  local scopedProfiles = profiles or { seasons = {}, raidGroups = {} }

  local raidGroupId = context.raidGroupId
  if type(raidGroupId) == "string" and raidGroupId ~= "" then
    local profile = scopedProfiles.raidGroups[raidGroupId]
    if type(profile) == "table" then
      return copyReadyCheckProfile(profile), { type = "raidGroup", id = raidGroupId }
    end
  end

  local seasonId = context.seasonId
  if type(seasonId) == "string" and seasonId ~= "" then
    local profile = scopedProfiles.seasons[seasonId]
    if type(profile) == "table" then
      return copyReadyCheckProfile(profile), { type = "season", id = seasonId }
    end
  end

  return copyReadyCheckProfile(state.characterDefault), { type = "character" }
end

function Notifications.HandleReadyCheck()
  local seasonId = Dibs.GetCurrentSeasonId and Dibs.GetCurrentSeasonId()
  local profile = Notifications.GetReadyCheckProfile({ seasonId = seasonId })
  if profile.enabled == false or not Notifications.IsEnabled() then return false, "DISABLED" end

  local visibility = profile.visibility or "PERSONAL"
  if not READY_CHECK_VISIBILITIES[visibility] then visibility = "PERSONAL" end
  local messageKey = "NOTIFY_READY_CHECK_PERSONAL"
  local requests = {}
  local playerName = Dibs.GetPlayerName and Dibs.GetPlayerName()

  if visibility == "AUTHORIZED_DETAILS" then
    local permissions = Dibs.Permissions
    local allowed = permissions and type(permissions.Can) == "function"
      and permissions.Can("ledger.operation", playerName) == true
    local history = allowed and Dibs.PreDibs and type(Dibs.PreDibs.GetHistory) == "function"
      and Dibs.PreDibs.GetHistory()
    if allowed and type(history) == "table" and seasonId ~= nil then
      requests = history
      messageKey = "NOTIFY_READY_CHECK_AUTHORIZED"
    else
      visibility = "PERSONAL"
    end
  end

  if visibility == "PERSONAL" then
    local active = Dibs.PreDibs and type(Dibs.PreDibs.GetActiveRequests) == "function"
      and Dibs.PreDibs.GetActiveRequests(playerName)
    if type(active) == "table" then requests = active end
    local personal = {}
    for _, request in ipairs(requests) do
      if type(request) == "table" and samePlayer(request.playerName, playerName) then
        personal[#personal + 1] = request
      end
    end
    requests = personal
  elseif visibility == "RAID_GENERIC" then
    messageKey = "NOTIFY_READY_CHECK_RAID_GENERIC"
  end

  local message
  if visibility == "RAID_GENERIC" then
    message = Dibs.L and Dibs.L[messageKey]
  else
    message = readyCheckText(messageKey,
      readyCheckRecords(requests, seasonId, visibility == "AUTHORIZED_DETAILS"))
  end

  if profile.visual ~= false and type(Dibs.Message) == "function" and message then
    Dibs.Message(message)
  end
  if profile.sound == true then
    local played, reason = playReadyCheckSound()
    if not played then return true, reason end
  end
  return true, visibility
end

function Notifications.GetStatus()
  local state = localState()
  local count = 0
  for _ in pairs(state.seen) do count = count + 1 end
  return { enabled = state.enabled ~= false, seenCount = count }
end

if type(CreateFrame) == "function" then
  local readyCheckFrame = CreateFrame("Frame")
  readyCheckFrame:RegisterEvent("READY_CHECK")
  readyCheckFrame:SetScript("OnEvent", function(_, event)
    if event == "READY_CHECK" then Notifications.HandleReadyCheck() end
  end)
end

function Notifications.Notify(eventId, kind, payload)
  payload = type(payload) == "table" and payload or {}
  eventId = bounded(eventId, 128)
  if eventId == "" or not MESSAGE_KEYS[kind] then return false, "INVALID_NOTIFICATION" end
  if not Notifications.IsEnabled() then return false, "DISABLED" end
  local target = payload.targetPlayer or payload.playerName
  if target and not samePlayer(target, Dibs.GetPlayerName and Dibs.GetPlayerName() or nil) then
    return false, "NOT_LOCAL_PLAYER"
  end
  local state = localState()
  if state.seen[eventId] then return false, "DUPLICATE" end
  state.seen[eventId] = time()
  local text = messageFor(kind, payload)
  if text and type(Dibs.Message) == "function" then Dibs.Message(text) end
  local ids = {}
  for id, timestamp in pairs(state.seen) do ids[#ids + 1] = { id = id, timestamp = timestamp or 0 } end
  table.sort(ids, function(a, b) return a.timestamp < b.timestamp end)
  while #ids > MAX_SEEN do state.seen[ids[1].id] = nil; table.remove(ids, 1) end
  return true
end

return Notifications
