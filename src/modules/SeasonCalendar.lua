--[[
Local seasonal calendar subset. D3 (decided: governance-anchored operational
authority): local writes are verified through the roster-refreshing Identity
boundary cross-checked with Permissions — the same operational authority model
as every other synchronized write path. Remote operations are validated through
the exact same chain and staged as diagnostic candidates by the replication
layer; automatic remote application is not implemented. Delegation and automatic
migration are not implemented.

SERIES updates replace the whole series at its expected revision.
SERIES_FUTURE splits an existing series at data.cutDate into data.successorId
with data.successor as its full rule. A split refuses exceptions at or after
the cut and a cut with no representable earlier range. Whole-series edits refuse
exceptions whose original date, group or instance cannot remain unchanged.
Previously audited exception revisions remain linked to their original series.
An optional SERIES/SERIES_FUTURE operation.exceptionGuard contains seriesId,
originalDate and expectedRevision (0 means absent). It is checked at commit
before the first write; a changed exception returns EXCEPTION_REVISION_CONFLICT.
When writes are available, exact replays remain idempotent even if the exception
subsequently changes.
For SERIES_FUTURE, originalDate must be the cutDate. Unguarded operations
retain their previous behavior.
]]
local Dibs = _G.Dibs
Dibs.SeasonCalendar = Dibs.SeasonCalendar or {}
local Calendar = Dibs.SeasonCalendar

local SCHEMA = 1
local MAX_REVISION = 2147483646
local MAX_OPERATIONS = 10000
-- A 42-day grid contains at most six dates per weekly series. A season may
-- also hold one moved occurrence and one event per operation, independently.
local MAX_MONTH_ROWS = MAX_OPERATIONS * (6 + 1 + 1)
local types = { GROUP = "groups", INSTANCE = "instances", EVENT = "events", EVENT_CANCEL = "events",
  SERIES = "series", SERIES_FUTURE = "series", OCCURRENCE = "occurrences", ASSIGNMENT = "assignments",
  RESPONSE = "responses" }
local allowedFields = {
  GROUP = { name = true },
  INSTANCE = { name = true },
  EVENT = { groupId = true, instanceId = true, date = true, time = true,
    timeBasis = true, duration = true, difficulty = true, kind = true,
    title = true, description = true },
  EVENT_CANCEL = {},
  SERIES = { groupId = true, instanceId = true, startDate = true, endDate = true,
    weekday = true, time = true, timeBasis = true, duration = true, difficulty = true,
    kind = true, title = true, description = true },
  SERIES_FUTURE = { cutDate = true, successorId = true, successor = true },
  OCCURRENCE = { seriesId = true, seriesRevision = true, originalDate = true, cancelled = true,
    date = true, time = true, timeBasis = true, duration = true, difficulty = true, kind = true },
  ASSIGNMENT = { groupId = true, enrollmentId = true, active = true },
  RESPONSE = { enrollmentId = true, eventId = true, seriesId = true, originalDate = true,
    state = true, reason = true },
}
local operationFields = { guildKey = true, seasonId = true, operationId = true,
  entityType = true, entityId = true, expectedRevision = true, data = true, exceptionGuard = true }
local exceptionGuardFields = { seriesId = true, originalDate = true, expectedRevision = true }

local function validId(value)
  return type(value) == "string" and #value >= 1 and #value <= 96
    and value:match("^[%w_%.%-:]+$") ~= nil
end

local function validText(value, maximum)
  return type(value) == "string" and #value > 0 and #value <= maximum
    and value:match("%S") ~= nil and not value:find("[%c]")
end

local function integer(value, low, high)
  return type(value) == "number" and value == math.floor(value) and value >= low and value <= high
end

local function fieldsOnly(value, allowed)
  if type(value) ~= "table" then return false end
  for key in pairs(value) do if not allowed[key] then return false end end
  return true
end

local function equal(a, b)
  if type(a) ~= type(b) then return false end
  if type(a) ~= "table" then return a == b end
  for key, value in pairs(a) do if not equal(value, b[key]) then return false end end
  for key in pairs(b) do if a[key] == nil then return false end end
  return true
end

local function validSchedule(data)
  local hour = type(data.time) == "string" and data.time:match("^([0-2][0-9]):[0-5][0-9]$")
  return hour ~= nil and tonumber(hour) <= 23 and validText(data.timeBasis, 80)
    and integer(data.duration, 1, 1440)
    and (data.difficulty == "NORMAL" or data.difficulty == "HEROIC" or data.difficulty == "MYTHIC")
end

-- FR-081: guild events share the EVENT/SERIES entities with a kind
-- discriminator. Validation is conditional, never weakened: RAID (the default
-- when kind is absent, which is exactly what pre-FR-081 data carries) keeps
-- the raid contract whole, GUILD requires a bounded title, allows a bounded
-- description and forbids every raid-only field outright.
local function validTimetable(data)
  local hour = type(data.time) == "string" and data.time:match("^([0-2][0-9]):[0-5][0-9]$")
  return hour ~= nil and tonumber(hour) <= 23 and validText(data.timeBasis, 80)
    and integer(data.duration, 1, 1440)
end

local function eventKind(data)
  return data.kind == nil and "RAID" or data.kind
end

-- Event/series shape for the given discriminator. References (groupId,
-- instanceId) are validated structurally here and resolved contextually at
-- commit; the raid contract is unchanged for kind RAID.
local function validKindShape(data)
  local kind = eventKind(data)
  if kind == "RAID" then
    if data.title ~= nil or data.description ~= nil then return false end
    return validId(data.groupId) and validId(data.instanceId) and validSchedule(data)
  end
  if kind ~= "GUILD" then return false end
  if data.groupId ~= nil or data.instanceId ~= nil or data.difficulty ~= nil then return false end
  if not validText(data.title, 120) then return false end
  if data.description ~= nil and not validText(data.description, 2000) then return false end
  return validTimetable(data)
end

-- Occurrence overrides never carry titles or descriptions: those live on the
-- series. The kind mirrors the series kind so structural validation can
-- discriminate without context; commit cross-checks the mirror exactly.
local function validOccurrenceShape(data)
  if data.cancelled then
    return data.date == nil and data.time == nil and data.timeBasis == nil
      and data.duration == nil and data.difficulty == nil and data.kind == nil
  end
  local kind = eventKind(data)
  if kind == "RAID" then return validSchedule(data) end
  if kind ~= "GUILD" then return false end
  if data.difficulty ~= nil then return false end
  return validTimetable(data)
end

-- Deterministic response identity: the same responder writing about the same
-- logical occurrence derives the same entity key on every client, so replays
-- and convergence never depend on a locally generated identifier.
local function responseOccurrenceKey(data)
  if type(data) ~= "table" then return nil end
  if data.seriesId == nil and data.originalDate == nil and validId(data.eventId) then
    return "event:" .. data.eventId
  end
  if data.eventId == nil and validId(data.seriesId)
    and type(data.originalDate) == "string" and #data.originalDate == 10 then
    return "series:" .. data.seriesId .. ":" .. data.originalDate
  end
  return nil
end

local function validateInput(operation)
  if not fieldsOnly(operation, operationFields) or not validText(operation.guildKey, 256)
    or not validId(operation.seasonId) or not validId(operation.operationId)
    or type(operation.entityType) ~= "string" or not types[operation.entityType]
    or not integer(operation.expectedRevision, 0, MAX_REVISION - 1)
    or not fieldsOnly(operation.data, allowedFields[operation.entityType]) then
    return nil, "INVALID_OPERATION"
  end
  local data, kind = operation.data, operation.entityType
  local guard = operation.exceptionGuard
  if guard ~= nil then
    local civil = Dibs.RaidCalendar
    if (kind ~= "SERIES" and kind ~= "SERIES_FUTURE") or operation.expectedRevision == 0
      or not fieldsOnly(guard, exceptionGuardFields) or guard.seriesId ~= operation.entityId
      or not integer(guard.expectedRevision, 0, MAX_REVISION) then return nil, "INVALID_OPERATION" end
    if not civil or type(civil.ValidateDate) ~= "function" then return nil, "CALENDAR_UNAVAILABLE" end
    if civil.ValidateDate(guard.originalDate) ~= true
      or (kind == "SERIES_FUTURE" and guard.originalDate ~= data.cutDate) then
      return nil, "INVALID_OPERATION"
    end
  end
  if kind == "OCCURRENCE" then
    if not validId(data.seriesId) or type(data.originalDate) ~= "string"
      or #data.originalDate ~= 10
      or operation.entityId ~= data.seriesId .. "#" .. data.originalDate then return nil, "INVALID_OPERATION" end
  elseif kind == "RESPONSE" then
    local occurrenceKey = responseOccurrenceKey(data)
    if not validId(data.enrollmentId) or not occurrenceKey
      or operation.entityId ~= data.enrollmentId .. ":at:" .. occurrenceKey
      or #operation.entityId > 256 or not operation.entityId:match("^[%w_%.%-:]+$") then
      return nil, "INVALID_OPERATION"
    end
  elseif not validId(operation.entityId) then return nil, "INVALID_OPERATION" end
  if kind == "GROUP" or kind == "INSTANCE" then
    if not validText(data.name, 80) then return nil, "INVALID_DATA" end
  elseif kind == "ASSIGNMENT" then
    if not validId(data.groupId) or not validId(data.enrollmentId)
      or type(data.active) ~= "boolean" then return nil, "INVALID_DATA" end
  elseif kind == "RESPONSE" then
    if data.state ~= "CONFIRMED" and data.state ~= "ABSENT" and data.state ~= "TENTATIVE" then
      return nil, "INVALID_DATA"
    end
    if data.state == "CONFIRMED" then
      if data.reason ~= nil then return nil, "INVALID_DATA" end
    elseif not validText(data.reason, 200) then return nil, "INVALID_DATA" end
    if data.seriesId ~= nil then
      local civil = Dibs.RaidCalendar
      if not civil or type(civil.ValidateDate) ~= "function" then return nil, "CALENDAR_UNAVAILABLE" end
      if civil.ValidateDate(data.originalDate) ~= true then return nil, "INVALID_DATA" end
    end
  elseif kind == "EVENT_CANCEL" then
    -- The prior event is retained as a revisioned tombstone.
  elseif kind == "SERIES_FUTURE" then
    local civil = Dibs.RaidCalendar
    if not civil or type(civil.ValidateDate) ~= "function" then return nil, "CALENDAR_UNAVAILABLE" end
    if not validId(data.successorId) or data.successorId == operation.entityId
      or civil.ValidateDate(data.cutDate) ~= true
      or type(data.successor) ~= "table" or data.successor.startDate ~= data.cutDate then
      return nil, "INVALID_DATA"
    end
    local valid = validateInput({ guildKey = operation.guildKey, seasonId = operation.seasonId,
      operationId = operation.operationId, entityType = "SERIES", entityId = data.successorId,
      expectedRevision = 0, data = data.successor })
    if not valid then return nil, "INVALID_DATA" end
  else
    local civil = Dibs.RaidCalendar
    if not civil or type(civil.ValidateDate) ~= "function" then return nil, "CALENDAR_UNAVAILABLE" end
    if kind == "OCCURRENCE" then
      if civil.ValidateDate(data.originalDate) ~= true
        or not integer(data.seriesRevision, 1, MAX_REVISION) or type(data.cancelled) ~= "boolean" then
        return nil, "INVALID_DATA"
      end
      if not data.cancelled and civil.ValidateDate(data.date) ~= true then return nil, "INVALID_DATA" end
      if not validOccurrenceShape(data) then return nil, "INVALID_DATA" end
    else
      if not validKindShape(data) then return nil, "INVALID_DATA" end
      if kind == "EVENT" then
        if civil.ValidateDate(data.date) ~= true then return nil, "INVALID_DATA" end
      elseif civil.ValidateDate(data.startDate) ~= true
        or (data.endDate ~= nil and (civil.ValidateDate(data.endDate) ~= true or data.endDate < data.startDate))
        or not integer(data.weekday, 1, 7) then return nil, "INVALID_DATA" end
    end
  end
  return true
end

local function seriesContains(rule, date)
  local civil = Dibs.RaidCalendar
  return type(civil.GetWeekday) == "function" and date >= rule.startDate
    and (rule.endDate == nil or date <= rule.endDate)
    and civil.GetWeekday(date) == rule.weekday
end

local function validPartition(rule, record)
  local civil = Dibs.RaidCalendar
  local first, after = record.partitionStart, record.partitionEndExclusive
  if first ~= nil and civil.ValidateDate(first) ~= true then return false end
  if after ~= nil and civil.ValidateDate(after) ~= true then return false end
  if first and after and first >= after then return false end
  if first and rule.startDate < first then return false end
  if after and (not rule.endDate or rule.endDate >= after) then return false end
  return true
end

local function checkExceptionGuard(context, operation)
  local guard = operation.exceptionGuard
  if guard == nil then return true end
  local season = context.store and context.store.seasons[operation.seasonId]
  if type(season) ~= "table" or type(season.series) ~= "table"
    or (season.occurrences ~= nil and type(season.occurrences) ~= "table") then
    return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
  end
  local series = season.series[guard.seriesId]
  if type(series) ~= "table" or series.id ~= guard.seriesId
    or series.guildKey ~= context.guildKey or series.seasonId ~= operation.seasonId
    or not integer(series.revision, 1, MAX_REVISION) or series.exceptions ~= nil then
    return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
  end
  local validSeries = validateInput({ guildKey = context.guildKey, seasonId = operation.seasonId,
    operationId = "reference", entityType = "SERIES", entityId = guard.seriesId,
    expectedRevision = 0, data = series.data })
  if not validSeries or not validPartition(series.data, series) then
    return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
  end
  if series.revision ~= operation.expectedRevision then return nil, "REVISION_CONFLICT" end
  local civil = Dibs.RaidCalendar
  if type(civil.GetWeekday) ~= "function" then return nil, "CALENDAR_UNAVAILABLE" end
  if not seriesContains(series.data, guard.originalDate) then return nil, "OCCURRENCE_NOT_FOUND" end
  local id = guard.seriesId .. "#" .. guard.originalDate
  local record = season.occurrences and season.occurrences[id]
  if record ~= nil then
    if type(record) ~= "table" or record.id ~= id or record.guildKey ~= context.guildKey
      or record.seasonId ~= operation.seasonId or not integer(record.revision, 1, MAX_REVISION) then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    local valid = validateInput({ guildKey = context.guildKey, seasonId = operation.seasonId,
      operationId = "reference", entityType = "OCCURRENCE", entityId = id,
      expectedRevision = 0, data = record.data })
    if not valid or record.data.seriesRevision > series.revision then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
  end
  if (record and record.revision or 0) ~= guard.expectedRevision then
    return nil, "EXCEPTION_REVISION_CONFLICT"
  end
  return true
end

local function retainedExceptions(season, context, operation, current, replacement, cutDate)
  local retained, count = {}, 0
  for id, record in pairs(season.occurrences or {}) do
    count = count + 1
    if count > MAX_OPERATIONS then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
    if type(record) ~= "table" or record.id ~= id or record.guildKey ~= context.guildKey
      or record.seasonId ~= operation.seasonId or not integer(record.revision, 1, MAX_REVISION) then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    local valid = validateInput({ guildKey = context.guildKey, seasonId = operation.seasonId,
      operationId = "reference", entityType = "OCCURRENCE", entityId = id,
      expectedRevision = 0, data = record.data })
    if not valid then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
    local data = record.data
    if data.seriesId == operation.entityId then
      if data.seriesRevision > current.revision or not seriesContains(current.data, data.originalDate) then
        return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
      end
      if (cutDate and data.originalDate >= cutDate) or not seriesContains(replacement, data.originalDate)
        or replacement.groupId ~= current.data.groupId or replacement.instanceId ~= current.data.instanceId then
        return nil, "EXCEPTION_CONFLICT"
      end
      retained[#retained + 1] = { id = id, revision = record.revision, seriesRevision = data.seriesRevision }
    end
  end
  table.sort(retained, function(a, b) return a.id < b.id end)
  return retained
end

local function ready()
  if Dibs.DeveloperSandbox and Dibs.DeveloperSandbox.IsActive
    and Dibs.DeveloperSandbox.IsActive() then return nil, "SANDBOX_UNSUPPORTED" end
  if type(IsInGuild) ~= "function" or IsInGuild() ~= true
    or type(GetGuildInfo) ~= "function" then return nil, "GUILD_UNAVAILABLE" end
  local guildName = GetGuildInfo("player")
  if not validText(guildName, 128) or type(Dibs.GetGuildKey) ~= "function"
    or type(Dibs.GetDB) ~= "function" then return nil, "GUILD_UNAVAILABLE" end
  local guildKey = Dibs.GetGuildKey()
  if not validText(guildKey, 256) or guildKey:find(":no%-guild:") then
    return nil, "GUILD_UNAVAILABLE"
  end
  -- GetDB can discover a future schema and switch to a read-only recovery DB.
  local dbOk, db = pcall(Dibs.GetDB)
  if not dbOk or type(db) ~= "table" then return nil, "STORAGE_UNAVAILABLE" end
  local status = Dibs.GetPersistenceStatus and Dibs.GetPersistenceStatus()
  if type(status) ~= "table" or status.readOnly ~= false then return nil, "PERSISTENCE_READ_ONLY" end
  local roster = Dibs.SeasonalRoster
  if not roster or type(roster.CheckReady) ~= "function" then return nil, "ROSTER_UNAVAILABLE" end
  local ok, reason = roster.CheckReady()
  if ok ~= true then return nil, reason or "ROSTER_UNAVAILABLE" end
  if type(Dibs.DeepCopy) ~= "function" then return nil, "STORAGE_UNAVAILABLE" end
  local checked, checkedDB = pcall(Dibs.GetDB)
  status = Dibs.GetPersistenceStatus and Dibs.GetPersistenceStatus()
  if type(status) ~= "table" or status.readOnly ~= false then return nil, "PERSISTENCE_READ_ONLY" end
  if not checked or checkedDB ~= db or Dibs.GetGuildKey() ~= guildKey then return nil, "GUILD_SCOPE_CHANGED" end
  local store = db.seasonCalendar
  if store ~= nil and (type(store) ~= "table" or store.schema ~= SCHEMA
    or store.guildKey ~= guildKey or type(store.seasons) ~= "table"
    or type(store.operations) ~= "table" or type(store.audit) ~= "table"
    or not integer(store.operationCount, 0, MAX_OPERATIONS)) then
    return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
  end
  return { db = db, guildKey = guildKey, store = store }
end

local function resolvedRosterMember(name)
  local identity = Dibs.Identity
  if type(name) ~= "string" or name == "" or not identity
    or type(identity.ResolveRosterMember) ~= "function"
    or type(identity.RefreshRoster) ~= "function" then
    return nil, "AUTHORITY_UNAVAILABLE"
  end
  local refreshOk, fresh = pcall(identity.RefreshRoster)
  if not refreshOk or fresh ~= true then return nil, "AUTHORITY_UNAVAILABLE" end
  local ok, member = pcall(identity.ResolveRosterMember, name)
  if not ok or type(member) ~= "table" or member.status ~= "RESOLVED"
    or not validText(member.memberKey, 96) or not validText(member.displayName, 96)
    or not integer(member.rankIndex, 0, 9) then return nil, "AUTHORITY_UNAVAILABLE" end
  if type(identity.GetRosterSnapshot) ~= "function" then return nil, "AUTHORITY_UNAVAILABLE" end
  local rosterOk, roster = pcall(identity.GetRosterSnapshot)
  if not rosterOk or type(roster) ~= "table" then return nil, "AUTHORITY_UNAVAILABLE" end
  local matches = 0
  for _, candidate in ipairs(roster) do
    if candidate.memberKey == member.memberKey then matches = matches + 1 end
  end
  if matches ~= 1 then return nil, "AUTHORITY_UNAVAILABLE" end
  return member
end

local function verifiedActor(name)
  local permissions = Dibs.Permissions
  if not permissions or type(permissions.GetGuildRole) ~= "function" then
    return nil, "AUTHORITY_UNAVAILABLE"
  end
  local member, reason = resolvedRosterMember(name)
  if not member then return nil, reason end
  local roleOk, role = pcall(permissions.GetGuildRole, member.displayName)
  if not roleOk then return nil, "AUTHORITY_UNAVAILABLE" end
  if role ~= "gm" and role ~= "officer" then return nil, "GUILD_ADMIN_REQUIRED" end
  if role == "gm" and member.rankIndex ~= 0 then return nil, "AUTHORITY_UNAVAILABLE" end
  return member.memberKey
end

-- FR-082: attendance responses are written by their owner, a non-privileged
-- seasonal participant. The roster-refreshing resolution is identical to the
-- privileged chain; only the privilege check differs. The enrollment owner
-- binding itself is verified inside validate against current data on every
-- write, including idempotent replays.
local function verifiedRespondent(name)
  local member, reason = resolvedRosterMember(name)
  if not member then return nil, reason end
  return member.memberKey
end

local function validate(operation, sender)
  local context, reason = ready()
  if not context then return nil, reason end
  local actor
  if operation.entityType == "RESPONSE" then
    actor, reason = verifiedRespondent(sender)
  else
    actor, reason = verifiedActor(sender)
  end
  if not actor then return nil, reason end
  local valid, inputReason = validateInput(operation)
  if not valid then return nil, inputReason end
  if operation.guildKey ~= context.guildKey then return nil, "INVALID_OPERATION" end
  local seasonStore = context.db.seasonalRoster
  local season = type(seasonStore) == "table" and type(seasonStore.seasons) == "table"
    and seasonStore.seasons[operation.seasonId]
  if type(season) ~= "table" or type(season.revisions) ~= "table"
    or not integer(season.currentRevision, 1, MAX_REVISION)
    or type(season.revisions[tostring(season.currentRevision)]) ~= "table" then
    return nil, "SEASON_NOT_FOUND"
  end
  if type(Dibs.SeasonalRoster.GetSeasonLifecycle) ~= "function" then return nil, "SEASON_STATE_UNAVAILABLE" end
  local lifecycle = Dibs.SeasonalRoster.GetSeasonLifecycle(operation.seasonId)
  if type(lifecycle) ~= "table" or lifecycle.readOnly ~= false then return nil, "SEASON_READ_ONLY" end

  local data = operation.data
  local store = context.store
  local savedSeason = store and store.seasons[operation.seasonId]
  if savedSeason ~= nil and (type(savedSeason) ~= "table"
    or type(savedSeason.groups) ~= "table" or type(savedSeason.instances) ~= "table"
    or type(savedSeason.events) ~= "table"
    or (savedSeason.series ~= nil and type(savedSeason.series) ~= "table")
    or (savedSeason.occurrences ~= nil and type(savedSeason.occurrences) ~= "table")
    or (savedSeason.assignments ~= nil and type(savedSeason.assignments) ~= "table")
    or (savedSeason.responses ~= nil and type(savedSeason.responses) ~= "table")) then
    return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
  end
  local prior = store and store.operations[operation.operationId]
  if prior ~= nil then
    if type(prior) ~= "table" or prior.actor ~= actor or not equal(prior.operation, operation) then
      return nil, "OPERATION_CONFLICT"
    end
    return { replay = true, revision = operation.expectedRevision + 1, actor = actor, context = context }
  end
  if store and store.operationCount >= MAX_OPERATIONS then return nil, "CALENDAR_FULL" end
  local collection = savedSeason and savedSeason[types[operation.entityType]]
  local current = collection and collection[operation.entityId]
  if current ~= nil and (type(current) ~= "table" or not integer(current.revision, 1, MAX_REVISION)
    or current.guildKey ~= context.guildKey or current.seasonId ~= operation.seasonId
    or current.id ~= operation.entityId or type(current.data) ~= "table") then
    return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
  end
  if (current and current.revision or 0) ~= operation.expectedRevision then return nil, "REVISION_CONFLICT" end
  if operation.entityType == "EVENT" or operation.entityType == "EVENT_CANCEL" then
    if current and current.cancelled ~= nil and type(current.cancelled) ~= "boolean" then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    if current and current.cancelled then return nil, "EVENT_CANCELLED" end
    -- FR-081: kind is immutable on edit. Exceptions of a series mirror it and
    -- punctual events keep one coherent shape; reclassifying means cancelling
    -- and recreating, which preserves honest audit evidence.
    if operation.entityType == "EVENT" and current
      and eventKind(current.data) ~= eventKind(data) then return nil, "INVALID_DATA" end
    if operation.entityType == "EVENT_CANCEL" then
      if not current then return nil, "REFERENCE_NOT_FOUND" end
      local validCurrent = validateInput({ guildKey = context.guildKey, seasonId = operation.seasonId,
        operationId = "reference", entityType = "EVENT", entityId = operation.entityId,
        expectedRevision = 0, data = current.data })
      if not validCurrent then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
    end
  end
  local retained, splitOldData
  if (operation.entityType == "SERIES" and current) or operation.entityType == "SERIES_FUTURE" then
    if not current then return nil, "REFERENCE_NOT_FOUND" end
    local civil = Dibs.RaidCalendar
    local validCurrent = validateInput({ guildKey = context.guildKey, seasonId = operation.seasonId,
      operationId = "reference", entityType = "SERIES", entityId = operation.entityId,
      expectedRevision = 0, data = current.data })
    if not validCurrent or current.exceptions ~= nil or not civil or type(civil.GetWeekday) ~= "function"
      or not validPartition(current.data, current) then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    if operation.exceptionGuard and not seriesContains(current.data, operation.exceptionGuard.originalDate) then
      return nil, "OCCURRENCE_NOT_FOUND"
    end
    local replacement, cutDate = data, nil
    if eventKind(data) ~= eventKind(current.data) then return nil, "INVALID_DATA" end
    if operation.entityType == "SERIES_FUTURE" then
      cutDate = data.cutDate
      if not seriesContains(current.data, cutDate) then return nil, "OCCURRENCE_NOT_FOUND" end
      if type(civil.AddDays) ~= "function" then return nil, "CALENDAR_UNAVAILABLE" end
      local oldEnd = civil.AddDays(cutDate, -1)
      if not oldEnd or oldEnd < current.data.startDate then return nil, "SPLIT_REQUIRES_PRIOR_RANGE" end
      if collection[data.successorId] ~= nil then return nil, "SERIES_ID_CONFLICT" end
      if not validPartition(data.successor, { partitionStart = cutDate,
        partitionEndExclusive = current.partitionEndExclusive }) then return nil, "SERIES_PARTITION_CONFLICT" end
      splitOldData = Dibs.DeepCopy(current.data)
      splitOldData.endDate = oldEnd
      replacement = splitOldData
    elseif not validPartition(replacement, current) then
      return nil, "SERIES_PARTITION_CONFLICT"
    end
    retained, reason = retainedExceptions(savedSeason, context, operation, current, replacement, cutDate)
    if not retained then return nil, reason end
  end
  if operation.entityType == "OCCURRENCE" then
    local series = savedSeason and savedSeason.series and savedSeason.series[data.seriesId]
    if not series then return nil, "REFERENCE_NOT_FOUND" end
    if type(series) ~= "table" or series.guildKey ~= context.guildKey
      or series.seasonId ~= operation.seasonId or series.id ~= data.seriesId
      or not integer(series.revision, 1, MAX_REVISION) or type(series.data) ~= "table"
      or series.exceptions ~= nil then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    if series.revision ~= data.seriesRevision then return nil, "SERIES_REVISION_CONFLICT" end
    local rule, civil = series.data, Dibs.RaidCalendar
    local validRule = validateInput({ guildKey = context.guildKey, seasonId = operation.seasonId,
      operationId = "reference", entityType = "SERIES", entityId = data.seriesId,
      expectedRevision = 0, data = rule })
    -- FR-081: the occurrence kind mirror must match the series exactly;
    -- raid reference resolution applies only to raid series.
    -- Cancelled occurrences carry no schedule shape at all, so there is
    -- nothing to mirror; the kind cross-check applies to shaped exceptions.
    if validRule and not data.cancelled and eventKind(rule) ~= eventKind(data) then
      return nil, "INVALID_DATA"
    end
    if not validRule or type(civil.GetWeekday) ~= "function" or not validPartition(rule, series) then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    if eventKind(rule) == "RAID" then
      local group = savedSeason.groups[rule.groupId]
      local instance = savedSeason.instances[rule.instanceId]
      if type(group) ~= "table" or group.guildKey ~= context.guildKey
        or group.seasonId ~= operation.seasonId or group.id ~= rule.groupId
        or type(instance) ~= "table" or instance.guildKey ~= context.guildKey
        or instance.seasonId ~= operation.seasonId or instance.id ~= rule.instanceId then
        return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
      end
    end
    if data.originalDate < rule.startDate or (rule.endDate and data.originalDate > rule.endDate)
      or civil.GetWeekday(data.originalDate) ~= rule.weekday then return nil, "OCCURRENCE_NOT_FOUND" end
  end
  if operation.entityType == "ASSIGNMENT" and current
    and (current.data.groupId ~= data.groupId or current.data.enrollmentId ~= data.enrollmentId) then
    return nil, "ASSIGNMENT_ID_CONFLICT"
  end
  if operation.entityType == "EVENT" or operation.entityType == "EVENT_CANCEL" or operation.entityType == "SERIES"
    or operation.entityType == "SERIES_FUTURE"
    or operation.entityType == "ASSIGNMENT" then
    local references = operation.entityType == "SERIES_FUTURE" and data.successor
      or operation.entityType == "EVENT_CANCEL" and current.data or data
    -- FR-081: guild events carry no raid references at all — resolution is
    -- skipped for them rather than weakened, since the fields are forbidden
    -- structurally and cannot exist to resolve.
    if operation.entityType == "ASSIGNMENT" or eventKind(references) == "RAID" then
      local group = savedSeason and savedSeason.groups[references.groupId]
      local instance = operation.entityType ~= "ASSIGNMENT" and savedSeason and savedSeason.instances[references.instanceId]
      if not group or (operation.entityType ~= "ASSIGNMENT" and not instance) then return nil, "REFERENCE_NOT_FOUND" end
      if type(group) ~= "table" or group.guildKey ~= context.guildKey
        or group.seasonId ~= operation.seasonId or group.id ~= references.groupId
        or not integer(group.revision, 1, MAX_REVISION) or type(group.data) ~= "table" then
        return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
      end
      if operation.entityType ~= "ASSIGNMENT" and (type(instance) ~= "table" or instance.guildKey ~= context.guildKey
        or instance.seasonId ~= operation.seasonId or instance.id ~= references.instanceId
        or not integer(instance.revision, 1, MAX_REVISION) or type(instance.data) ~= "table") then
        return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
      end
    end
  end
  if operation.entityType == "ASSIGNMENT" then
    local enrollment = type(season.enrollments) == "table" and season.enrollments[data.enrollmentId]
    if type(enrollment) ~= "table" or enrollment.enrollmentId ~= data.enrollmentId
      or enrollment.seasonId ~= operation.seasonId then return nil, "ENROLLMENT_NOT_FOUND" end
    for id, assignment in pairs(collection or {}) do
      if id ~= operation.entityId and type(assignment) == "table" and type(assignment.data) == "table"
        and assignment.data.groupId == data.groupId and assignment.data.enrollmentId == data.enrollmentId then
        return nil, "ASSIGNMENT_ALREADY_EXISTS"
      end
    end
  end
  if operation.entityType == "RESPONSE" then
    local enrollment = type(season.enrollments) == "table" and season.enrollments[data.enrollmentId]
    if type(enrollment) ~= "table" or enrollment.enrollmentId ~= data.enrollmentId
      or enrollment.seasonId ~= operation.seasonId then return nil, "ENROLLMENT_NOT_FOUND" end
    if enrollment.status ~= "APPROVED" then return nil, "ENROLLMENT_NOT_APPROVED" end
    if enrollment.ownerCharacterKey ~= actor then return nil, "OWNER_MISMATCH" end
    if data.eventId ~= nil then
      local event = savedSeason and savedSeason.events and savedSeason.events[data.eventId]
      if type(event) ~= "table" or event.guildKey ~= context.guildKey
        or event.seasonId ~= operation.seasonId or event.id ~= data.eventId
        or not integer(event.revision, 1, MAX_REVISION) then return nil, "REFERENCE_NOT_FOUND" end
      if event.cancelled then return nil, "EVENT_CANCELLED" end
    else
      local series = savedSeason and savedSeason.series and savedSeason.series[data.seriesId]
      if type(series) ~= "table" or series.guildKey ~= context.guildKey
        or series.seasonId ~= operation.seasonId or series.id ~= data.seriesId
        or not integer(series.revision, 1, MAX_REVISION) or type(series.data) ~= "table" then
        return nil, "REFERENCE_NOT_FOUND"
      end
      local civil, rule = Dibs.RaidCalendar, series.data
      if not civil or type(civil.GetWeekday) ~= "function" then return nil, "CALENDAR_UNAVAILABLE" end
      if data.originalDate < rule.startDate or (rule.endDate and data.originalDate > rule.endDate)
        or civil.GetWeekday(data.originalDate) ~= rule.weekday then return nil, "OCCURRENCE_NOT_FOUND" end
      local exception = savedSeason.occurrences and savedSeason.occurrences[data.seriesId .. "#" .. data.originalDate]
      if exception and exception.data and exception.data.cancelled then return nil, "EVENT_CANCELLED" end
    end
  end
  if not current or operation.entityType == "SERIES_FUTURE" then
    local count = 0
    for _ in pairs(collection or {}) do
      count = count + 1
      if count >= MAX_OPERATIONS then return nil, "CALENDAR_FULL" end
    end
  end
  return { revision = operation.expectedRevision + 1, actor = actor, context = context,
    retainedExceptions = retained, splitOldData = splitOldData }
end

-- D3 (2026-12-23, governance-anchored authority): writes are available when
-- the authority infrastructure exists. Every operation is still verified
-- individually by validate()/verifiedActor through the roster-refreshing
-- Identity boundary cross-checked with Permissions, the same operational
-- authority model as every other synchronized write path; no second
-- authority path is created. Authority unavailability fails closed.
local function localWriteAvailability()
  local identity, permissions = Dibs.Identity, Dibs.Permissions
  if type(identity) ~= "table" or type(identity.RefreshRoster) ~= "function"
    or type(identity.ResolveRosterMember) ~= "function" or type(identity.GetRosterSnapshot) ~= "function"
    or type(permissions) ~= "table" or type(permissions.GetGuildRole) ~= "function" then
    return false, "AUTHORITY_UNAVAILABLE"
  end
  return true
end

-- Availability is independent of cached roles; false means no local operation can commit.
function Calendar.GetLocalWriteAvailability()
  return localWriteAvailability()
end

-- D3: a received operation is validated through the exact same chain as a
-- local one — structural validation, guild/season scoping, revision and
-- idempotent-replay checks, and the roster-refreshing verification that the
-- transport sender is a current gm or officer. Nothing is applied here;
-- validation is read-only evidence for the replication layer.
function Calendar.ValidateReceivedOperation(operation, transportSender)
  if not validText(transportSender, 96) then return nil, "AUTHORITY_UNAVAILABLE" end
  local available, unavailableReason = localWriteAvailability()
  if not available then return nil, unavailableReason end
  local valid, reason = validateInput(operation)
  if not valid then return nil, reason end
  local result, validateReason = validate(operation, transportSender)
  if not result then return nil, validateReason end
  return { actor = result.actor, revision = result.revision, replay = result.replay == true }
end

-- Shared commit tail for local and validated remote operations. The result of
-- validate() carries the verified actor, the CAS-checked revision and the
-- guarded precomputed mutations; this tail re-verifies the structural guards
-- against live state before mutating, so it is safe for both origins.
local function commitValidatedOperation(operation, result)
  if type(Dibs.GetTimestamp) ~= "function" then return nil, "TIME_UNAVAILABLE" end
  local ok, timestamp = pcall(Dibs.GetTimestamp)
  if not ok or not integer(timestamp, 0, 9007199254740991) then return nil, "TIME_UNAVAILABLE" end
  local context = result.context
  local store = context.store
    or { schema = SCHEMA, guildKey = context.guildKey, seasons = {}, operations = {}, audit = {}, operationCount = 0 }
  local season = store.seasons[operation.seasonId] or { groups = {}, instances = {}, events = {} }
  local entityType = types[operation.entityType]
  local entities = season[entityType] or {}
  local before = entities[operation.entityId]
  local updated = before and (operation.entityType == "SERIES" or operation.entityType == "SERIES_FUTURE"
    or operation.entityType == "EVENT_CANCEL")
    and Dibs.DeepCopy(before) or {
      guildKey = context.guildKey, seasonId = operation.seasonId, id = operation.entityId,
    }
  updated.revision = result.revision
  updated.data = Dibs.DeepCopy(result.splitOldData or (operation.entityType == "EVENT_CANCEL" and before.data) or operation.data)
  if operation.entityType == "EVENT_CANCEL" then updated.cancelled = true end
  local successor
  if operation.entityType == "SERIES_FUTURE" then
    successor = { guildKey = context.guildKey, seasonId = operation.seasonId,
      id = operation.data.successorId, revision = 1, data = Dibs.DeepCopy(operation.data.successor),
      partitionStart = operation.data.cutDate, partitionEndExclusive = before.partitionEndExclusive }
    updated.partitionEndExclusive = operation.data.cutDate
  end
  local savedOperation = { actor = result.actor, operation = Dibs.DeepCopy(operation) }
  local auditEntry = {
    operationId = operation.operationId, actor = result.actor, guildKey = context.guildKey,
    seasonId = operation.seasonId, entityType = operation.entityType, entityId = operation.entityId,
    revision = result.revision, before = before and Dibs.DeepCopy(before) or nil,
    after = Dibs.DeepCopy(updated),
    retainedExceptions = result.retainedExceptions, successor = successor and Dibs.DeepCopy(successor) or nil,
    timestamp = timestamp,
  }
  local checked, liveDB = pcall(Dibs.GetDB)
  local status = Dibs.GetPersistenceStatus and Dibs.GetPersistenceStatus()
  if not checked or liveDB ~= context.db or Dibs.GetGuildKey() ~= context.guildKey
    or context.db.seasonCalendar ~= context.store then return nil, "GUILD_SCOPE_CHANGED" end
  if type(status) ~= "table" or status.readOnly ~= false then return nil, "PERSISTENCE_READ_ONLY" end
  local isSeriesEdit = (operation.entityType == "SERIES" and before ~= nil)
    or operation.entityType == "SERIES_FUTURE"
  if isSeriesEdit or operation.entityType == "OCCURRENCE" then
    if context.store ~= store or store.seasons[operation.seasonId] ~= season then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    if store.operations[operation.operationId] ~= nil then return nil, "OPERATION_CONFLICT" end
    if not integer(store.operationCount, 0, MAX_OPERATIONS) then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
    if store.operationCount >= MAX_OPERATIONS then return nil, "CALENDAR_FULL" end
  end
  local guarded, guardReason = checkExceptionGuard(context, operation)
  if not guarded then return nil, guardReason end
  if isSeriesEdit then
    if type(season.series) ~= "table" or season.series ~= entities
      or season.series[operation.entityId] ~= before
      or before.revision ~= operation.expectedRevision then return nil, "REVISION_CONFLICT" end
    if successor and season.series[successor.id] ~= nil then return nil, "SERIES_ID_CONFLICT" end
    if season.occurrences ~= nil and type(season.occurrences) ~= "table" then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    local retained, retainedReason = retainedExceptions(season, context, operation, before,
      result.splitOldData or operation.data,
      operation.entityType == "SERIES_FUTURE" and operation.data.cutDate or nil)
    if not retained then return nil, retainedReason end
    if not equal(retained, result.retainedExceptions) then return nil, "EXCEPTION_SET_CHANGED" end
  elseif operation.entityType == "OCCURRENCE" then
    local data = operation.data
    local guarded, guardReason = checkExceptionGuard(context, {
      seasonId = operation.seasonId, entityId = data.seriesId, expectedRevision = data.seriesRevision,
      exceptionGuard = { seriesId = data.seriesId, originalDate = data.originalDate,
        expectedRevision = operation.expectedRevision },
    })
    if not guarded then
      if guardReason == "REVISION_CONFLICT" then return nil, "SERIES_REVISION_CONFLICT" end
      if guardReason == "EXCEPTION_REVISION_CONFLICT" then return nil, "REVISION_CONFLICT" end
      return nil, guardReason
    end
    entities = season.occurrences or {}
  end
  entities[operation.entityId] = updated
  if successor then entities[successor.id] = successor end
  season[entityType] = entities
  store.seasons[operation.seasonId] = season
  store.operations[operation.operationId] = savedOperation
  store.operationCount = store.operationCount + 1
  store.audit[#store.audit + 1] = auditEntry
  context.db.seasonCalendar = store
  return { revision = result.revision, idempotent = false }
end

-- Do not trust a cached role, including for idempotent replays.
function Calendar.ApplyLocalOperation(operation)
  local available, unavailableReason = localWriteAvailability()
  if not available then return nil, unavailableReason end
  local name = Dibs.GetPlayerName and Dibs.GetPlayerName()
  local result, reason = validate(operation, name)
  if not result then return nil, reason end
  if result.replay then return { revision = result.revision, idempotent = true } end
  local committed, commitReason = commitValidatedOperation(operation, result)
  if not committed then return nil, commitReason end
  if Dibs.SyncV2 and type(Dibs.SyncV2.BroadcastSeasonCalendarOperationDigest) == "function" then
    pcall(Dibs.SyncV2.BroadcastSeasonCalendarOperation, operation.operationId)
  end
  return committed
end

-- FR-082/T115: a received operation that passed the full validation chain is
-- applied through the exact same commit tail as a local write. The actor is
-- the roster-verified transport sender, never the local player; nothing is
-- rebroadcast (no relay). Revision conflicts surface as validation failures
-- and are never silently overwritten.
function Calendar.ApplyRemoteOperation(operation, transportSender)
  local available, unavailableReason = localWriteAvailability()
  if not available then return nil, unavailableReason end
  if not validText(transportSender, 96) then return nil, "AUTHORITY_UNAVAILABLE" end
  local result, reason = validate(operation, transportSender)
  if not result then return nil, reason end
  if result.replay then return { revision = result.revision, idempotent = true } end
  return commitValidatedOperation(operation, result)
end

-- Read-only sorted index of locally stored operation ids for replication
-- digests. Operations are immutable and content-addressed by validation, so
-- the id set is the convergence unit; an empty calendar advertises nothing.
function Calendar.GetOperationDigests()
  local context, reason = ready()
  if not context then return nil, reason end
  local result, count = {}, 0
  for operationId in pairs(context.store and context.store.operations or {}) do
    count = count + 1
    if count > MAX_OPERATIONS then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
    result[#result + 1] = operationId
  end
  table.sort(result)
  return result
end

-- FR-082/T117: read-only projection of the attendance responses targeting one
-- occurrence. The occurrence reference is exactly the one responses carry:
-- eventId for punctual sessions, seriesId+originalDate for series occurrences.
-- Each row exposes the deterministic entity id and revision a writer needs to
-- build a CAS update; the projection never grants authority by itself.
function Calendar.GetOccurrenceResponses(seasonId, reference)
  local context, reason = ready()
  if not context then return nil, reason end
  if not validId(seasonId) or type(reference) ~= "table" then return nil, "INVALID_INPUT" end
  local occurrenceKey
  if reference.eventId ~= nil then
    if not validId(reference.eventId) then return nil, "INVALID_INPUT" end
    occurrenceKey = "event:" .. reference.eventId
  elseif reference.seriesId ~= nil and type(reference.originalDate) == "string" then
    if not validId(reference.seriesId) or not Dibs.RaidCalendar
      or type(Dibs.RaidCalendar.ValidateDate) ~= "function"
      or Dibs.RaidCalendar.ValidateDate(reference.originalDate) ~= true then
      return nil, "INVALID_INPUT"
    end
    occurrenceKey = "series:" .. reference.seriesId .. ":" .. reference.originalDate
  else
    return nil, "INVALID_INPUT"
  end
  local season = context.store and context.store.seasons[seasonId]
  if not season then return nil, "CALENDAR_NOT_INITIALIZED" end
  if type(season) ~= "table" or (season.responses ~= nil and type(season.responses) ~= "table") then
    return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
  end
  local suffix = ":at:" .. occurrenceKey
  local result, count = {}, 0
  for id, record in pairs(season.responses or {}) do
    count = count + 1
    if count > MAX_OPERATIONS then return nil, "PROJECTION_LIMIT" end
    if type(id) == "string" and #id > #suffix and id:sub(-#suffix) == suffix then
      if type(record) ~= "table" or record.id ~= id or record.guildKey ~= context.guildKey
        or record.seasonId ~= seasonId or not integer(record.revision, 1, MAX_REVISION)
        or type(record.data) ~= "table" then
        return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
      end
      local valid = validateInput({ guildKey = context.guildKey, seasonId = seasonId,
        operationId = "projection", entityType = "RESPONSE", entityId = id,
        expectedRevision = 0, data = record.data })
      if not valid then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
      result[#result + 1] = { id = id, enrollmentId = record.data.enrollmentId,
        state = record.data.state, reason = record.data.reason, revision = record.revision }
    end
  end
  table.sort(result, function(a, b) return a.id < b.id end)
  return result
end

-- Read-only access to one stored operation for replication detail serving.
function Calendar.GetStoredOperation(operationId)
  local context, reason = ready()
  if not context then return nil, reason end
  if not validText(operationId, 96) then return nil, "INVALID_INPUT" end
  local stored = context.store and context.store.operations[operationId]
  if type(stored) ~= "table" or type(stored.operation) ~= "table" then return nil, "OPERATION_NOT_FOUND" end
  return Dibs.DeepCopy(stored.operation)
end

function Calendar.GetChoices(seasonId)
  local context, reason = ready()
  if not context then return nil, reason end
  if not validId(seasonId) then return nil, "INVALID_INPUT" end
  local roster = context.db.seasonalRoster
  if type(roster) ~= "table" or type(roster.seasons) ~= "table"
    or type(roster.seasons[seasonId]) ~= "table" then return nil, "SEASON_NOT_FOUND" end
  local season = context.store and context.store.seasons[seasonId]
  if not season then return nil, "CALENDAR_NOT_INITIALIZED" end
  if type(season) ~= "table" or type(season.groups) ~= "table" or type(season.instances) ~= "table" then
    return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
  end
  local choices = { groups = {}, instances = {} }
  for _, kind in ipairs({ "GROUP", "INSTANCE" }) do
    local collection, count = season[types[kind]], 0
    for id, record in pairs(collection) do
      count = count + 1
      if count > MAX_OPERATIONS then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
      if type(record) ~= "table" or record.id ~= id or record.guildKey ~= context.guildKey
        or record.seasonId ~= seasonId or not integer(record.revision, 1, MAX_REVISION) then
        return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
      end
      local valid = validateInput({ guildKey = context.guildKey, seasonId = seasonId,
        operationId = "projection", entityType = kind, entityId = id,
        expectedRevision = 0, data = record.data })
      if not valid then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
      choices[types[kind]][id] = record.data.name
    end
  end
  return choices
end

-- A read-only local snapshot; it conveys no authority or synchronization status.
function Calendar.GetAssignments(seasonId)
  local context, reason = ready()
  if not context then return nil, reason end
  if not validId(seasonId) then return nil, "INVALID_INPUT" end
  local roster = context.db.seasonalRoster
  local rosterSeason = type(roster) == "table" and type(roster.seasons) == "table" and roster.seasons[seasonId]
  if type(rosterSeason) ~= "table" then return nil, "SEASON_NOT_FOUND" end
  local season = context.store and context.store.seasons[seasonId]
  if not season then return nil, "CALENDAR_NOT_INITIALIZED" end
  if type(season) ~= "table" or type(season.groups) ~= "table"
    or (season.assignments ~= nil and type(season.assignments) ~= "table") then
    return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
  end
  local result, seen, count = {}, {}, 0
  for id, record in pairs(season.assignments or {}) do
    count = count + 1
    if count > MAX_OPERATIONS then return nil, "PROJECTION_LIMIT" end
    if not validId(id) or type(record) ~= "table" or record.id ~= id
      or record.guildKey ~= context.guildKey or record.seasonId ~= seasonId
      or not integer(record.revision, 1, MAX_REVISION) then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
    local data = record.data
    local valid = validateInput({ guildKey = context.guildKey, seasonId = seasonId,
      operationId = "projection", entityType = "ASSIGNMENT", entityId = id,
      expectedRevision = 0, data = data })
    if not valid then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
    local group = season.groups[data.groupId]
    local enrollment = type(rosterSeason.enrollments) == "table" and rosterSeason.enrollments[data.enrollmentId]
    if type(group) ~= "table" or group.guildKey ~= context.guildKey
      or group.seasonId ~= seasonId or group.id ~= data.groupId
      or not integer(group.revision, 1, MAX_REVISION)
      or not validateInput({ guildKey = context.guildKey, seasonId = seasonId, operationId = "projection",
        entityType = "GROUP", entityId = data.groupId, expectedRevision = 0, data = group.data })
      or type(enrollment) ~= "table" or enrollment.enrollmentId ~= data.enrollmentId
      or enrollment.seasonId ~= seasonId then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
    seen[data.groupId] = seen[data.groupId] or {}
    if seen[data.groupId][data.enrollmentId] then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
    seen[data.groupId][data.enrollmentId] = true
    result[#result + 1] = { id = id, guildKey = context.guildKey, seasonId = seasonId,
      revision = record.revision, data = Dibs.DeepCopy(data) }
  end
  table.sort(result, function(a, b) return a.id < b.id end)
  return result
end

-- originalDate is the series occurrence key, not a moved display date.
function Calendar.GetSeriesDetails(seasonId, seriesId, originalDate)
  local context, reason = ready()
  if not context then return nil, reason end
  local civil = Dibs.RaidCalendar
  if not validId(seasonId) or not validId(seriesId) then return nil, "INVALID_INPUT" end
  if not civil or type(civil.ValidateDate) ~= "function" or type(civil.GetWeekday) ~= "function" then
    return nil, "CALENDAR_UNAVAILABLE"
  end
  if civil.ValidateDate(originalDate) ~= true then return nil, "INVALID_INPUT" end
  local roster = context.db.seasonalRoster
  if type(roster) ~= "table" or type(roster.seasons) ~= "table"
    or type(roster.seasons[seasonId]) ~= "table" then return nil, "SEASON_NOT_FOUND" end
  local season = context.store and context.store.seasons[seasonId]
  if not season then return nil, "CALENDAR_NOT_INITIALIZED" end
  if type(season) ~= "table" or type(season.groups) ~= "table" or type(season.instances) ~= "table"
    or (season.series ~= nil and type(season.series) ~= "table")
    or (season.occurrences ~= nil and type(season.occurrences) ~= "table") then
    return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
  end
  local series = season.series and season.series[seriesId]
  if series == nil then return nil, "SERIES_NOT_FOUND" end
  if type(series) ~= "table" or series.id ~= seriesId or series.guildKey ~= context.guildKey
    or series.seasonId ~= seasonId or not integer(series.revision, 1, MAX_REVISION)
    or series.exceptions ~= nil then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
  local valid = validateInput({ guildKey = context.guildKey, seasonId = seasonId,
    operationId = "projection", entityType = "SERIES", entityId = seriesId,
    expectedRevision = 0, data = series.data })
  if not valid or not validPartition(series.data, series) then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
  local rule = series.data
  -- FR-081: raid reference resolution is conditional, never weakened — guild
  -- series structurally carry no references, so there is nothing to resolve.
  if eventKind(rule) == "RAID" then
    local group, instance = season.groups[rule.groupId], season.instances[rule.instanceId]
    if type(group) ~= "table" or group.guildKey ~= context.guildKey or group.seasonId ~= seasonId
      or group.id ~= rule.groupId or not integer(group.revision, 1, MAX_REVISION)
      or type(instance) ~= "table" or instance.guildKey ~= context.guildKey or instance.seasonId ~= seasonId
      or instance.id ~= rule.instanceId or not integer(instance.revision, 1, MAX_REVISION) then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    for _, reference in ipairs({ { "GROUP", group }, { "INSTANCE", instance } }) do
      local record = reference[2]
      if not validateInput({ guildKey = context.guildKey, seasonId = seasonId, operationId = "projection",
        entityType = reference[1], entityId = record.id, expectedRevision = 0, data = record.data }) then
        return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
      end
    end
  end
  if not seriesContains(rule, originalDate) then return nil, "OCCURRENCE_NOT_FOUND" end
  local id = seriesId .. "#" .. originalDate
  local exception = season.occurrences and season.occurrences[id]
  if exception ~= nil then
    if type(exception) ~= "table" or exception.id ~= id or exception.guildKey ~= context.guildKey
      or exception.seasonId ~= seasonId or not integer(exception.revision, 1, MAX_REVISION) then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    local validException = validateInput({ guildKey = context.guildKey, seasonId = seasonId,
      operationId = "projection", entityType = "OCCURRENCE", entityId = id,
      expectedRevision = 0, data = exception.data })
    if not validException or exception.data.seriesId ~= seriesId
      or exception.data.originalDate ~= originalDate or exception.data.seriesRevision > series.revision then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
  end
  return {
    series = { id = seriesId, guildKey = context.guildKey, seasonId = seasonId, revision = series.revision,
      data = Dibs.DeepCopy(rule), partitionStart = series.partitionStart,
      partitionEndExclusive = series.partitionEndExclusive },
    exception = exception and { id = id, guildKey = context.guildKey, seasonId = seasonId,
      revision = exception.revision, data = Dibs.DeepCopy(exception.data) } or nil,
  }
end

-- Validates and walks one 42-cell grid without materializing rows. emit receives
-- eventId, revision, seriesId, originalDate, date, groupId, instanceId, source.
-- Validation, limits and failure order are shared by every month projection.
local function walkMonth(context, seasonId, year, month, weekStartsOn, includeEvents, emit)
  if not validId(seasonId) then return nil, "INVALID_INPUT" end
  local roster = context.db.seasonalRoster
  if type(roster) ~= "table" or type(roster.seasons) ~= "table"
    or type(roster.seasons[seasonId]) ~= "table" then return nil, "SEASON_NOT_FOUND" end
  local civil = Dibs.RaidCalendar
  if not civil or type(civil.GetMonthGrid) ~= "function" or type(civil.GetWeeklyDates) ~= "function"
    or type(civil.ValidateDate) ~= "function" or type(civil.GetWeekday) ~= "function" then
    return nil, "CALENDAR_UNAVAILABLE"
  end
  local grid, gridReason = civil.GetMonthGrid(year, month, weekStartsOn)
  if not grid then return nil, gridReason end
  local season = context.store and context.store.seasons[seasonId]
  if not season then return nil, "CALENDAR_NOT_INITIALIZED" end
  if type(season) ~= "table" or type(season.groups) ~= "table" or type(season.instances) ~= "table"
    or (season.series ~= nil and type(season.series) ~= "table")
    or (season.occurrences ~= nil and type(season.occurrences) ~= "table") then
    return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
  end
  local exceptions = season.occurrences or {}
  local rows, count = 0, 0
  for id, record in pairs(season.series or {}) do
    count = count + 1
    if count > MAX_OPERATIONS then return nil, "PROJECTION_LIMIT" end
    local data = type(record) == "table" and record.data
    if not validId(id) or type(record) ~= "table" or record.id ~= id
      or record.guildKey ~= context.guildKey or record.seasonId ~= seasonId
      or not integer(record.revision, 1, MAX_REVISION)
      or record.exceptions ~= nil or type(data) ~= "table" then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    -- FR-081: structural validation is the shared kind-aware chain; raid
    -- references resolve only for raid series, exactly as at commit.
    local validSeries = validateInput({ guildKey = context.guildKey, seasonId = seasonId,
      operationId = "projection", entityType = "SERIES", entityId = id,
      expectedRevision = 0, data = data })
    if not validSeries or not validPartition(data, record) then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    if eventKind(data) == "RAID" then
      local group = season.groups[data.groupId]
      local instance = season.instances[data.instanceId]
      if type(group) ~= "table" or group.guildKey ~= context.guildKey or group.seasonId ~= seasonId or group.id ~= data.groupId
        or type(instance) ~= "table" or instance.guildKey ~= context.guildKey or instance.seasonId ~= seasonId or instance.id ~= data.instanceId then
        return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
      end
    end
    local first = data.startDate > grid[1].date and data.startDate or grid[1].date
    local last = data.endDate and data.endDate < grid[42].date and data.endDate or grid[42].date
    if first <= last then
      local dates, datesReason = civil.GetWeeklyDates(first, last, data.weekday)
      if not dates then return nil, datesReason end
      for _, date in ipairs(dates) do
        if exceptions[id .. "#" .. date] == nil then
          if rows >= MAX_MONTH_ROWS then return nil, "PROJECTION_LIMIT" end
          rows = rows + 1
          emit(nil, nil, id, date, date, data.groupId, data.instanceId, data)
        end
      end
    end
  end
  local exceptionCount = 0
  for id, record in pairs(exceptions) do
    exceptionCount = exceptionCount + 1
    if exceptionCount > MAX_OPERATIONS then return nil, "PROJECTION_LIMIT" end
    if type(record) ~= "table" or record.id ~= id or record.guildKey ~= context.guildKey
      or record.seasonId ~= seasonId or not integer(record.revision, 1, MAX_REVISION) then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    local data = record.data
    local valid = validateInput({ guildKey = context.guildKey, seasonId = seasonId,
      operationId = "projection", entityType = "OCCURRENCE", entityId = id,
      expectedRevision = 0, data = data })
    if not valid then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
    local series = season.series and season.series[data.seriesId]
    if type(series) ~= "table" or data.seriesRevision > series.revision
      or type(series.data) ~= "table" then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
    local rule = series.data
    if data.originalDate < rule.startDate or (rule.endDate and data.originalDate > rule.endDate)
      or civil.GetWeekday(data.originalDate) ~= rule.weekday then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
    if not data.cancelled and data.date >= grid[1].date and data.date <= grid[42].date then
      if rows >= MAX_MONTH_ROWS then return nil, "PROJECTION_LIMIT" end
      rows = rows + 1
      -- FR-081: titles live on the series, never on exceptions; moved guild
      -- occurrences merge the rule's presentation fields so display rows stay
      -- honest without re-resolving the series at render time.
      local source = data
      if type(rule.title) == "string" then
        source = {}
        for key, value in pairs(data) do source[key] = value end
        source.title, source.description = rule.title, rule.description
      end
      emit(nil, nil, data.seriesId, data.originalDate, data.date, rule.groupId, rule.instanceId, source)
    end
  end
  if not includeEvents then return grid end
  season = context.store and context.store.seasons[seasonId]
  if type(season) ~= "table" or type(season.events) ~= "table" then
    return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
  end
  grid, gridReason = civil.GetMonthGrid(year, month, weekStartsOn)
  if not grid then return nil, gridReason end
  count = 0
  for id, record in pairs(season.events) do
    count = count + 1
    if count > MAX_OPERATIONS then return nil, "PROJECTION_LIMIT" end
    if type(record) ~= "table" or record.id ~= id or record.guildKey ~= context.guildKey
      or record.seasonId ~= seasonId or not integer(record.revision, 1, MAX_REVISION)
      or (record.cancelled ~= nil and type(record.cancelled) ~= "boolean") then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    local data = record.data
    local valid = validateInput({ guildKey = context.guildKey, seasonId = seasonId,
      operationId = "projection", entityType = "EVENT", entityId = id,
      expectedRevision = 0, data = data })
    if not valid then return nil, "CALENDAR_SCHEMA_UNSUPPORTED" end
    if eventKind(data) == "RAID" then
      local group, instance = season.groups[data.groupId], season.instances[data.instanceId]
      if type(group) ~= "table" or group.guildKey ~= context.guildKey
        or group.seasonId ~= seasonId or group.id ~= data.groupId
        or type(instance) ~= "table" or instance.guildKey ~= context.guildKey
        or instance.seasonId ~= seasonId or instance.id ~= data.instanceId then
        return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
      end
    end
    if not record.cancelled and data.date >= grid[1].date and data.date <= grid[42].date then
      if rows >= MAX_MONTH_ROWS then return nil, "PROJECTION_LIMIT" end
      rows = rows + 1
      emit(id, record.revision, nil, nil, data.date, data.groupId, data.instanceId, data)
    end
  end
  return grid
end

local function monthRow(context, seasonId, eventId, revision, seriesId, originalDate, date,
    groupId, instanceId, source)
  return { guildKey = context.guildKey, seasonId = seasonId, eventId = eventId, revision = revision,
    seriesId = seriesId, originalDate = originalDate, date = date, groupId = groupId,
    instanceId = instanceId, time = source.time, timeBasis = source.timeBasis,
    duration = source.duration, difficulty = source.difficulty,
    kind = source.kind, title = source.title, description = source.description }
end

-- Total order of ProjectMonth rows: date, entity ID, punctual first, original date.
local function monthRowLess(a, b)
  if a.date ~= b.date then return a.date < b.date end
  local aId, bId = a.eventId or a.seriesId, b.eventId or b.seriesId
  if aId ~= bId then return aId < bId end
  if (a.eventId ~= nil) ~= (b.eventId ~= nil) then return a.eventId ~= nil end
  return (a.originalDate or "") < (b.originalDate or "")
end

local function collectMonth(context, seasonId, year, month, weekStartsOn, includeEvents)
  local result = {}
  local grid, reason = walkMonth(context, seasonId, year, month, weekStartsOn, includeEvents,
    function(eventId, revision, seriesId, originalDate, date, groupId, instanceId, source)
      result[#result + 1] = monthRow(context, seasonId, eventId, revision, seriesId, originalDate,
        date, groupId, instanceId, source)
    end)
  if not grid then return nil, reason end
  table.sort(result, monthRowLess)
  return result
end

function Calendar.ProjectSeriesMonth(seasonId, year, month, weekStartsOn)
  local context, reason = ready()
  if not context then return nil, reason end
  return collectMonth(context, seasonId, year, month, weekStartsOn, false)
end

-- Returns a fresh projection for the 42-cell grid, never an unbounded range.
function Calendar.ProjectMonth(seasonId, year, month, weekStartsOn)
  local context, reason = ready()
  if not context then return nil, reason end
  return collectMonth(context, seasonId, year, month, weekStartsOn, true)
end

-- Read-only bounded equivalent of ProjectMonth for display. It applies the same
-- validation, failures and order, but retains only per-date counts and the
-- smallest page * pageSize rows of selectedDate (never more than that day holds).
-- Returns { counts = { [date] = n }, previews = { [date] = first two rows },
-- total, selectedTotal, page, pageSize, rows }, with at most 84 preview rows in
-- ProjectMonth order; dates without rows are absent from counts and previews,
-- where page is clamped to the last non-empty page (1 when the day is empty) and
-- rows contains exactly that page, shaped as ProjectMonth rows.
function Calendar.ProjectMonthPage(seasonId, year, month, weekStartsOn, selectedDate, page, pageSize)
  local context, reason = ready()
  if not context then return nil, reason end
  local civil = Dibs.RaidCalendar
  if not civil or type(civil.ValidateDate) ~= "function" then return nil, "CALENDAR_UNAVAILABLE" end
  if civil.ValidateDate(selectedDate) ~= true or type(page) ~= "number" or page ~= math.floor(page)
    or page < 1 or not integer(pageSize, 1, MAX_MONTH_ROWS) then return nil, "INVALID_INPUT" end
  local counts, previews, total, selectedTotal = {}, {}, 0, 0
  local limit, heap, size = page * pageSize, {}, 0
  local function above(a, b)
    return monthRowLess(b, a)
  end
  -- Same-date ordering on scalars, so rows beyond the retained page are never built.
  local function keyLess(aId, aEvent, aOriginal, b)
    local bId = b.eventId or b.seriesId
    if aId ~= bId then return aId < bId end
    if aEvent ~= (b.eventId ~= nil) then return aEvent end
    return (aOriginal or "") < (b.originalDate or "")
  end
  local grid
  grid, reason = walkMonth(context, seasonId, year, month, weekStartsOn, true,
    function(eventId, revision, seriesId, originalDate, date, groupId, instanceId, source)
      total = total + 1
      counts[date] = (counts[date] or 0) + 1
      local day = previews[date]
      if not day then
        day = {}
        previews[date] = day
      end
      local id, isEvent = eventId or seriesId, eventId ~= nil
      local insertAt
      if not day[1] or keyLess(id, isEvent, originalDate, day[1]) then
        insertAt = 1
      elseif not day[2] or keyLess(id, isEvent, originalDate, day[2]) then
        insertAt = 2
      end
      if insertAt then
        local row = monthRow(context, seasonId, eventId, revision, seriesId, originalDate, date,
          groupId, instanceId, source)
        if insertAt == 1 then day[2] = day[1] end
        day[insertAt] = row
      end
      if date ~= selectedDate then return end
      selectedTotal = selectedTotal + 1
      if size >= limit and not keyLess(eventId or seriesId, eventId ~= nil, originalDate, heap[1]) then
        return
      end
      local row = monthRow(context, seasonId, eventId, revision, seriesId, originalDate, date,
        groupId, instanceId, source)
      local index
      if size < limit then
        size = size + 1
        index = size
        while index > 1 do
          local parent = math.floor(index / 2)
          if not above(row, heap[parent]) then break end
          heap[index] = heap[parent]
          index = parent
        end
      else
        index = 1
        while true do
          local child = index * 2
          if child > size then break end
          if child < size and above(heap[child + 1], heap[child]) then child = child + 1 end
          if not above(heap[child], row) then break end
          heap[index] = heap[child]
          index = child
        end
      end
      heap[index] = row
    end)
  if not grid then return nil, reason end
  local current = math.max(1, math.min(math.ceil(selectedTotal / pageSize), page))
  table.sort(heap, monthRowLess)
  local rows = {}
  for index = (current - 1) * pageSize + 1, math.min(current * pageSize, selectedTotal) do
    rows[#rows + 1] = heap[index]
  end
  return { counts = counts, previews = previews, total = total, selectedTotal = selectedTotal, page = current,
    pageSize = pageSize, rows = rows }
end
