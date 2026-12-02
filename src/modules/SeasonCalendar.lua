--[[
Local seasonal calendar subset. Not loaded by the TOC; no transport, delegation
or migration is implemented. Only
verified guild administrators can write groups, instances, punctual events,
new weekly series, individual occurrence exceptions and enrollment-based
assignments. Remote validation always fails closed: roster freshness cannot
currently be verified. No receiver or sync is implemented.

SERIES updates replace the whole series at its expected revision.
SERIES_FUTURE splits an existing series at data.cutDate into data.successorId
with data.successor as its full rule. A split refuses exceptions at or after
the cut and a cut with no representable earlier range. Whole-series edits refuse
exceptions whose original date, group or instance cannot remain unchanged.
Previously audited exception revisions remain linked to their original series.
]]
local Dibs = _G.Dibs
Dibs.SeasonCalendar = Dibs.SeasonCalendar or {}
local Calendar = Dibs.SeasonCalendar

local SCHEMA = 1
local MAX_REVISION = 2147483646
local MAX_OPERATIONS = 10000
local types = { GROUP = "groups", INSTANCE = "instances", EVENT = "events",
  SERIES = "series", SERIES_FUTURE = "series", OCCURRENCE = "occurrences", ASSIGNMENT = "assignments" }
local allowedFields = {
  GROUP = { name = true },
  INSTANCE = { name = true },
  EVENT = { groupId = true, instanceId = true, date = true, time = true,
    timeBasis = true, duration = true, difficulty = true },
  SERIES = { groupId = true, instanceId = true, startDate = true, endDate = true,
    weekday = true, time = true, timeBasis = true, duration = true, difficulty = true },
  SERIES_FUTURE = { cutDate = true, successorId = true, successor = true },
  OCCURRENCE = { seriesId = true, seriesRevision = true, originalDate = true, cancelled = true,
    date = true, time = true, timeBasis = true, duration = true, difficulty = true },
  ASSIGNMENT = { groupId = true, enrollmentId = true, active = true },
}
local operationFields = { guildKey = true, seasonId = true, operationId = true,
  entityType = true, entityId = true, expectedRevision = true, data = true }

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

local function validateInput(operation)
  if not fieldsOnly(operation, operationFields) or not validText(operation.guildKey, 256)
    or not validId(operation.seasonId) or not validId(operation.operationId)
    or type(operation.entityType) ~= "string" or not types[operation.entityType]
    or not integer(operation.expectedRevision, 0, MAX_REVISION - 1)
    or not fieldsOnly(operation.data, allowedFields[operation.entityType]) then
    return nil, "INVALID_OPERATION"
  end
  local data, kind = operation.data, operation.entityType
  if kind == "OCCURRENCE" then
    if not validId(data.seriesId) or type(data.originalDate) ~= "string"
      or #data.originalDate ~= 10
      or operation.entityId ~= data.seriesId .. "#" .. data.originalDate then return nil, "INVALID_OPERATION" end
  elseif not validId(operation.entityId) then return nil, "INVALID_OPERATION" end
  if kind == "GROUP" or kind == "INSTANCE" then
    if not validText(data.name, 80) then return nil, "INVALID_DATA" end
  elseif kind == "ASSIGNMENT" then
    if not validId(data.groupId) or not validId(data.enrollmentId)
      or type(data.active) ~= "boolean" then return nil, "INVALID_DATA" end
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
      if data.cancelled then
        if data.date ~= nil or data.time ~= nil or data.timeBasis ~= nil
          or data.duration ~= nil or data.difficulty ~= nil then return nil, "INVALID_DATA" end
      elseif civil.ValidateDate(data.date) ~= true or not validSchedule(data) then
        return nil, "INVALID_DATA"
      end
    else
      if not validId(data.groupId) or not validId(data.instanceId) or not validSchedule(data) then
        return nil, "INVALID_DATA"
      end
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

local function verifiedActor(name)
  local identity, permissions = Dibs.Identity, Dibs.Permissions
  if type(name) ~= "string" or name == "" or not identity
    or type(identity.ResolveRosterMember) ~= "function"
    or type(identity.RefreshRoster) ~= "function"
    or not permissions or type(permissions.GetGuildRole) ~= "function" then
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
  local roleOk, role = pcall(permissions.GetGuildRole, member.displayName)
  if not roleOk then return nil, "AUTHORITY_UNAVAILABLE" end
  if role ~= "gm" and role ~= "officer" then return nil, "GUILD_ADMIN_REQUIRED" end
  if role == "gm" and member.rankIndex ~= 0 then return nil, "AUTHORITY_UNAVAILABLE" end
  return member.memberKey
end

local function validate(operation, sender)
  local context, reason = ready()
  if not context then return nil, reason end
  local actor
  actor, reason = verifiedActor(sender)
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
    or (savedSeason.assignments ~= nil and type(savedSeason.assignments) ~= "table")) then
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
    local replacement, cutDate = data, nil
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
    local group = savedSeason.groups[rule.groupId]
    local instance = savedSeason.instances[rule.instanceId]
    if not validRule or type(civil.GetWeekday) ~= "function" or not validPartition(rule, series)
      or type(group) ~= "table" or group.guildKey ~= context.guildKey
      or group.seasonId ~= operation.seasonId or group.id ~= rule.groupId
      or type(instance) ~= "table" or instance.guildKey ~= context.guildKey
      or instance.seasonId ~= operation.seasonId or instance.id ~= rule.instanceId then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    if data.originalDate < rule.startDate or (rule.endDate and data.originalDate > rule.endDate)
      or civil.GetWeekday(data.originalDate) ~= rule.weekday then return nil, "OCCURRENCE_NOT_FOUND" end
  end
  if operation.entityType == "ASSIGNMENT" and current
    and (current.data.groupId ~= data.groupId or current.data.enrollmentId ~= data.enrollmentId) then
    return nil, "ASSIGNMENT_ID_CONFLICT"
  end
  if operation.entityType == "EVENT" or operation.entityType == "SERIES"
    or operation.entityType == "SERIES_FUTURE"
    or operation.entityType == "ASSIGNMENT" then
    local references = operation.entityType == "SERIES_FUTURE" and data.successor or data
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
  return { revision = operation.expectedRevision + 1, actor = actor, context = context,
    retainedExceptions = retained, splitOldData = splitOldData }
end

-- No transport sender can be accepted until current roster freshness is proven.
function Calendar.ValidateReceivedOperation(operation, transportSender)
  if not validText(transportSender, 96) then return nil, "AUTHORITY_UNAVAILABLE" end
  local valid, reason = validateInput(operation)
  if not valid then return nil, reason end
  return nil, "ROSTER_FRESHNESS_UNAVAILABLE"
end

-- The local actor is always obtained from Dibs, never from the operation.
function Calendar.ApplyLocalOperation(operation)
  local name = Dibs.GetPlayerName and Dibs.GetPlayerName()
  local result, reason = validate(operation, name)
  if not result then return nil, reason end
  if result.replay then return { revision = result.revision, idempotent = true } end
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
  local updated = before and (operation.entityType == "SERIES" or operation.entityType == "SERIES_FUTURE")
    and Dibs.DeepCopy(before) or {
      guildKey = context.guildKey, seasonId = operation.seasonId, id = operation.entityId,
    }
  updated.revision, updated.data = result.revision, Dibs.DeepCopy(result.splitOldData or operation.data)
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

-- Returns a fresh projection for the 42-cell grid, never an unbounded range.
function Calendar.ProjectSeriesMonth(seasonId, year, month, weekStartsOn)
  local context, reason = ready()
  if not context then return nil, reason end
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
  local result, count = {}, 0
  for id, record in pairs(season.series or {}) do
    count = count + 1
    if count > 256 then return nil, "PROJECTION_LIMIT" end
    local data = type(record) == "table" and record.data
    local group = type(data) == "table" and season.groups[data.groupId]
    local instance = type(data) == "table" and season.instances[data.instanceId]
    local hour = type(data) == "table" and type(data.time) == "string"
      and data.time:match("^([0-2][0-9]):[0-5][0-9]$")
    if not validId(id) or type(record) ~= "table" or record.id ~= id
      or record.guildKey ~= context.guildKey or record.seasonId ~= seasonId
      or not integer(record.revision, 1, MAX_REVISION)
      or record.exceptions ~= nil or not fieldsOnly(data, allowedFields.SERIES)
      or not validId(data.groupId) or not validId(data.instanceId)
      or type(group) ~= "table" or group.guildKey ~= context.guildKey or group.seasonId ~= seasonId or group.id ~= data.groupId
      or type(instance) ~= "table" or instance.guildKey ~= context.guildKey or instance.seasonId ~= seasonId or instance.id ~= data.instanceId
      or civil.ValidateDate(data.startDate) ~= true
      or (data.endDate ~= nil and (civil.ValidateDate(data.endDate) ~= true or data.endDate < data.startDate))
      or not validPartition(data, record)
      or not integer(data.weekday, 1, 7) or not hour or tonumber(hour) > 23
      or not validText(data.timeBasis, 80) or not integer(data.duration, 1, 1440)
      or (data.difficulty ~= "NORMAL" and data.difficulty ~= "HEROIC" and data.difficulty ~= "MYTHIC") then
      return nil, "CALENDAR_SCHEMA_UNSUPPORTED"
    end
    local first = data.startDate > grid[1].date and data.startDate or grid[1].date
    local last = data.endDate and data.endDate < grid[42].date and data.endDate or grid[42].date
    if first <= last then
      local dates, datesReason = civil.GetWeeklyDates(first, last, data.weekday)
      if not dates then return nil, datesReason end
      for _, date in ipairs(dates) do
        if exceptions[id .. "#" .. date] == nil then
          result[#result + 1] = { guildKey = context.guildKey, seasonId = seasonId,
            seriesId = id, originalDate = date, date = date, groupId = data.groupId,
            instanceId = data.instanceId, time = data.time, timeBasis = data.timeBasis,
            duration = data.duration, difficulty = data.difficulty }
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
      result[#result + 1] = { guildKey = context.guildKey, seasonId = seasonId,
        seriesId = data.seriesId, originalDate = data.originalDate, date = data.date,
        groupId = rule.groupId, instanceId = rule.instanceId, time = data.time,
        timeBasis = data.timeBasis, duration = data.duration, difficulty = data.difficulty }
    end
  end
  if #result > 2048 then return nil, "PROJECTION_LIMIT" end
  table.sort(result, function(a, b)
    if a.date ~= b.date then return a.date < b.date end
    if a.seriesId ~= b.seriesId then return a.seriesId < b.seriesId end
    return a.originalDate < b.originalDate
  end)
  return result
end
